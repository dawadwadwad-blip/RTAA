#!/usr/bin/env python3
"""Read-only build storage audit for The Pilot.

Inventories the repository's Git worktrees/checkouts, cooked GIS generations,
old exports and Godot import caches. Reports logical versus actual disk usage
where the platform can provide actual allocation, deduplicates hardlinks by
filesystem file id, never traverses junctions or symlinks, identifies the
active scene/launcher dependency chain, and classifies cleanup candidates with
explicit reasons.

The audit never deletes, moves or modifies any inventoried asset. The only
files it writes are the JSON and Markdown reports requested by the caller.
"""
from __future__ import annotations

import argparse
import ctypes
import json
import os
import re
import subprocess
import sys
from dataclasses import dataclass, field
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, List, Optional, Set, Tuple

SCHEMA = "pilot-build-storage-audit/1"
GEN_DIR_RE = re.compile(r"^free_drive_[0-9a-f]{16}$")
CELLS_DIR_RE = re.compile(r"^cells_\d+_\d+$")
GEN_ANY_RE = re.compile(r"free_drive_[0-9a-f]{16}")
CELLS_ANY_RE = re.compile(r"cells_\d+_\d+")
SHA256_RE = re.compile(r"\b[0-9a-fA-F]{64}\b")
RES_RE = re.compile(r"res://[^\"'\s]+")
QUOTED_RE = re.compile(r'"([^"\r\n]+)"')
ENV_RE = re.compile(r"%([A-Za-z0-9_]+)%")

FILE_ATTRIBUTE_REPARSE_POINT = 0x400
IO_REPARSE_TAG_MOUNT_POINT = 0xA0000003
IO_REPARSE_TAG_SYMLINK = 0xA000000C
IS_WINDOWS = os.name == "nt"

if IS_WINDOWS:
    from ctypes import wintypes

    _kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
    _GetCompressedFileSizeW = _kernel32.GetCompressedFileSizeW
    _GetCompressedFileSizeW.argtypes = [wintypes.LPCWSTR, ctypes.POINTER(wintypes.DWORD)]
    _GetCompressedFileSizeW.restype = wintypes.DWORD


def _actual_disk_bytes(path: str, st: os.stat_result) -> Optional[int]:
    """Return actual allocated bytes for a file, or None if unavailable."""
    if IS_WINDOWS:
        high = wintypes.DWORD(0)
        low = _GetCompressedFileSizeW(path, ctypes.byref(high))
        if low == 0xFFFFFFFF:
            err = ctypes.get_last_error()
            if err:
                return None
        return (high.value << 32) | low
    blocks = getattr(st, "st_blocks", None)
    if blocks is not None:
        return int(blocks) * 512
    return None


def _actual_source() -> str:
    if IS_WINDOWS:
        return "GetCompressedFileSizeW"
    if hasattr(os.stat_result, "st_blocks"):
        return "st_blocks*512"
    return "unavailable"


def _norm(path: str) -> str:
    return os.path.normcase(os.path.abspath(path))


def _display(path: str) -> str:
    return os.path.abspath(path)


def _iso(ts: Optional[float]) -> Optional[str]:
    if ts is None:
        return None
    return datetime.fromtimestamp(ts, timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _human(n: Optional[int]) -> str:
    if n is None:
        return "n/a"
    value = float(n)
    for unit in ("B", "KiB", "MiB", "GiB", "TiB"):
        if abs(value) < 1024.0 or unit == "TiB":
            if unit == "B":
                return f"{int(value)} B"
            return f"{value:.1f} {unit}"
        value /= 1024.0
    return f"{n} B"


def _reparse_kind(path: str, entry: Optional[os.DirEntry] = None) -> Optional[str]:
    """Detect junctions/symlinks/other reparse tags without following them.

    OneDrive/cloud placeholder reparse tags are data placeholders, not links,
    and are treated as ordinary files/directories.
    """
    try:
        if entry is not None:
            if entry.is_symlink():
                return "symlink"
            if hasattr(entry, "is_junction") and entry.is_junction():
                return "junction"
        else:
            if os.path.islink(path):
                return "symlink"
            if hasattr(os.path, "isjunction") and os.path.isjunction(path):
                return "junction"
    except OSError:
        pass
    try:
        if entry is not None:
            st = entry.stat(follow_symlinks=False)
        else:
            st = os.lstat(path)
    except OSError:
        return None
    attrs = getattr(st, "st_file_attributes", 0)
    tag = getattr(st, "st_reparse_tag", 0)
    if attrs & FILE_ATTRIBUTE_REPARSE_POINT:
        if tag == IO_REPARSE_TAG_MOUNT_POINT:
            return "junction"
        if tag == IO_REPARSE_TAG_SYMLINK:
            return "symlink"
        if (tag & 0xFFFF0000) == 0x90000000:
            return None  # Microsoft cloud placeholder, not a link
        return "reparse_point"
    return None


@dataclass(slots=True)
class Usage:
    logical_bytes: int = 0
    unique_actual_bytes: int = 0
    exclusive_actual_bytes: int = 0
    shared_actual_bytes: int = 0
    reclaimable_actual_bytes: int = 0
    file_count: int = 0
    dir_count: int = 0
    skipped_links: int = 0
    errors: int = 0


@dataclass(slots=True)
class Item:
    id: str
    category: str
    name: str
    path: str
    worktree_id: Optional[str] = None
    classification: str = "review"
    reasons: List[str] = field(default_factory=list)
    usage: Usage = field(default_factory=Usage)
    extra: Dict[str, Any] = field(default_factory=dict)

    @property
    def reclaimable_logical_bytes(self) -> int:
        if self.classification == "cleanup_candidate":
            return self.usage.logical_bytes
        return 0


@dataclass(slots=True)
class Inode:
    alloc: int
    size: int
    nlink: int
    observed_links: int = 0
    first_scope: Optional[str] = None
    other_scopes: Optional[Set[str]] = None
    first_worktree: Optional[str] = None
    other_worktrees: Optional[Set[str]] = None
    paths: Optional[List[str]] = None  # retained only when nlink > 1

    def add_scope(self, scope: str) -> bool:
        if self.first_scope is None:
            self.first_scope = scope
            return True
        if scope == self.first_scope:
            return False
        if self.other_scopes is None:
            self.other_scopes = set()
        if scope in self.other_scopes:
            return False
        self.other_scopes.add(scope)
        return True

    def add_worktree(self, wt_id: str) -> bool:
        if self.first_worktree is None:
            self.first_worktree = wt_id
            return True
        if wt_id == self.first_worktree:
            return False
        if self.other_worktrees is None:
            self.other_worktrees = set()
        if wt_id in self.other_worktrees:
            return False
        self.other_worktrees.add(wt_id)
        return True

    def scopes(self) -> Tuple[str, ...]:
        if self.first_scope is None:
            return ()
        if self.other_scopes:
            return tuple(sorted({self.first_scope, *self.other_scopes}))
        return (self.first_scope,)

    def add_path(self, path: str, keep: int = 12) -> None:
        if self.paths is None:
            self.paths = []
        if len(self.paths) < keep:
            self.paths.append(path)

    @property
    def external_links(self) -> int:
        return max(self.nlink - self.observed_links, 0)


def run_git(args: List[str], cwd: str, timeout: int = 90) -> Tuple[int, str, str]:
    env = os.environ.copy()
    env["GIT_OPTIONAL_LOCKS"] = "0"  # keep status/read commands out of the index lock path
    env.setdefault("LC_ALL", "C")
    try:
        proc = subprocess.run(
            ["git", *args],
            cwd=cwd,
            env=env,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=timeout,
        )
        return proc.returncode, proc.stdout, proc.stderr
    except (OSError, subprocess.SubprocessError) as exc:
        return 1, "", str(exc)


def parse_worktree_porcelain(text: str) -> List[Dict[str, Any]]:
    blocks: List[Dict[str, Any]] = []
    cur: Dict[str, Any] = {}

    def flush() -> None:
        nonlocal cur
        if cur:
            blocks.append(cur)
            cur = {}

    for raw in text.splitlines():
        if not raw.strip():
            flush()
            continue
        if raw.startswith("worktree "):
            cur["path"] = os.path.normpath(raw[len("worktree "):])
        elif raw.startswith("HEAD "):
            cur["head"] = raw[len("HEAD "):].strip()
        elif raw.startswith("branch "):
            ref = raw[len("branch "):].strip()
            cur["branch"] = ref[len("refs/heads/"):] if ref.startswith("refs/heads/") else ref
        elif raw == "detached":
            cur["detached"] = True
        elif raw.startswith("locked"):
            cur["locked"] = raw[len("locked"):].strip() or True
        elif raw.startswith("prunable"):
            cur["prunable"] = raw[len("prunable"):].strip() or True
        elif raw == "bare":
            cur["bare"] = True
    flush()
    return blocks


def parse_status_porcelain_z(data: bytes) -> Dict[str, Any]:
    tokens = data.split(b"\0")
    unstaged = staged = untracked = 0
    entries: List[Tuple[str, str]] = []
    sample: List[str] = []
    i = 0
    while i < len(tokens):
        raw = tokens[i]
        i += 1
        if not raw:
            continue
        text = raw.decode("utf-8", "replace")
        if len(text) < 4:
            continue
        xy, path = text[:2], text[3:]
        if xy == "??":
            untracked += 1
        else:
            if xy[0] not in (" ", "?"):
                staged += 1
            if xy[1] not in (" ", "?"):
                unstaged += 1
            if xy[0] == "?" and xy[1] != "?":
                unstaged += 1
        entries.append((xy, path))
        if len(sample) < 10:
            sample.append(f"{xy} {path}")
        if (xy[0] in ("R", "C") or xy[1] in ("R", "C")) and i < len(tokens):
            i += 1  # rename/copy source path token
    return {
        "modified": unstaged,  # retained for report compatibility
        "unstaged": unstaged,
        "staged": staged,
        "untracked": untracked,
        "total": unstaged + staged + untracked,
        "unique_files": len(entries),
        "sample": sample,
        "entries": entries,
    }


def _classify_dirty_path(xy: str, path: str) -> Tuple[str, str]:
    """Classify one porcelain status entry into a reconciliation bucket.

    Only untracked regenerable metadata/caches are treated as genuinely
    redundant generated files. Any tracked, staged, unstaged or unknown
    change remains unresolved source/index work. Untracked report/output
    trees are generated evidence, kept separate until reviewed.
    """
    if xy != "??":
        return "unresolved_source", "tracked_or_staged"
    low = path.replace("\\", "/").lower()
    while low.startswith("./"):
        low = low[2:]
    padded = "/" + low
    name = low.rsplit("/", 1)[-1]
    if (
        padded.startswith("/.godot/")
        or "/.godot/" in padded
        or padded.startswith("/__pycache__/")
        or "/__pycache__/" in padded
        or name.endswith((".pyc", ".pyo", ".tmp", ".log"))
    ):
        return "redundant_generated", "cache"
    if re.search(r"(?:^|/)assets/rva_gis/pilot/(?:free_drive_[0-9a-f]{16}|cells_\d+_\d+)(?:/|$)", low):
        return "redundant_generated", "cooked_generation"
    if name.endswith(".uid"):
        return "redundant_generated", "uid_metadata"
    if name.endswith(".import"):
        return "redundant_generated", "import_metadata"
    if (
        low.startswith(("reports/", "outputs/", "review/"))
        or "/reports/" in padded
        or "/outputs/" in padded
        or "/review/" in padded
    ):
        return "generated_evidence", "report_output"
    return "unresolved_source", "untracked_source"


def _empty_triage_bucket() -> Dict[str, Any]:
    return {"count": 0, "statuses": {}, "categories": {}, "sample": []}


def summarize_dirty_triage(entries: List[Tuple[str, str]], sample_limit: int = 12) -> Dict[str, Any]:
    buckets = {
        "redundant_generated": _empty_triage_bucket(),
        "generated_evidence": _empty_triage_bucket(),
        "unresolved_source": _empty_triage_bucket(),
    }
    staged = unstaged = untracked = 0
    for xy, path in entries:
        is_staged = xy != "??" and xy[0] not in (" ", "?")
        is_unstaged = xy != "??" and xy[1] not in (" ", "?")
        is_untracked = xy == "??"
        if is_staged:
            staged += 1
        if is_unstaged:
            unstaged += 1
        if is_untracked:
            untracked += 1
        bucket, category = _classify_dirty_path(xy, path)
        info = buckets[bucket]
        info["count"] += 1
        info["categories"][category] = info["categories"].get(category, 0) + 1
        for flag, present in (("staged", is_staged), ("unstaged", is_unstaged), ("untracked", is_untracked)):
            if present:
                info["statuses"][flag] = info["statuses"].get(flag, 0) + 1
        if len(info["sample"]) < sample_limit:
            info["sample"].append(f"{xy} {path}")
    if buckets["unresolved_source"]["count"]:
        bucket = "unresolved_source"
    elif buckets["generated_evidence"]["count"]:
        bucket = "generated_evidence_only"
    elif buckets["redundant_generated"]["count"]:
        bucket = "redundant_generated_only"
    else:
        bucket = "unknown"
    return {
        "bucket": bucket,
        "staged": staged,
        "unstaged": unstaged,
        "untracked": untracked,
        "unique_files": len(entries),
        "redundant_generated": buckets["redundant_generated"],
        "generated_evidence": buckets["generated_evidence"],
        "unresolved_source": buckets["unresolved_source"],
    }


def probe_git_upstream(path: str, branch: Optional[str], head: Optional[str], detached: bool) -> Dict[str, Any]:
    """Inspect upstream tracking and unpushed commits using read-only Git commands."""
    result: Dict[str, Any] = {
        "upstream": None,
        "upstream_status": "no_upstream",
        "upstream_ahead": None,
        "upstream_behind": None,
        "unpushed_commits": None,
        "unpushed_basis": None,
        "upstream_error": None,
    }
    if not head:
        result["upstream_status"] = "error"
        result["upstream_error"] = "HEAD is unavailable"
        return result
    if branch and not detached:
        code, out, err = run_git(
            ["for-each-ref", "--format=%(upstream:short)%09%(upstream:track)", f"refs/heads/{branch}"],
            path,
        )
        if code == 0 and out.strip():
            line = out.splitlines()[0]
            upstream, _, track = line.partition("\t")
            upstream = upstream.strip()
            track = track.strip()
            if upstream:
                result["upstream"] = upstream
                if "gone" in track.lower():
                    result["upstream_status"] = "gone"
                    return result
                code, counts, err = run_git(
                    ["rev-list", "--left-right", "--count", "HEAD...@{u}"], path
                )
                if code == 0:
                    parts = counts.strip().split()
                    if len(parts) >= 2 and parts[0].isdigit() and parts[1].isdigit():
                        ahead, behind = int(parts[0]), int(parts[1])
                        result["upstream_ahead"] = ahead
                        result["upstream_behind"] = behind
                        result["unpushed_commits"] = ahead
                        result["unpushed_basis"] = "upstream"
                        if ahead and behind:
                            result["upstream_status"] = "diverged"
                        elif ahead:
                            result["upstream_status"] = "ahead"
                        elif behind:
                            result["upstream_status"] = "behind"
                        else:
                            result["upstream_status"] = "up_to_date"
                        return result
                result["upstream_status"] = "error"
                result["upstream_error"] = (err or counts or "git rev-list failed").strip()
                return result
        elif code != 0:
            result["upstream_status"] = "error"
            result["upstream_error"] = err.strip() or "git for-each-ref failed"
            return result
    # No upstream configured (or detached): count commits not reachable from any remote-tracking ref.
    code, out, err = run_git(["rev-list", "--count", "HEAD", "--not", "--remotes"], path)
    if code == 0 and out.strip().isdigit():
        result["unpushed_commits"] = int(out.strip())
        result["unpushed_basis"] = "any_remote"
        result["upstream_status"] = "no_upstream"
    else:
        result["upstream_status"] = "no_upstream"
        result["upstream_error"] = err.strip() or "git rev-list --not --remotes failed"
    return result


@dataclass
class Worktree:
    id: str
    name: str
    path: str
    kind: str  # "worktree" or "unregistered_clone"
    registered: bool = True
    is_main: bool = False
    branch: Optional[str] = None
    head: Optional[str] = None
    detached: bool = False
    locked: Any = None
    prunable: Any = None
    bare: bool = False
    exists: bool = True
    dirty: bool = False
    status_error: Optional[str] = None
    uncommitted: Dict[str, Any] = field(default_factory=dict)
    changed_entries: List[Tuple[str, str]] = field(default_factory=list)
    dirty_triage: Optional[Dict[str, Any]] = None
    upstream: Optional[str] = None
    upstream_status: str = "unknown"
    upstream_ahead: Optional[int] = None
    upstream_behind: Optional[int] = None
    unpushed_commits: Optional[int] = None
    unpushed_basis: Optional[str] = None
    upstream_error: Optional[str] = None
    head_commit_time: Optional[int] = None
    project_dir: Optional[str] = None
    pilot_dir: Optional[str] = None
    scene: Optional[Dict[str, Any]] = None
    integration: Optional[Dict[str, Any]] = None
    launchers: List[Dict[str, Any]] = field(default_factory=list)
    active_launcher: Optional[str] = None
    active_dependencies: List[Dict[str, Any]] = field(default_factory=list)
    active_generation_ids: Set[str] = field(default_factory=set)
    has_playable_scene: bool = False
    warnings: List[str] = field(default_factory=list)
    worktree_item_id: Optional[str] = None


def _expand_cmd(text: str, env: Dict[str, str], root: str) -> str:
    text = text.replace("%~dp0", root + os.sep)
    for _ in range(4):
        changed = False

        def repl(match: re.Match[str]) -> str:
            nonlocal changed
            key = match.group(1).upper()
            if key in env:
                changed = True
                return env[key]
            return match.group(0)

        text = ENV_RE.sub(repl, text)
        if not changed:
            break
    return text


def _looks_like_path(token: str) -> bool:
    token = token.strip().strip('",')
    if not token or token.startswith("-") or "\n" in token or "\r" in token:
        return False
    if re.match(r"^/[A-Za-z](?::|$)", token):
        return False  # Windows command switch such as /R, /I or /C:"needle"
    low = token.lower()
    if low in ("nul", "con", "prn"):
        return False
    if "%" in token or low.startswith(("http://", "https://")):
        return False
    if " " in token and not (":" in token or "\\" in token or "/" in token):
        return False
    return ("\\" in token or "/" in token or low.endswith(
        (".exe", ".pck", ".tscn", ".json", ".cmd", ".gd", ".godot")
    ))


def _role_for_path(path: str) -> Optional[str]:
    low = path.lower().replace("/", "\\")
    name = os.path.basename(low)
    if name == "richmond_free_drive.tscn":
        return "active_scene"
    if name == "rva_gps_graph.json":
        return "gps_graph"
    if name == "richmond_expanded_traffic.json":
        return "traffic_config"
    if low.endswith(".pck"):
        return "export_pack"
    if name.endswith(".exe"):
        if "godot" in name:
            return "engine"
        if "the-pilot" in name:
            return "export_executable"
        return "executable"
    if low.endswith(".cmd"):
        return "launcher_call"
    if low.endswith("godot\\station_trial") or "\\godot\\station_trial\\" in low:
        return "project_dir"
    if GEN_ANY_RE.search(low):
        if CELLS_ANY_RE.search(low):
            return "gis_cells_dir"
        return "cooked_generation_dir"
    if CELLS_ANY_RE.search(low):
        return "gis_cells_dir"
    return None


def parse_launcher(cmd_path: str, worktree_root: str) -> Dict[str, Any]:
    """Read a Windows .cmd launcher and resolve path/generation pins."""
    root = os.path.abspath(worktree_root)
    try:
        raw = Path(cmd_path).read_text(encoding="utf-8", errors="replace")
    except OSError as exc:
        return {
            "name": os.path.basename(cmd_path),
            "path": _display(cmd_path),
            "exists": False,
            "error": str(exc),
            "dependencies": [],
            "generation_pins": [],
            "sha256_pins": [],
            "calls": [],
        }
    env: Dict[str, str] = {}
    executable_lines: List[str] = []
    expanded_all: List[str] = []
    for line in raw.splitlines():
        stripped = line.strip()
        expanded = _expand_cmd(line, env, root)
        expanded_all.append(expanded)
        low = stripped.lower()
        if low.startswith(("rem ", "::", "echo ", "echo.", "@echo")):
            continue
        set_match = re.match(r'^\s*@?set\s+"?([A-Za-z0-9_]+)=([^"\r\n]*)"?\s*$', stripped, re.I)
        if set_match:
            name = set_match.group(1).upper()
            value = _expand_cmd(set_match.group(2), env, root).strip()
            env[name] = value
        executable_lines.append(expanded)
    exec_text = "\n".join(executable_lines)
    all_text = "\n".join(expanded_all)

    project_root = os.path.join(root, "godot", "station_trial")
    candidates: List[Tuple[str, str]] = []  # (raw, resolved)
    for match in RES_RE.finditer(exec_text):
        rel = match.group(0)[len("res://"):].rstrip('",;)')
        if rel:
            candidates.append((match.group(0), os.path.abspath(os.path.join(project_root, rel.replace("/", os.sep)))))
    for match in QUOTED_RE.finditer(exec_text):
        tok = match.group(1).strip()
        if "=" in tok and re.match(r"^[A-Za-z0-9_]+=", tok):
            tok = tok.split("=", 1)[1]
        for part in re.split(r"\s+", tok):
            part = part.strip('",;()')
            if _looks_like_path(part):
                candidates.append((part, _resolve_token(part, root)))
    for tok in re.split(r'[\s=,;()]+', exec_text):
        tok = tok.strip('"')
        if _looks_like_path(tok):
            candidates.append((tok, _resolve_token(tok, root)))

    deps: List[Dict[str, Any]] = []
    seen: Set[Tuple[str, str]] = set()
    for raw_tok, resolved in candidates:
        role = _role_for_path(resolved)
        if role is None:
            continue
        key = (role, _norm(resolved))
        if key in seen:
            continue
        seen.add(key)
        exists = os.path.exists(resolved)
        dep: Dict[str, Any] = {
            "role": role,
            "token": raw_tok,
            "path": _display(resolved),
            "exists": exists,
        }
        if exists and not os.path.isdir(resolved):
            try:
                dep["size_bytes"] = os.path.getsize(resolved)
            except OSError:
                pass
        deps.append(dep)
    deps.sort(key=lambda d: (d["role"], d["path"].lower()))

    calls: List[str] = []
    for line in executable_lines:
        if re.search(r"\bcall\b", line, re.I):
            for match in QUOTED_RE.finditer(line):
                tok = match.group(1).strip()
                if tok.lower().endswith(".cmd"):
                    calls.append(_display(_resolve_token(tok, root)))
    genes = sorted(set(GEN_ANY_RE.findall(all_text)))
    shas = sorted(set(s.lower() for s in SHA256_RE.findall(all_text)))
    return {
        "name": os.path.basename(cmd_path),
        "path": _display(cmd_path),
        "exists": True,
        "dependencies": deps,
        "generation_pins": genes,
        "sha256_pins": shas,
        "calls": sorted(set(calls)),
    }


def _resolve_token(token: str, root: str) -> str:
    token = token.strip().strip('",;()')
    if token.lower().startswith("res://"):
        return os.path.abspath(os.path.join(root, "godot", "station_trial", token[6:].replace("/", os.sep)))
    if re.match(r"^[A-Za-z]:[\\/]", token) or token.startswith("\\\\"):
        return os.path.abspath(os.path.normpath(token))
    return os.path.abspath(os.path.normpath(os.path.join(root, token)))


def parse_scene_header(scene_path: str) -> Optional[Dict[str, Any]]:
    kind = _reparse_kind(scene_path)
    if kind or not os.path.isfile(scene_path):
        return None
    try:
        with open(scene_path, "r", encoding="utf-8", errors="replace") as fh:
            head = fh.read(262144)
        st = os.stat(scene_path, follow_symlinks=False)
    except OSError:
        return None
    gen_match = re.search(r'metadata/free_drive_generation\s*=\s*"([^"]+)"', head)
    manifest_match = re.search(r'metadata/source_manifest_sha256\s*=\s*"([^"]+)"', head)
    return {
        "path": _display(scene_path),
        "size_bytes": st.st_size,
        "mtime": _iso(st.st_mtime),
        "generation": gen_match.group(1) if gen_match else None,
        "source_manifest_sha256": manifest_match.group(1) if manifest_match else None,
        "generation_refs": sorted(set(GEN_ANY_RE.findall(head))),
        "cells_refs": sorted(set(CELLS_ANY_RE.findall(head))),
    }


def parse_project_main_scene(project_dir: str) -> Optional[str]:
    project_file = os.path.join(project_dir, "project.godot")
    kind = _reparse_kind(project_file)
    if kind or not os.path.isfile(project_file):
        return None
    try:
        text = Path(project_file).read_text(encoding="utf-8", errors="replace")
    except OSError:
        return None
    match = re.search(r'run/main_scene\s*=\s*"res://([^"]+)"', text)
    return match.group(1) if match else None


def read_integration(path: str) -> Optional[Dict[str, Any]]:
    int_path = os.path.join(path, "integration.json")
    if _reparse_kind(int_path) or not os.path.isfile(int_path):
        return None
    try:
        return json.loads(Path(int_path).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None


def _git_status_bytes(cwd: str, timeout: int = 60) -> Tuple[int, bytes, str]:
    env = os.environ.copy()
    env["GIT_OPTIONAL_LOCKS"] = "0"
    env.setdefault("LC_ALL", "C")
    try:
        proc = subprocess.run(
            ["git", "status", "--porcelain=v1", "-z", "--untracked-files=all", "--ignore-submodules=none"],
            cwd=cwd,
            env=env,
            capture_output=True,
            timeout=timeout,
        )
        return proc.returncode, proc.stdout, proc.stderr.decode("utf-8", "replace")
    except (OSError, subprocess.SubprocessError) as exc:
        return 1, b"", str(exc)


class StorageAuditor:
    def __init__(self, workspace: str, repo: str):
        self.workspace = os.path.abspath(workspace)
        self.repo = os.path.abspath(repo)
        self.repo_name = os.path.basename(self.repo.rstrip("\\/"))
        self.items: Dict[str, Item] = {}
        self.inodes: Dict[Any, Inode] = {}
        self.links: List[Dict[str, Any]] = []
        self.errors: List[Dict[str, str]] = []
        self.worktrees: List[Worktree] = []
        self.worktrees_by_id: Dict[str, Worktree] = {}
        self.exports: List[Dict[str, Any]] = []
        self.integration_refs: List[Dict[str, Any]] = []
        self.total_files = 0
        self.total_logical_bytes = 0
        self.total_actual_bytes = 0
        self.actual_available = True
        self.actual_source = _actual_source()
        self.cleanup_reclaimable_actual_bytes = 0
        self.hardlink_groups: List[Dict[str, Any]] = []
        self.external_hardlink_samples: List[Dict[str, Any]] = []
        self.hardlink_avoided_bytes = 0
        self.observed_link_groups = 0
        self.external_link_files = 0

    # ------------------------------------------------------------------ discovery
    def _record_link(self, path: str, kind: str, context: str) -> None:
        target = None
        try:
            target = os.readlink(path)
            if target.startswith("\\\\?\\UNC\\"):
                target = "\\\\" + target[8:]
            elif target.startswith(("\\\\?\\", "\\??\\")):
                target = target[4:]
        except OSError:
            pass
        self.links.append({
            "path": _display(path),
            "type": kind,
            "target": target,
            "traversed": False,
            "context": context,
        })

    def discover(self) -> None:
        code, out, err = run_git(["worktree", "list", "--porcelain"], self.repo)
        if code != 0:
            raise RuntimeError(f"git worktree list failed for {self.repo}: {err.strip()}")
        blocks = parse_worktree_porcelain(out)
        if not blocks:
            raise RuntimeError(f"no Git worktrees found for {self.repo}")
        self.repo = os.path.abspath(blocks[0]["path"])
        self.repo_name = os.path.basename(self.repo.rstrip("\\/"))
        registered_norm = {_norm(b["path"]) for b in blocks}
        raw: List[Tuple[Dict[str, Any], str]] = []
        for index, block in enumerate(blocks):
            wt = Worktree(
                id="",
                name=os.path.basename(block["path"].rstrip("\\/")) or block["path"],
                path=_display(block["path"]),
                kind="worktree",
                registered=True,
                is_main=(index == 0),
                branch=block.get("branch"),
                head=block.get("head"),
                detached=bool(block.get("detached")),
                locked=block.get("locked"),
                prunable=block.get("prunable"),
                bare=bool(block.get("bare")),
                exists=os.path.isdir(block["path"]),
            )
            raw.append((block, wt.kind))
            self.worktrees.append(wt)

        # Top-level unregistered clones and export directories.
        try:
            top_entries = list(os.scandir(self.workspace))
        except OSError as exc:
            self._error(self.workspace, f"workspace scan failed: {exc}")
            top_entries = []
        clone_entries: List[Dict[str, Any]] = []
        export_entries: List[Dict[str, Any]] = []
        for entry in sorted(top_entries, key=lambda e: e.name.lower()):
            path = entry.path
            kind = _reparse_kind(path, entry)
            if kind:
                self._record_link(path, kind, "workspace_top_level")
                continue
            try:
                is_dir = entry.is_dir(follow_symlinks=False)
            except OSError:
                continue
            if not is_dir:
                continue
            norm = _norm(path)
            if norm in registered_norm:
                continue
            if os.path.exists(os.path.join(path, ".git")):
                clone_entries.append({"path": _display(path), "name": entry.name})
                continue
            try:
                direct = list(os.scandir(path))
            except OSError:
                continue
            packish = []
            for child in direct:
                if _reparse_kind(child.path, child):
                    continue
                try:
                    if child.is_file(follow_symlinks=False) and child.name.lower().endswith((".pck", ".exe")):
                        packish.append(child.name)
                except OSError:
                    pass
            if packish:
                export_entries.append({"path": _display(path), "name": entry.name, "top_level_files": sorted(packish)})

        for c in clone_entries:
            wt = Worktree(
                id="",
                name=c["name"],
                path=c["path"],
                kind="unregistered_clone",
                registered=False,
                exists=os.path.isdir(c["path"]),
            )
            # Git metadata for the standalone clone.
            code, head_out, _ = run_git(["rev-parse", "HEAD"], c["path"])
            if code == 0:
                wt.head = head_out.strip()
            code, br_out, _ = run_git(["symbolic-ref", "--quiet", "--short", "HEAD"], c["path"])
            if code == 0:
                wt.branch = br_out.strip()
            else:
                wt.detached = True
            self.worktrees.append(wt)

        self.worktrees.sort(key=lambda w: (0 if w.is_main else (1 if w.registered else 2), w.path.lower()))
        for idx, wt in enumerate(self.worktrees, start=1):
            wt.id = f"wt{idx:03d}"
            self.worktrees_by_id[wt.id] = wt
        self.exports = sorted(export_entries, key=lambda e: e["name"].lower())

    def _error(self, path: str, message: str) -> None:
        if len(self.errors) < 200:
            self.errors.append({"path": _display(path), "error": message})

    def _probe_worktree(self, wt: Worktree) -> None:
        if not wt.exists:
            return
        # Refresh branch/HEAD from the worktree itself: porcelain discovery can be
        # stale if a checkout switches branch or detaches during the long scan.
        code, out, _ = run_git(["rev-parse", "HEAD"], wt.path)
        if code == 0 and out.strip():
            wt.head = out.strip()
        code, br, _ = run_git(["symbolic-ref", "--quiet", "--short", "HEAD"], wt.path)
        if code == 0 and br.strip():
            wt.branch = br.strip()
            wt.detached = False
        else:
            wt.branch = None
            wt.detached = True
        if wt.head:
            code, out, _ = run_git(["show", "-s", "--format=%ct", wt.head], wt.path)
            if code == 0:
                try:
                    wt.head_commit_time = int(out.strip().splitlines()[0])
                except (ValueError, IndexError):
                    pass
        code, status_bytes, status_err = _git_status_bytes(wt.path)
        if code != 0:
            wt.status_error = status_err.strip() or "git status failed"
            wt.dirty = True
            wt.changed_entries = []
            wt.uncommitted = {
                "modified": 0, "unstaged": 0, "staged": 0, "untracked": 0,
                "total": 0, "unique_files": 0, "sample": [], "error": wt.status_error,
            }
            wt.dirty_triage = {
                "bucket": "status_error",
                "staged": 0, "unstaged": 0, "untracked": 0, "unique_files": 0,
                "redundant_generated": _empty_triage_bucket(),
                "generated_evidence": _empty_triage_bucket(),
                "unresolved_source": _empty_triage_bucket(),
            }
        else:
            parsed = parse_status_porcelain_z(status_bytes)
            wt.changed_entries = parsed.pop("entries", [])
            wt.uncommitted = parsed
            wt.dirty = wt.uncommitted["unique_files"] > 0
            wt.dirty_triage = summarize_dirty_triage(wt.changed_entries) if wt.dirty else None
        if not wt.bare:
            upstream = probe_git_upstream(wt.path, wt.branch, wt.head, wt.detached)
            wt.upstream = upstream["upstream"]
            wt.upstream_status = upstream["upstream_status"]
            wt.upstream_ahead = upstream["upstream_ahead"]
            wt.upstream_behind = upstream["upstream_behind"]
            wt.unpushed_commits = upstream["unpushed_commits"]
            wt.unpushed_basis = upstream["unpushed_basis"]
            wt.upstream_error = upstream["upstream_error"]

        project_dir = os.path.join(wt.path, "godot", "station_trial")
        wt.project_dir = _display(project_dir) if os.path.isdir(project_dir) else None
        pilot_dir = os.path.join(project_dir, "assets", "rva_gis", "pilot")
        wt.pilot_dir = _display(pilot_dir) if os.path.isdir(pilot_dir) else None
        wt.integration = read_integration(wt.path)
        if wt.pilot_dir:
            wt.scene = parse_scene_header(os.path.join(pilot_dir, "richmond_free_drive.tscn"))
        main_rel = parse_project_main_scene(project_dir) if wt.project_dir else None
        main_scene_path = os.path.abspath(os.path.join(project_dir, main_rel.replace("/", os.sep))) if main_rel else None

        cmd_names: Set[str] = set()
        try:
            for entry in os.scandir(wt.path):
                if entry.name.lower().startswith("play-") and entry.name.lower().endswith(".cmd"):
                    if entry.is_file(follow_symlinks=False):
                        cmd_names.add(entry.name)
        except OSError as exc:
            self._error(wt.path, f"launcher scan failed: {exc}")
        if wt.integration and isinstance(wt.integration.get("launcher"), str):
            name = os.path.basename(wt.integration["launcher"])
            if os.path.isfile(os.path.join(wt.path, name)):
                cmd_names.add(name)
        for name in sorted(cmd_names, key=str.lower):
            wt.launchers.append(parse_launcher(os.path.join(wt.path, name), wt.path))

        candidates: List[str] = []
        if wt.integration and isinstance(wt.integration.get("launcher"), str):
            candidates.append(os.path.basename(wt.integration["launcher"]))
        for preferred in (
            "Play-The-Pilot-RC.cmd",
            "Play-The-Pilot-Alpha.cmd",
            "Play-Current-Richmond.cmd",
            "Play-Richmond-Free-Drive.cmd",
        ):
            if os.path.isfile(os.path.join(wt.path, preferred)):
                candidates.append(preferred)
        active_name = next((n for n in candidates if any(l["name"] == n for l in wt.launchers)), None)
        wt.active_launcher = active_name
        for launcher in wt.launchers:
            launcher["active"] = launcher["name"] == active_name

        active_launcher = next((l for l in wt.launchers if l.get("active")), None)
        if wt.scene:
            if wt.scene.get("generation"):
                wt.active_generation_ids.add(wt.scene["generation"])
            wt.active_generation_ids.update(wt.scene.get("generation_refs", []))
            wt.active_generation_ids.update(wt.scene.get("cells_refs", []))
        if wt.integration:
            if isinstance(wt.integration.get("generation"), str):
                wt.active_generation_ids.add(wt.integration["generation"])
            for field_name, archived in (("archived_windows_before_streaming", True), ("windows", False)):
                raw_ref = wt.integration.get(field_name)
                if isinstance(raw_ref, str):
                    resolved = _resolve_token(raw_ref, wt.path)
                    self.integration_refs.append({
                        "worktree": wt.name,
                        "worktree_id": wt.id,
                        "field": field_name,
                        "raw": raw_ref,
                        "path": _display(resolved),
                        "archived": archived,
                    })
        if active_launcher:
            wt.active_generation_ids.update(active_launcher.get("generation_pins", []))
        wt.has_playable_scene = bool(wt.scene and active_launcher)

        deps: List[Dict[str, Any]] = []
        seen_deps: Set[Tuple[str, str]] = set()

        def add_dep(role: str, path: Optional[str], source: str) -> None:
            if not path:
                return
            path = os.path.abspath(path)
            key = (role, _norm(path))
            if key in seen_deps:
                return
            seen_deps.add(key)
            exists = os.path.exists(path)
            dep: Dict[str, Any] = {
                "role": role,
                "path": _display(path),
                "exists": exists,
                "source": source,
            }
            if exists and not os.path.isdir(path):
                try:
                    dep["size_bytes"] = os.path.getsize(path)
                except OSError:
                    pass
            deps.append(dep)

        if active_launcher:
            for dep in active_launcher.get("dependencies", []):
                add_dep(dep["role"], dep["path"], f"launcher:{active_launcher['name']}")
        if wt.scene:
            add_dep("active_scene", wt.scene["path"], "scene_metadata")
            if wt.scene.get("generation") and wt.pilot_dir:
                add_dep("cooked_generation_dir", os.path.join(wt.pilot_dir, wt.scene["generation"]), "scene_metadata")
                add_dep("gps_graph", os.path.join(wt.pilot_dir, "rva_gps_graph.json"), "scene_metadata")
        if main_scene_path:
            add_dep("project_main_scene", main_scene_path, "project.godot")
        if wt.integration:
            for ref in self.integration_refs:
                if ref["worktree_id"] == wt.id and not ref["archived"]:
                    add_dep("engine" if ref["field"] == "windows" else ref["field"], ref["path"], "integration.json")
        wt.active_dependencies = sorted(deps, key=lambda d: (d["role"], d["path"].lower()))
        if wt.integration and isinstance(wt.integration.get("sha256"), dict):
            project_root = os.path.join(wt.path, "godot", "station_trial")
            missing = []
            for rel in sorted(wt.integration["sha256"]):
                p = os.path.join(project_root, rel.replace("/", os.sep))
                if not os.path.exists(p):
                    missing.append(rel)
            if missing:
                wt.warnings.append("integration.json sha256 pins missing on disk: " + ", ".join(missing))

    # ------------------------------------------------------------------ scanning
    def _is_inside(self, child: str, root: str) -> bool:
        try:
            c = _norm(child)
            r = _norm(root)
            return c != r and os.path.commonpath([c, r]) == r
        except ValueError:
            return False

    def _reachable_without_reparse(self, root: str, target: str) -> bool:
        try:
            rel = os.path.relpath(target, root)
        except ValueError:
            return False
        if rel == ".":
            return True
        cur = root
        for part in Path(rel).parts:
            cur = os.path.join(cur, part)
            if not os.path.exists(cur):
                return False
            if _reparse_kind(cur):
                return False
        return True

    def _register_file(
        self,
        path: str,
        st: os.stat_result,
        usage_item_ids: List[str],
        path_scope: str,
        worktree_id: Optional[str],
    ) -> None:
        key = (st.st_dev, st.st_ino) if st.st_ino else ("path", _norm(path))
        inode = self.inodes.get(key)
        if inode is None:
            actual = _actual_disk_bytes(path, st)
            if actual is None:
                self.actual_available = False
                actual = st.st_size
            inode = Inode(alloc=actual, size=st.st_size, nlink=st.st_nlink)
            self.inodes[key] = inode
            self.total_actual_bytes += actual
            if st.st_nlink > 1:
                inode.paths = [_display(path)]
        else:
            if st.st_nlink > 1:
                inode.add_path(_display(path))
        inode.observed_links += 1
        scope_new = inode.add_scope(path_scope)
        wt_new = inode.add_worktree(worktree_id) if worktree_id else False
        self.total_files += 1
        self.total_logical_bytes += st.st_size
        for item_id in usage_item_ids:
            item = self.items.get(item_id)
            if item is None:
                continue
            item.usage.logical_bytes += st.st_size
            item.usage.file_count += 1
            prev_mtime = item.extra.get("newest_mtime")
            if prev_mtime is None or st.st_mtime > prev_mtime:
                item.extra["newest_mtime"] = st.st_mtime
            if worktree_id and item_id == self.worktrees_by_id[worktree_id].worktree_item_id:
                if wt_new:
                    item.usage.unique_actual_bytes += inode.alloc
            elif item_id == path_scope:
                if scope_new:
                    item.usage.unique_actual_bytes += inode.alloc

    def scan_tree(
        self,
        root: str,
        worktree_id: Optional[str],
        worktree_item_id: Optional[str],
        category_roots: Dict[str, str],
        nested_skip: Set[str],
        root_category_id: Optional[str],
    ) -> None:
        stack: List[Tuple[str, Optional[str]]] = [(root, root_category_id)]
        while stack:
            dir_path, current_cat = stack.pop()
            if worktree_item_id and worktree_item_id in self.items:
                self.items[worktree_item_id].usage.dir_count += 1
            if current_cat and current_cat in self.items:
                self.items[current_cat].usage.dir_count += 1
            try:
                entries = list(os.scandir(dir_path))
            except OSError as exc:
                self._error(dir_path, f"scandir failed: {exc}")
                if worktree_item_id and worktree_item_id in self.items:
                    self.items[worktree_item_id].usage.errors += 1
                if current_cat and current_cat in self.items:
                    self.items[current_cat].usage.errors += 1
                continue
            for entry in entries:
                if entry.name == ".git":
                    continue
                path = entry.path
                norm = _norm(path)
                if norm in nested_skip:
                    continue
                kind = _reparse_kind(path, entry)
                if kind:
                    self._record_link(
                        path,
                        kind,
                        f"worktree:{self.worktrees_by_id[worktree_id].name}" if worktree_id else "export_scan",
                    )
                    if worktree_item_id and worktree_item_id in self.items:
                        self.items[worktree_item_id].usage.skipped_links += 1
                    if current_cat and current_cat in self.items:
                        self.items[current_cat].usage.skipped_links += 1
                    continue
                try:
                    is_dir = entry.is_dir(follow_symlinks=False)
                except OSError as exc:
                    self._error(path, f"entry type failed: {exc}")
                    continue
                if is_dir:
                    child_cat = category_roots.get(norm, current_cat)
                    stack.append((path, child_cat))
                    continue
                try:
                    st = os.stat(path, follow_symlinks=False)
                except OSError as exc:
                    self._error(path, f"stat failed: {exc}")
                    if worktree_item_id and worktree_item_id in self.items:
                        self.items[worktree_item_id].usage.errors += 1
                    if current_cat and current_cat in self.items:
                        self.items[current_cat].usage.errors += 1
                    continue
                path_scope = current_cat or (f"other:{worktree_id}" if worktree_id else "other")
                usage_ids: List[str] = []
                if worktree_item_id:
                    usage_ids.append(worktree_item_id)
                if current_cat:
                    usage_ids.append(current_cat)
                self._register_file(path, st, usage_ids, path_scope, worktree_id)

    def run_scan(self) -> None:
        for wt in self.worktrees:
            item_id = f"worktree:{wt.id}"
            item = Item(
                id=item_id,
                category="worktree",
                name=wt.name,
                path=wt.path,
                worktree_id=wt.id,
                extra={"kind": wt.kind, "registered": wt.registered},
            )
            self.items[item_id] = item
            wt.worktree_item_id = item_id
            if not wt.exists:
                continue
            category_roots: Dict[str, str] = {}
            if wt.pilot_dir and not _reparse_kind(wt.pilot_dir):
                try:
                    for child in os.scandir(wt.pilot_dir):
                        if child.name == ".git":
                            continue
                        if _reparse_kind(child.path, child):
                            continue
                        try:
                            if not child.is_dir(follow_symlinks=False):
                                continue
                        except OSError:
                            continue
                        if GEN_DIR_RE.match(child.name) or CELLS_DIR_RE.match(child.name):
                            gen_id = child.name
                            gitem_id = f"gen:{wt.id}:{gen_id}"
                            gitem = Item(
                                id=gitem_id,
                                category="cooked_gis_generation",
                                name=gen_id,
                                path=_display(child.path),
                                worktree_id=wt.id,
                                extra={
                                    "generation_id": gen_id,
                                    "generation_kind": "free_drive" if GEN_DIR_RE.match(gen_id) else "legacy_cells",
                                },
                            )
                            self.items[gitem_id] = gitem
                            category_roots[_norm(child.path)] = gitem_id
                except OSError as exc:
                    self._error(wt.pilot_dir, f"pilot dir scan failed: {exc}")
            for rel, cache_type in (
                (os.path.join("godot", "station_trial", ".godot", "imported"), "godot_import_cache"),
                (os.path.join("godot", "station_trial", ".godot", "shader_cache"), "godot_shader_cache"),
            ):
                cache_path = os.path.join(wt.path, rel)
                if os.path.isdir(cache_path) and self._reachable_without_reparse(wt.path, cache_path):
                    cid = f"cache:{wt.id}:{cache_type}"
                    self.items[cid] = Item(
                        id=cid,
                        category="import_cache",
                        name=f"{wt.name}/.godot/{os.path.basename(rel)}",
                        path=_display(cache_path),
                        worktree_id=wt.id,
                        extra={"cache_type": cache_type, "relative_path": rel.replace(os.sep, "/")},
                    )
                    category_roots[_norm(cache_path)] = cid
            nested_skip = {
                _norm(other.path)
                for other in self.worktrees
                if other.id != wt.id and self._is_inside(other.path, wt.path)
            }
            self.scan_tree(wt.path, wt.id, item_id, category_roots, nested_skip, None)

        for export in self.exports:
            eid = f"export:{export['name']}"
            item = Item(
                id=eid,
                category="old_export",
                name=export["name"],
                path=export["path"],
                extra={"top_level_files": export.get("top_level_files", [])},
            )
            self.items[eid] = item
            self.scan_tree(export["path"], None, None, {}, set(), eid)

    # ------------------------------------------------------------- classification
    def _latest_head_time(self) -> Optional[int]:
        times = [wt.head_commit_time for wt in self.worktrees if wt.head_commit_time]
        return max(times) if times else None

    def _uncommitted_text(self, wt: Worktree) -> str:
        u = wt.uncommitted
        return f"modified={u.get('modified', 0)}, staged={u.get('staged', 0)}, untracked={u.get('untracked', 0)}"

    def classify(self) -> None:
        latest_time = self._latest_head_time()
        latest_iso = _iso(latest_time)
        for item in self.items.values():
            reasons: List[str] = []
            classification = "review"
            if item.category == "worktree":
                wt = self.worktrees_by_id[item.worktree_id or ""]
                if not wt.exists:
                    classification, reasons = "review", ["worktree path does not exist on disk (prunable metadata; review before pruning)"]
                elif wt.status_error:
                    classification = "protected"
                    reasons = [f"Git status unavailable ({wt.status_error}); protect until checked manually"]
                elif wt.dirty:
                    classification = "protected"
                    reasons = [f"uncommitted work present ({self._uncommitted_text(wt)}); never treat as cleanup"]
                elif wt.has_playable_scene:
                    classification = "protected"
                    reasons = [f"playable checkout: active launcher {wt.active_launcher} with active scene and generation"]
                else:
                    classification = "review"
                    reasons = ["clean Git checkout; remove only after branch/publication review, not as a storage-only deletion"]
            elif item.category == "cooked_gis_generation":
                wt = self.worktrees_by_id[item.worktree_id or ""]
                gen = item.extra.get("generation_id", item.name)
                if gen in wt.active_generation_ids:
                    classification = "protected"
                    if wt.scene:
                        rel_scene = os.path.relpath(wt.scene["path"], wt.path)
                        if wt.scene.get("generation") == gen:
                            reasons.append(f"active scene {rel_scene} pins generation {gen}")
                        elif gen in wt.scene.get("generation_refs", []):
                            reasons.append(f"active scene {rel_scene} references generation {gen}")
                        elif gen in wt.scene.get("cells_refs", []):
                            reasons.append(f"active scene {rel_scene} references cells cache {gen}")
                    if wt.integration and wt.integration.get("generation") == gen:
                        reasons.append(f"integration.json pins generation {gen}")
                    launcher = next((l for l in wt.launchers if l.get("active")), None)
                    if launcher and gen in launcher.get("generation_pins", []):
                        reasons.append(f"active launcher {launcher['name']} pins EXPECTED_GEN {gen}")
                    if not reasons:
                        reasons.append("referenced by active scene/launcher/dependency chain")
                elif not wt.exists:
                    classification, reasons = "review", [f"inactive generation {gen} in missing worktree path"]
                elif wt.status_error:
                    classification, reasons = "review", [f"inactive generation {gen}; Git status unavailable, review before cleaning"]
                elif wt.dirty:
                    classification = "review"
                    reasons = [
                        f"inactive cooked GIS generation {gen} in worktree with uncommitted work "
                        f"({self._uncommitted_text(wt)}); preserve until local work is committed or reviewed"
                    ]
                else:
                    classification = "cleanup_candidate"
                    active_label = wt.scene.get("generation") if wt.scene else None
                    if not active_label and wt.integration:
                        active_label = wt.integration.get("generation")
                    reasons = [
                        f"superseded cooked GIS generation {gen}; not referenced by active scene or launcher; "
                        f"active generation is {active_label or 'none'}; worktree {wt.name} is clean"
                    ]
            elif item.category == "import_cache":
                wt = self.worktrees_by_id[item.worktree_id or ""]
                cache_type = item.extra.get("cache_type", "godot cache")
                if not wt.exists:
                    classification, reasons = "review", [f"regenerable {cache_type} in missing worktree path"]
                elif wt.status_error or wt.dirty:
                    classification = "review"
                    reasons = [
                        f"regenerable {cache_type} in worktree with uncommitted work ({self._uncommitted_text(wt)}); "
                        "preserve until local work is committed or reviewed"
                    ]
                elif wt.has_playable_scene:
                    classification = "cleanup_candidate"
                    reasons = [
                        f"regenerable {cache_type} for active playable worktree {wt.name} "
                        f"({wt.active_launcher}); safe to rebuild, but next launch pays reimport cost"
                    ]
                else:
                    classification = "cleanup_candidate"
                    reasons = [
                        f"regenerable {cache_type} in clean inactive worktree {wt.name}; rebuilds from source assets"
                    ]
            elif item.category == "old_export":
                active_refs: List[str] = []
                for wt in self.worktrees:
                    for dep in wt.active_dependencies:
                        if dep.get("role") in ("export_pack", "export_executable") and (
                            _norm(dep["path"]) == _norm(item.path) or self._is_inside(dep["path"], item.path)
                        ):
                            active_refs.append(f"{wt.name}:{wt.active_launcher or 'dependency'}:{os.path.basename(dep['path'])}")
                archived_refs = [
                    ref for ref in self.integration_refs
                    if ref["archived"] and (_norm(ref["path"]) == _norm(item.path) or self._is_inside(ref["path"], item.path))
                ]
                newest = item.extra.get("newest_mtime")
                if active_refs:
                    classification = "protected"
                    reasons = [f"referenced by active launcher dependency: {', '.join(sorted(set(active_refs)))}"]
                elif archived_refs:
                    classification = "cleanup_candidate"
                    refs = sorted({f"{r['worktree']}/integration.json#{r['field']}" for r in archived_refs})
                    item.extra["archived_integration_refs"] = refs
                    shown = ", ".join(refs[:5])
                    if len(refs) > 5:
                        shown += f" (+{len(refs) - 5} more)"
                    reasons = [
                        "old Windows export archived as integration.json#archived_windows_before_streaming "
                        f"in {len(refs)} worktree(s) ({shown}); explicitly superseded, and no active launcher "
                        "or scene depends on it"
                    ]
                elif newest is not None and latest_time is not None and newest > latest_time:
                    classification = "review"
                    reasons = [
                        f"export is newer ({_iso(newest)}) than latest checkpoint HEAD commit ({latest_iso}) and "
                        "is not referenced by an active launcher; verify the build before cleaning"
                    ]
                else:
                    classification = "cleanup_candidate"
                    reasons = [
                        f"old export ({_iso(newest)}) is not referenced by any active launcher or integration pin and "
                        f"predates latest checkpoint HEAD commit ({latest_iso})"
                    ]
            item.classification = classification
            item.reasons = reasons

    @staticmethod
    def _append_top_sample(samples: List[Dict[str, Any]], sample: Dict[str, Any], limit: int) -> None:
        """Keep memory bounded while retaining the largest samples by actual bytes."""
        samples.append(sample)
        if len(samples) > limit * 4:
            samples.sort(key=lambda g: (-g["actual_bytes"], g["file_id"]))
            del samples[limit:]

    def finalize_usage(self) -> None:
        cleanup_ids = {
            item.id for item in self.items.values() if item.classification == "cleanup_candidate"
        }
        for (dev, ino), inode in self.inodes.items():
            scopes = inode.scopes()
            if not scopes:
                continue
            if inode.observed_links > 0 and inode.nlink == inode.observed_links and len(scopes) == 1:
                target = self.items.get(scopes[0])
                if target is not None:
                    target.usage.exclusive_actual_bytes += inode.alloc
            if (
                inode.observed_links > 0
                and inode.nlink == inode.observed_links
                and all(scope in cleanup_ids for scope in scopes)
            ):
                target_id = scopes[0]
                target = self.items.get(target_id)
                if target is not None:
                    target.usage.reclaimable_actual_bytes += inode.alloc
                    self.cleanup_reclaimable_actual_bytes += inode.alloc
            if inode.observed_links > 1:
                self.observed_link_groups += 1
                self.hardlink_avoided_bytes += inode.alloc * (inode.observed_links - 1)
                self._append_top_sample(self.hardlink_groups, {
                    "file_id": f"{dev}:{ino}",
                    "nlink": inode.nlink,
                    "observed_links": inode.observed_links,
                    "external_links": inode.external_links,
                    "size_bytes": inode.size,
                    "actual_bytes": inode.alloc,
                    "scopes": list(scopes),
                    "paths_sample": list(inode.paths or [])[:8],
                    "reclaimable": (
                        inode.nlink == inode.observed_links and all(s in cleanup_ids for s in scopes)
                    ),
                }, 200)
            if inode.external_links > 0:
                self.external_link_files += 1
                self._append_top_sample(self.external_hardlink_samples, {
                    "file_id": f"{dev}:{ino}",
                    "nlink": inode.nlink,
                    "observed_links": inode.observed_links,
                    "external_links": inode.external_links,
                    "size_bytes": inode.size,
                    "actual_bytes": inode.alloc,
                    "scope": inode.first_scope,
                    "path": (inode.paths or [""])[0],
                }, 100)
        self.hardlink_groups.sort(key=lambda g: (-g["actual_bytes"], g["file_id"]))
        self.hardlink_groups = self.hardlink_groups[:200]
        self.external_hardlink_samples.sort(key=lambda g: (-g["actual_bytes"], g["file_id"]))
        self.external_hardlink_samples = self.external_hardlink_samples[:100]
        for item in self.items.values():
            item.usage.shared_actual_bytes = max(
                item.usage.unique_actual_bytes - item.usage.exclusive_actual_bytes, 0
            )

    # ------------------------------------------------------------------ reporting
    def _usage_dict(self, usage: Usage) -> Dict[str, Any]:
        return {
            "file_count": usage.file_count,
            "dir_count": usage.dir_count,
            "logical_bytes": usage.logical_bytes,
            "unique_actual_bytes": usage.unique_actual_bytes,
            "exclusive_actual_bytes": usage.exclusive_actual_bytes,
            "shared_actual_bytes": usage.shared_actual_bytes,
            "reclaimable_actual_bytes": usage.reclaimable_actual_bytes,
            "skipped_links": usage.skipped_links,
            "errors": usage.errors,
        }

    def _item_dict(self, item: Item) -> Dict[str, Any]:
        extra = {
            k: v for k, v in item.extra.items()
            if k not in ("newest_mtime",)
        }
        if "newest_mtime" in item.extra:
            extra["newest_mtime"] = _iso(item.extra["newest_mtime"])
        return {
            "id": item.id,
            "category": item.category,
            "name": item.name,
            "path": item.path,
            "worktree_id": item.worktree_id,
            "classification": item.classification,
            "reasons": item.reasons,
            "usage": self._usage_dict(item.usage),
            "reclaimable_logical_bytes": item.reclaimable_logical_bytes,
            "extra": extra,
        }

    def _worktree_dict(self, wt: Worktree) -> Dict[str, Any]:
        item = self.items.get(wt.worktree_item_id or "")
        integration = {}
        if wt.integration:
            for key in (
                "branch", "generation", "launcher", "project", "entry",
                "archived_windows_before_streaming", "windows", "source_scene_sha256",
            ):
                if key in wt.integration:
                    integration[key] = wt.integration[key]
            if isinstance(wt.integration.get("sha256"), dict):
                integration["sha256_pins"] = wt.integration["sha256"]
        return {
            "id": wt.id,
            "name": wt.name,
            "path": wt.path,
            "kind": wt.kind,
            "registered": wt.registered,
            "is_main": wt.is_main,
            "branch": wt.branch,
            "head": wt.head,
            "head_commit_time": _iso(wt.head_commit_time),
            "detached": wt.detached,
            "locked": wt.locked,
            "prunable": wt.prunable,
            "exists": wt.exists,
            "dirty": wt.dirty,
            "status_error": wt.status_error,
            "uncommitted": wt.uncommitted,
            "dirty_triage": wt.dirty_triage,
            "upstream": wt.upstream,
            "upstream_status": wt.upstream_status,
            "upstream_ahead": wt.upstream_ahead,
            "upstream_behind": wt.upstream_behind,
            "unpushed_commits": wt.unpushed_commits,
            "unpushed_basis": wt.unpushed_basis,
            "upstream_error": wt.upstream_error,
            "has_playable_scene": wt.has_playable_scene,
            "active_launcher": wt.active_launcher,
            "active_generation_ids": sorted(wt.active_generation_ids),
            "scene": wt.scene,
            "integration": integration or None,
            "launchers": [
                {
                    "name": l["name"],
                    "path": l["path"],
                    "exists": l.get("exists", False),
                    "active": l.get("active", False),
                    "generation_pins": l.get("generation_pins", []),
                    "sha256_pins": l.get("sha256_pins", []),
                    "calls": l.get("calls", []),
                    "dependencies": l.get("dependencies", []),
                }
                for l in wt.launchers
            ],
            "active_dependencies": wt.active_dependencies if wt.has_playable_scene else [],
            "warnings": wt.warnings,
            "classification": item.classification if item else None,
            "reasons": item.reasons if item else [],
            "usage": self._usage_dict(item.usage) if item else None,
        }

    def _is_integration_candidate(self, wt: Worktree) -> bool:
        if wt.integration:
            return True
        branch = (wt.branch or "").lower()
        return branch.startswith(("integration/", "rc/"))

    def _reference_maps(self) -> Tuple[Dict[str, Set[str]], Dict[str, Set[str]]]:
        """Map target worktree id -> source worktree names referencing it."""
        active_by: Dict[str, Set[str]] = {wt.id: set() for wt in self.worktrees}
        integration_by: Dict[str, Set[str]] = {wt.id: set() for wt in self.worktrees}
        candidate_ids = {wt.id for wt in self.worktrees if self._is_integration_candidate(wt)}

        def target_ids_for_path(path: str) -> List[str]:
            matches = [
                wt for wt in self.worktrees
                if wt.exists and self._is_inside(path, wt.path)
            ]
            if not matches:
                return []
            matches.sort(key=lambda w: len(_norm(w.path)), reverse=True)
            return [matches[0].id]

        for src in self.worktrees:
            if not src.exists:
                continue
            if src.active_launcher:
                active_by[src.id].add(src.name)  # the launcher lives in and targets its own checkout
                for dep in src.active_dependencies:
                    for target_id in target_ids_for_path(dep["path"]):
                        if target_id != src.id:
                            active_by[target_id].add(src.name)
            if src.id in candidate_ids:
                for dep in src.active_dependencies:
                    for target_id in target_ids_for_path(dep["path"]):
                        if target_id != src.id:
                            integration_by[target_id].add(src.name)
                referenced_branches = []
                if src.branch:
                    referenced_branches.append(src.branch)
                if src.integration and isinstance(src.integration.get("branch"), str):
                    referenced_branches.append(src.integration["branch"])
                for other in self.worktrees:
                    if other.id == src.id or not other.branch:
                        continue
                    if other.branch in referenced_branches:
                        integration_by[other.id].add(src.name)
        return active_by, integration_by

    def _dirty_reconciliation(self) -> Dict[str, Any]:
        active_by, integration_by = self._reference_maps()
        entries: List[Dict[str, Any]] = []
        for wt in self.worktrees:
            if not wt.dirty:
                continue
            triage = wt.dirty_triage or summarize_dirty_triage(wt.changed_entries)
            if wt.status_error:
                triage = dict(triage)
                triage["bucket"] = "status_error"
            red = triage["redundant_generated"]["count"]
            evid = triage["generated_evidence"]["count"]
            source = triage["unresolved_source"]["count"]
            staged = triage["staged"]
            unstaged = triage["unstaged"]
            untracked = triage["untracked"]
            active_refs = sorted(active_by.get(wt.id, set()))
            integ_refs = sorted(integration_by.get(wt.id, set()))
            candidate = self._is_integration_candidate(wt)
            active_referenced = bool(active_refs)
            referenced_by_integration = bool(integ_refs)
            referenced = active_referenced or candidate or referenced_by_integration
            unpushed = wt.unpushed_commits
            ahead = wt.upstream_ahead
            behind = wt.upstream_behind
            upstream_status = wt.upstream_status

            why_bits: List[str] = []
            reasons: List[str] = []
            if wt.status_error:
                why_bits.append("git status error")
                reasons.append(f"Git status unavailable: {wt.status_error}; inspect manually")
            if wt.active_launcher:
                why_bits.append(f"active launcher {wt.active_launcher}")
                reasons.append(f"has active launcher {wt.active_launcher}")
            other_active = [n for n in active_refs if n != wt.name]
            if other_active:
                why_bits.append("referenced by active launcher")
                reasons.append("referenced by active launcher/chain in: " + ", ".join(other_active))
            if candidate:
                bits = []
                if wt.integration:
                    bits.append("integration.json")
                branch_low = (wt.branch or "").lower()
                if branch_low.startswith(("integration/", "rc/")):
                    bits.append(f"branch {wt.branch}")
                why_bits.append("integration candidate")
                reasons.append("integration candidate (" + ", ".join(bits) + ")")
            if referenced_by_integration:
                why_bits.append("referenced by integration candidate")
                reasons.append("referenced by integration candidate(s): " + ", ".join(integ_refs))
            if staged:
                why_bits.append(f"{staged} staged")
            if unstaged:
                why_bits.append(f"{unstaged} unstaged")
            if untracked:
                why_bits.append(f"{untracked} untracked")
            if staged or unstaged or untracked:
                reasons.append(f"working tree: {staged} staged, {unstaged} unstaged, {untracked} untracked")
            if source:
                why_bits.append(f"{source} unresolved source")
                reasons.append(f"{source} unresolved source/index path(s) require review; preserve until resolved")
            if evid:
                why_bits.append(f"{evid} generated evidence")
                reasons.append(f"{evid} untracked generated evidence path(s) (reports/outputs/review); preserve until reviewed")
            if red:
                why_bits.append(f"{red} redundant generated")
                reasons.append(f"{red} untracked regenerable generated path(s); advisory cleanup only after unified build approval")
            if upstream_status == "no_upstream":
                reasons.append(
                    f"no upstream configured; {unpushed if unpushed is not None else 'unknown'} unpushed commit(s) "
                    "not reachable from any remote-tracking ref"
                )
            elif upstream_status == "gone":
                reasons.append(f"upstream {wt.upstream} is gone")
            elif upstream_status == "error":
                reasons.append(f"upstream check unavailable: {wt.upstream_error or 'git error'}")
            else:
                reasons.append(
                    f"upstream {wt.upstream}: {upstream_status} (ahead {ahead or 0}, behind {behind or 0})"
                )

            score = 0
            if wt.status_error:
                score += 1000
            if active_referenced:
                score += 300
            if candidate:
                score += 200
            if referenced_by_integration:
                score += 180
            if source:
                score += 250 + min(source, 50)
            if staged:
                score += 150 + min(staged, 50)
            if unpushed:
                score += 100 + min(unpushed, 20) * 5
            if upstream_status in ("behind", "diverged", "gone"):
                score += 60
            if evid:
                score += 20
            if red:
                score += 5

            if wt.status_error:
                priority = "P0-blocking"
            elif source and referenced:
                priority = "P0-blocking"
            elif source and (staged or (unpushed or 0) > 0 or upstream_status in ("behind", "diverged", "gone")):
                priority = "P1-high"
            elif source:
                priority = "P2-medium"
            elif triage["bucket"] == "redundant_generated_only":
                priority = "P4-generated-only"
            else:
                priority = "P3-low"

            if priority == "P0-blocking":
                action = (
                    "Review and preserve local edits now; resolve or explicitly hand off before unified build "
                    "approval. Do not stash, reset, clean, or remove."
                )
            elif priority == "P1-high":
                action = (
                    "Inspect staged index / unpushed commits and unresolved source; assign owner or decision. "
                    "Keep untouched until the unified build is approved."
                )
            elif priority == "P2-medium":
                action = (
                    "Triage unresolved source changes in the owning worktree; commit or delegate deliberately. "
                    "Keep protected; no cleanup now."
                )
            elif priority == "P4-generated-only":
                action = (
                    "No unresolved source detected; after unified build approval only, regenerate or discard "
                    "untracked generated files. Advisory only; not performed."
                )
            else:
                action = (
                    "Review generated evidence or status detail; preserve until reproducibility is confirmed. "
                    "Advisory only; not performed."
                )

            entries.append({
                "id": wt.id,
                "name": wt.name,
                "path": wt.path,
                "branch": wt.branch,
                "head": wt.head,
                "detached": wt.detached,
                "upstream": wt.upstream,
                "upstream_status": upstream_status,
                "upstream_ahead": ahead,
                "upstream_behind": behind,
                "unpushed_commits": unpushed,
                "unpushed_basis": wt.unpushed_basis,
                "upstream_error": wt.upstream_error,
                "counts": {
                    "staged": staged,
                    "unstaged": unstaged,
                    "untracked": untracked,
                    "unique_files": triage["unique_files"],
                },
                "active_launcher_referenced": active_referenced,
                "active_launcher_referenced_by": active_refs,
                "integration_candidate": candidate,
                "referenced_by_integration_candidate": referenced_by_integration,
                "integration_candidate_referenced_by": integ_refs,
                "referenced": referenced,
                "bucket": triage["bucket"],
                "triage": triage,
                "priority": priority,
                "score": score,
                "why": "; ".join(why_bits) if why_bits else "dirty working tree",
                "reasons": reasons,
                "recommended_action": action,
            })

        priority_order = {
            "P0-blocking": 0,
            "P1-high": 1,
            "P2-medium": 2,
            "P3-low": 3,
            "P4-generated-only": 4,
        }
        entries.sort(key=lambda e: (priority_order.get(e["priority"], 9), -e["score"], e["name"].lower()))
        for rank, entry in enumerate(entries, start=1):
            entry["rank"] = rank

        priority_counts: Dict[str, int] = {}
        for e in entries:
            priority_counts[e["priority"]] = priority_counts.get(e["priority"], 0) + 1

        def names_with(predicate: Any) -> List[str]:
            return [e["name"] for e in entries if predicate(e)]

        source_names = names_with(lambda e: e["triage"]["unresolved_source"]["count"] > 0)
        evidence_names = names_with(lambda e: e["triage"]["generated_evidence"]["count"] > 0)
        red_names = names_with(lambda e: e["triage"]["redundant_generated"]["count"] > 0)
        staged_or_unpushed = names_with(
            lambda e: e["counts"]["staged"] > 0 or (e["unpushed_commits"] or 0) > 0
        )
        status_error_names = names_with(lambda e: e["bucket"] == "status_error")
        active_or_candidate = names_with(lambda e: e["referenced"])

        summary = {
            "dirty_worktree_count": len(entries),
            "referenced_dirty_worktree_count": len(active_or_candidate),
            "active_launcher_referenced_count": sum(1 for e in entries if e["active_launcher_referenced"]),
            "integration_candidate_count": sum(1 for e in entries if e["integration_candidate"]),
            "referenced_by_integration_candidate_count": sum(
                1 for e in entries if e["referenced_by_integration_candidate"]
            ),
            "dirty_with_unresolved_source": len(source_names),
            "dirty_with_generated_evidence": len(evidence_names),
            "dirty_with_redundant_generated": len(red_names),
            "dirty_redundant_generated_only": sum(
                1 for e in entries if e["triage"]["bucket"] == "redundant_generated_only"
            ),
            "staged_paths_total": sum(e["counts"]["staged"] for e in entries),
            "unstaged_paths_total": sum(e["counts"]["unstaged"] for e in entries),
            "untracked_paths_total": sum(e["counts"]["untracked"] for e in entries),
            "unresolved_source_paths_total": sum(
                e["triage"]["unresolved_source"]["count"] for e in entries
            ),
            "redundant_generated_paths_total": sum(
                e["triage"]["redundant_generated"]["count"] for e in entries
            ),
            "generated_evidence_paths_total": sum(
                e["triage"]["generated_evidence"]["count"] for e in entries
            ),
            "worktrees_with_unpushed_commits": sum(1 for e in entries if (e["unpushed_commits"] or 0) > 0),
            "total_unpushed_commits": sum(e["unpushed_commits"] or 0 for e in entries),
            "no_upstream_count": sum(1 for e in entries if e["upstream_status"] == "no_upstream"),
            "upstream_status_counts": {
                status: sum(1 for e in entries if e["upstream_status"] == status)
                for status in sorted({e["upstream_status"] for e in entries})
            },
            "priority_counts": priority_counts,
            "status_error_count": len(status_error_names),
        }
        astra_review = [
            {
                "rank": e["rank"],
                "id": e["id"],
                "name": e["name"],
                "priority": e["priority"],
                "score": e["score"],
                "why": e["why"],
                "recommended_action": e["recommended_action"],
                "counts": e["counts"],
                "unresolved_source_paths": e["triage"]["unresolved_source"]["count"],
                "redundant_generated_paths": e["triage"]["redundant_generated"]["count"],
                "generated_evidence_paths": e["triage"]["generated_evidence"]["count"],
                "referenced": e["referenced"],
                "unpushed_commits": e["unpushed_commits"],
                "upstream_status": e["upstream_status"],
            }
            for e in entries
        ]
        cleanup_plan = {
            "status": "advisory_blocked_until_unified_build_approved",
            "advisory": True,
            "performed_actions": [],
            "safety": (
                "Read-only audit: nothing was modified, stashed, reset, removed or deleted. "
                "Every phase below is advisory and blocked until the owner/Astra approves the unified build."
            ),
            "gates": [
                "Owner/Astra review of the prioritized dirty-worktree list",
                "Unified build candidate approved and checkpointed",
                "Explicit approval for any later cleanup action (not performed by this tool)",
            ],
            "phases": [
                {
                    "phase": 0,
                    "name": "Freeze and preserve all dirty worktrees",
                    "status": "blocked_pending_unified_build_approval",
                    "action": (
                        "Treat all dirty worktrees as protected; no stash, reset, checkout, remove, clean or "
                        "delete while the unified build is unapproved."
                    ),
                    "items": [e["name"] for e in entries],
                },
                {
                    "phase": 1,
                    "name": "Resolve unresolved source/index work",
                    "status": "advisory_pending_astra_review",
                    "action": (
                        "Review linked/dirty work in priority order. Commit, hand off, or explicitly defer "
                        "source work; keep staged and unpushed work intact. Do not discard local edits."
                    ),
                    "items": source_names,
                },
                {
                    "phase": 2,
                    "name": "Review generated evidence",
                    "status": "advisory_pending_astra_review",
                    "action": (
                        "Confirm untracked reports/outputs/review artifacts are reproducible evidence before "
                        "they are ever treated as disposable; preserve until reviewed."
                    ),
                    "items": evidence_names,
                },
                {
                    "phase": 3,
                    "name": "Post-approval regeneration of redundant generated files",
                    "status": "blocked_pending_unified_build_approval",
                    "action": (
                        "Only after unified build approval: regenerate or discard untracked caches, cooked GIS "
                        "generations, .uid/.import metadata listed in triage. Never touch tracked/staged files "
                        "or generated evidence. This audit performs no cleanup."
                    ),
                    "items": red_names,
                },
                {
                    "phase": 4,
                    "name": "Post-approval storage cleanup candidates",
                    "status": "blocked_pending_unified_build_approval",
                    "action": (
                        "The existing cleanup_candidates list (inactive generations, caches, archived exports) "
                        "remains advisory until approval, backup/verification, and review of external hardlink "
                        "accounting. No removal is performed by this tool."
                    ),
                    "items": names_with(lambda e: False),
                },
            ],
            "notes": [
                "Redundant generated = untracked caches, cooked GIS generation files, .uid/.import metadata; regenerable.",
                "Generated evidence = untracked reports/outputs/review artifacts; preserve until reviewed.",
                "Unresolved source = tracked/staged/unstaged changes and untracked authored files; never disposable.",
                "Staged index changes and unpushed commits are always unresolved until explicitly reviewed.",
            ],
        }
        return {
            "advisory": True,
            "cleanup_plan_status": cleanup_plan["status"],
            "safety": cleanup_plan["safety"],
            "summary": summary,
            "worktrees": entries,
            "astra_review": astra_review,
            "cleanup_plan": cleanup_plan,
        }

    def to_dict(self) -> Dict[str, Any]:
        reconciliation = self._dirty_reconciliation()
        classification_counts: Dict[str, int] = {"protected": 0, "review": 0, "cleanup_candidate": 0}
        category_summary: Dict[str, Dict[str, Any]] = {}
        for item in self.items.values():
            classification_counts[item.classification] = classification_counts.get(item.classification, 0) + 1
            cs = category_summary.setdefault(item.category, {
                "item_count": 0,
                "logical_bytes": 0,
                "unique_actual_bytes": 0,
                "cleanup_candidate_count": 0,
                "cleanup_candidate_logical_bytes": 0,
                "cleanup_candidate_reclaimable_actual_bytes": 0,
                "protected_count": 0,
                "review_count": 0,
            })
            cs["item_count"] += 1
            cs["logical_bytes"] += item.usage.logical_bytes
            cs["unique_actual_bytes"] += item.usage.unique_actual_bytes
            if item.classification == "cleanup_candidate":
                cs["cleanup_candidate_count"] += 1
                cs["cleanup_candidate_logical_bytes"] += item.usage.logical_bytes
                cs["cleanup_candidate_reclaimable_actual_bytes"] += item.usage.reclaimable_actual_bytes
            elif item.classification == "protected":
                cs["protected_count"] += 1
            else:
                cs["review_count"] += 1

        cleanup_items = sorted(
            (i for i in self.items.values() if i.classification == "cleanup_candidate"),
            key=lambda i: (-i.usage.reclaimable_actual_bytes, -i.usage.logical_bytes, i.id),
        )
        review_items = sorted(
            (i for i in self.items.values() if i.classification == "review"),
            key=lambda i: (-i.usage.logical_bytes, i.id),
        )
        cleanup_reclaimable = sum(i.usage.reclaimable_actual_bytes for i in cleanup_items)
        cleanup_logical = sum(i.usage.logical_bytes for i in cleanup_items)
        return {
            "schema": SCHEMA,
            "generated_at": _iso(datetime.now(timezone.utc).timestamp()),
            "read_only": True,
            "workspace": self.workspace,
            "repo": self.repo,
            "actual_usage_source": self.actual_source,
            "actual_usage_available": self.actual_available,
            "summary": {
                "worktree_count": len(self.worktrees),
                "registered_worktree_count": sum(1 for w in self.worktrees if w.registered),
                "unregistered_clone_count": sum(1 for w in self.worktrees if not w.registered),
                "dirty_worktree_count": sum(1 for w in self.worktrees if w.dirty),
                "export_dir_count": len(self.exports),
                "total_files": self.total_files,
                "total_logical_bytes": self.total_logical_bytes,
                "total_unique_actual_bytes": self.total_actual_bytes,
                "hardlink_avoided_bytes": self.hardlink_avoided_bytes,
                "observed_hardlink_groups": self.observed_link_groups,
                "external_hardlink_files": self.external_link_files,
                "links_not_traversed": len(self.links),
                "classification_counts": classification_counts,
                "cleanup_candidate_count": len(cleanup_items),
                "cleanup_candidate_logical_bytes": cleanup_logical,
                "cleanup_candidate_reclaimable_actual_bytes": cleanup_reclaimable,
                "error_count": len(self.errors),
                "categories": category_summary,
            },
            "dirty_reconciliation": reconciliation,
            "active_worktrees": [
                self._worktree_dict(wt) for wt in self.worktrees if wt.has_playable_scene
            ],
            "worktrees": [self._worktree_dict(wt) for wt in self.worktrees],
            "cleanup_candidates": [self._item_dict(i) for i in cleanup_items],
            "review_items": [self._item_dict(i) for i in review_items],
            "items": [self._item_dict(i) for i in sorted(self.items.values(), key=lambda x: (-x.usage.logical_bytes, x.id))],
            "hardlinks": {
                "note": "Bytes are counted once per filesystem file id. Reclaimable bytes are only counted when nlink equals observed links and every scope is a cleanup candidate.",
                "avoided_bytes": self.hardlink_avoided_bytes,
                "groups_sample": self.hardlink_groups,
                "external_links_sample": self.external_hardlink_samples,
            },
            "links_not_traversed": self.links,
            "errors": self.errors,
        }


def _md_cell(value: Any) -> str:
    text = str(value).replace("\r", " ").replace("\n", " ").replace("|", "\\|")
    return text.replace("<", "&lt;").replace(">", "&gt;")


def _md_upstream_text(entry: Dict[str, Any]) -> str:
    status = entry.get("upstream_status") or "unknown"
    if status == "no_upstream":
        return "none"
    if status == "gone":
        return f"{entry.get('upstream') or 'upstream'} (gone)"
    if status == "error":
        return "error"
    return (
        f"{entry.get('upstream') or 'upstream'} "
        f"({status.replace('_', ' ')} +{entry.get('upstream_ahead') or 0}/-{entry.get('upstream_behind') or 0})"
    )


def render_markdown(
    report: Dict[str, Any], top_cleanup: int = 20, top_review: int = 10, top_astra: int = 12
) -> str:
    s = report["summary"]
    lines: List[str] = []
    add = lines.append
    add("# The Pilot - Build Storage Audit")
    add("")
    add(f"- Generated: {report['generated_at']} (read-only audit; no assets deleted or modified)")
    add(f"- Workspace: `{report['workspace']}`")
    add(f"- Repository: `{report['repo']}`")
    add(f"- Actual usage source: {report['actual_usage_source']}"
        + ("" if report.get("actual_usage_available") else " (unavailable; logical bytes used as fallback)"))
    add("")
    add("## Summary")
    add("")
    add("| Metric | Value |")
    add("| --- | --- |")
    add(f"| Git worktrees (registered / unregistered) | {s['registered_worktree_count']} / {s['unregistered_clone_count']} |")
    add(f"| Dirty worktrees (protected) | {s['dirty_worktree_count']} |")
    add(f"| Export directories scanned | {s['export_dir_count']} |")
    add(f"| Files inventoried / logical bytes | {s['total_files']} / {_human(s['total_logical_bytes'])} ({s['total_logical_bytes']} B) |")
    add(f"| Unique actual bytes on disk | {_human(s['total_unique_actual_bytes'])} ({s['total_unique_actual_bytes']} B) |")
    add(f"| Duplicate hardlink bytes avoided | {_human(s['hardlink_avoided_bytes'])} ({s['observed_hardlink_groups']} multi-link files) |")
    add(f"| Files with links outside scanned scope | {s['external_hardlink_files']} |")
    add(f"| Junctions/symlinks not traversed | {s['links_not_traversed']} |")
    add(f"| Protected / Review / Cleanup candidates | {s['classification_counts'].get('protected', 0)} / {s['classification_counts'].get('review', 0)} / {s['classification_counts'].get('cleanup_candidate', 0)} |")
    add(f"| Cleanup candidates: logical / reclaimable actual | {_human(s['cleanup_candidate_logical_bytes'])} / {_human(s['cleanup_candidate_reclaimable_actual_bytes'])} |")
    add(f"| Scan errors | {s['error_count']} |")
    add("")
    add("Reclaimable actual bytes exclude any file whose link count is not fully accounted for inside cleanup candidates, so externally hardlinked files are never over-claimed. On OneDrive-backed workspaces, synced files commonly carry a staging hardlink under `.tmp.driveupload` outside this workspace; those files are counted once for actual usage but not as reclaimable.")
    add("")
    add("Classifications are advisory. No cleanup was performed; repository policy to preserve local edits and previous verified Windows packages still applies.")
    add("")
    add("### Categories")
    add("")
    add("| Category | Items | Logical | Unique actual | Cleanup candidates | Cleanup logical | Cleanup reclaimable actual | Protected | Review |")
    add("| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
    for cat in sorted(s["categories"]):
        c = s["categories"][cat]
        add(
            f"| {_md_cell(cat)} | {c['item_count']} | {_human(c['logical_bytes'])} | {_human(c['unique_actual_bytes'])} | "
            f"{c['cleanup_candidate_count']} | {_human(c['cleanup_candidate_logical_bytes'])} | "
            f"{_human(c['cleanup_candidate_reclaimable_actual_bytes'])} | {c['protected_count']} | {c['review_count']} |"
        )
    add("")
    add("_The `worktree` category includes nested generation and cache items, so category rows are not additive; use the Summary totals for unique actual bytes._")
    add("")
    add("## Dirty Worktree Reconciliation")
    add("")
    rec = report.get("dirty_reconciliation") or {}
    rs = rec.get("summary") or {}
    dirty_entries = rec.get("worktrees") or []
    if not dirty_entries:
        add("No dirty worktrees were found.")
        add("")
    else:
        add(
            f"{rs.get('dirty_worktree_count', len(dirty_entries))} dirty worktrees. "
            f"Referenced by active launcher or integration candidate: {rs.get('referenced_dirty_worktree_count', 0)}; "
            f"unresolved source work: {rs.get('dirty_with_unresolved_source', 0)}; "
            f"redundant-generated-only: {rs.get('dirty_redundant_generated_only', 0)}; "
            f"unpushed worktrees: {rs.get('worktrees_with_unpushed_commits', 0)} "
            f"({rs.get('total_unpushed_commits', 0)} commits); status errors: {rs.get('status_error_count', 0)}."
        )
        add("")
        add(
            "Triage path counts: "
            f"{rs.get('redundant_generated_paths_total', 0)} redundant generated (R) / "
            f"{rs.get('generated_evidence_paths_total', 0)} generated evidence (E) / "
            f"{rs.get('unresolved_source_paths_total', 0)} unresolved source-index (S). "
            f"Priority mix: {', '.join(f'{k}={v}' for k, v in sorted(rs.get('priority_counts', {}).items())) or 'none'}."
        )
        add("")
        add(
            "Refs: `L`=referenced by an active launcher, `I`=integration candidate, "
            "`i`=referenced by another integration candidate, `-`=none. "
            "S/U/N = staged / unstaged / untracked paths. Triage `R/E/S` = redundant generated (regenerable, "
            "untracked only) / generated evidence (reports, outputs, review) / unresolved source-index paths. "
            "`*` = no upstream; unpushed count is commits not reachable from any remote-tracking ref."
        )
        add("")
        add("| Pri | ID | Worktree | Branch | HEAD | Upstream | S/U/N | Unpushed | Refs | R/E/S |")
        add("| --- | --- | --- | --- | --- | --- | --- | ---: | --- | --- |")
        for e in dirty_entries:
            refs = []
            if e.get("active_launcher_referenced"):
                refs.append("L")
            if e.get("integration_candidate"):
                refs.append("I")
            if e.get("referenced_by_integration_candidate"):
                refs.append("i")
            unpushed = e.get("unpushed_commits")
            if unpushed is None:
                unpushed_text = "?"
            else:
                unpushed_text = str(unpushed) + ("*" if e.get("unpushed_basis") == "any_remote" else "")
            triage = e.get("triage") or {}
            counts = e.get("counts") or {}
            tri = (
                f"{triage.get('redundant_generated', {}).get('count', 0)}/"
                f"{triage.get('generated_evidence', {}).get('count', 0)}/"
                f"{triage.get('unresolved_source', {}).get('count', 0)}"
            )
            add(
                f"| {_md_cell(e.get('priority'))} | {_md_cell(e.get('id'))} | {_md_cell(e.get('name'))} | "
                f"{_md_cell(e.get('branch') or 'detached')} | `{(e.get('head') or '?')[:12]}` | "
                f"{_md_cell(_md_upstream_text(e))} | "
                f"{counts.get('staged', 0)}/{counts.get('unstaged', 0)}/{counts.get('untracked', 0)} | "
                f"{unpushed_text} | {''.join(refs) or '-'} | {tri} |"
            )
        add("")
        add("### Astra Prioritized Review List")
        add("")
        astra = rec.get("astra_review") or []
        if not astra:
            add("No dirty worktrees require review.")
            add("")
        else:
            add(f"Showing {min(top_astra, len(astra))} of {len(astra)} in priority order (full ordered list in JSON).")
            add("")
            add("| Rank | Priority | Worktree | Why | Recommended review |")
            add("| ---: | --- | --- | --- | --- |")
            for item in astra[:top_astra]:
                add(
                    f"| {item['rank']} | {_md_cell(item['priority'])} | {_md_cell(item['name'])} | "
                    f"{_md_cell(item['why'])} | {_md_cell(item['recommended_action'])} |"
                )
            add("")
        add("### Advisory Cleanup Plan")
        add("")
        plan = rec.get("cleanup_plan") or {}
        add(f"- Status: **{plan.get('status', 'advisory')}** - advisory only; no actions performed.")
        if plan.get("safety"):
            add(f"- Safety: {plan['safety']}")
        for phase in plan.get("phases", []):
            items = phase.get("items") or []
            item_text = ""
            if items:
                shown = ", ".join(items[:5])
                if len(items) > 5:
                    shown += f" (+{len(items) - 5} more)"
                item_text = f" Worktrees ({len(items)}): {shown}."
            add(
                f"{phase['phase']}. **{phase['name']}** - _{phase['status']}_ - "
                f"{phase['action']}{item_text}"
            )
        add("")
    add("## Active Playable Dependency Chains (protected)")
    add("")
    active = report.get("active_worktrees", [])
    if not active:
        add("No worktree had both an active launcher and a readable active scene.")
    else:
        add(f"{len(active)} worktrees have both an active launcher and a readable active scene; all are protected.")
        add("")
        if len(active) > 1:
            add("| ID | Worktree | Branch | Launcher | Active generation | Dirty | Missing deps |")
            add("| --- | --- | --- | --- | --- | --- | ---: |")
            for wt in active:
                sc = wt.get("scene") or {}
                deps = wt.get("active_dependencies", [])
                missing = sum(1 for d in deps if not d.get("exists"))
                add(
                    f"| {wt['id']} | {_md_cell(wt['name'])} | {_md_cell(wt.get('branch') or 'detached')} | "
                    f"{_md_cell(wt.get('active_launcher'))} | `{sc.get('generation') or 'unknown'}` | "
                    f"{'yes' if wt.get('dirty') else 'no'} | {missing} |"
                )
            add("")
        # One detailed table per distinct launcher/generation pair keeps the Markdown concise;
        # every active worktree keeps its full dependency list in the JSON report.
        def chain_rank(wt: Dict[str, Any]) -> Tuple[Any, ...]:
            missing = sum(1 for d in wt.get("active_dependencies", []) if not d.get("exists"))
            commit_time = wt.get("head_commit_time") or ""
            try:
                newest_key = -datetime.fromisoformat(commit_time.replace("Z", "+00:00")).timestamp() if commit_time else 0.0
            except ValueError:
                newest_key = 0.0
            # Prefer main, complete, clean, checkpoint-branch, newest, then name.
            return (
                0 if wt.get("is_main") else 1,
                missing,
                1 if wt.get("dirty") else 0,
                0 if "checkpoint" in (wt.get("branch") or "").lower() else 1,
                newest_key,
                wt["name"].lower(),
            )

        reps: Dict[Tuple[str, str], Dict[str, Any]] = {}
        for wt in active:
            sc = wt.get("scene") or {}
            key = (wt.get("active_launcher") or "", sc.get("generation") or "unknown")
            prev = reps.get(key)
            if prev is None or chain_rank(wt) < chain_rank(prev):
                reps[key] = wt
        selected = list(reps.values())
        selected.sort(key=lambda w: (0 if w.get("is_main") else 1, w["name"].lower()))
        detail_list = selected[:3]
        if len(active) > 1:
            add(f"Detailed dependency tables for {len(detail_list)} representative chain(s) (one per launcher/generation pair); every active chain is in the JSON report.")
            add("")
        for wt in detail_list:
            add(f"### {_md_cell(wt['name'])} (`{wt['id']}`)")
            add("")
            add(f"- Path: `{wt['path']}`")
            add(f"- Branch: `{wt['branch'] or 'detached'}` @ `{wt['head']}` | active launcher: `{wt['active_launcher']}`")
            add(f"- Classification: **{wt['classification']}** - {'; '.join(wt['reasons'])}")
            if wt.get("scene"):
                sc = wt["scene"]
                add(f"- Active scene: `{sc['path']}` (generation `{sc.get('generation')}`, manifest `{sc.get('source_manifest_sha256')}`)")
            if wt.get("integration"):
                integ = wt["integration"]
                add(f"- integration.json pins: generation `{integ.get('generation')}`, launcher `{integ.get('launcher')}`, archived export `{integ.get('archived_windows_before_streaming')}`")
            add("")
            add("| Role | Exists | Size | Path |")
            add("| --- | --- | ---: | --- |")
            for dep in wt.get("active_dependencies", []):
                size = _human(dep.get("size_bytes")) if dep.get("size_bytes") is not None else "(dir/unknown)"
                add(f"| {_md_cell(dep['role'])} | {'yes' if dep['exists'] else '**NO**'} | {size} | `{_md_cell(dep['path'])}` |")
            add("")
        if len(selected) > len(detail_list):
            add(f"_{len(selected) - len(detail_list)} more launcher/generation pair(s) are detailed in the JSON report._")
            add("")
    add("## Export Packages")
    add("")
    exports = [item for item in report.get("items", []) if item.get("category") == "old_export"]
    if not exports:
        add("No top-level export directories were found.")
    else:
        add("| Name | Classification | Logical | Reclaimable actual | Reason |")
        add("| --- | --- | ---: | ---: | --- |")
        for item in sorted(exports, key=lambda i: i["name"].lower()):
            add(
                f"| {_md_cell(item['name'])} | **{_md_cell(item['classification'])}** | "
                f"{_human(item['usage']['logical_bytes'])} | {_human(item['usage']['reclaimable_actual_bytes'])} | "
                f"{_md_cell('; '.join(item['reasons']))} |"
            )
    add("")
    add("## Cleanup Candidates (explicit reasons; not executed)")
    add("")
    cleanup = report.get("cleanup_candidates", [])
    if not cleanup:
        add("None classified as cleanup candidates.")
    else:
        add(f"Showing {min(top_cleanup, len(cleanup))} of {len(cleanup)} by reclaimable actual bytes (full list in JSON).")
        add("")
        add("| Classification | Category | Name | Logical | Reclaimable actual | Path | Reason |")
        add("| --- | --- | --- | ---: | ---: | --- | --- |")
        for item in cleanup[:top_cleanup]:
            add(
                f"| {_md_cell(item['classification'])} | {_md_cell(item['category'])} | {_md_cell(item['name'])} | "
                f"{_human(item['usage']['logical_bytes'])} | {_human(item['usage']['reclaimable_actual_bytes'])} | "
                f"`{_md_cell(item['path'])}` | {_md_cell('; '.join(item['reasons']))} |"
            )
    add("")
    add("## Review Items (preserve until reviewed)")
    add("")
    review = report.get("review_items", [])
    if not review:
        add("None.")
    else:
        add(f"Showing {min(top_review, len(review))} of {len(review)} by logical bytes (full list in JSON).")
        add("")
        add("| Category | Name | Logical | Path | Reason |")
        add("| --- | --- | ---: | --- | --- |")
        for item in review[:top_review]:
            add(
                f"| {_md_cell(item['category'])} | {_md_cell(item['name'])} | {_human(item['usage']['logical_bytes'])} | "
                f"`{_md_cell(item['path'])}` | {_md_cell('; '.join(item['reasons']))} |"
            )
    add("")
    add("## Hardlinks and Links Not Traversed")
    add("")
    hl = report["hardlinks"]
    add(f"- Multi-link files observed: {s['observed_hardlink_groups']}; avoided duplicate accounting: {_human(hl['avoided_bytes'])}")
    add(f"- Files with links outside scanned scope (not reclaimable): {s['external_hardlink_files']}")
    external = hl.get("external_links_sample", [])
    for sample in external[:5]:
        add(f"  - `{_md_cell(sample['path'])}` (nlink={sample['nlink']}, observed={sample['observed_links']}, actual={_human(sample['actual_bytes'])})")
    if s["external_hardlink_files"] > 5:
        add(f"  - ... {s['external_hardlink_files'] - 5} more in JSON")
    links = report.get("links_not_traversed", [])
    if links:
        add(f"- Junctions/symlinks recorded and skipped ({len(links)}; first 8 shown):")
        for link in links[:8]:
            add(f"  - {link['type']}: `{_md_cell(link['path'])}` -> `{_md_cell(link.get('target') or 'unknown')}`")
        if len(links) > 8:
            add(f"  - ... {len(links) - 8} more in JSON")
    else:
        add("- No junctions or symlinks encountered.")
    add("")
    add("## Scan Errors")
    add("")
    errors = report.get("errors", [])
    if not errors:
        add("None.")
    else:
        for err in errors[:20]:
            add(f"- `{_md_cell(err['path'])}`: {_md_cell(err['error'])}")
        if len(errors) > 20:
            add(f"- ... {len(errors) - 20} more in JSON")
    add("")
    add("_This report only inventories data. No deletion, move, or cache purge was performed._")
    add("")
    return "\n".join(lines)


def _write_text(path: str, content: str) -> None:
    directory = os.path.dirname(os.path.abspath(path))
    if directory:
        os.makedirs(directory, exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(content)


def audit(workspace: str, repo: str) -> Dict[str, Any]:
    auditor = StorageAuditor(workspace, repo)
    auditor.discover()
    for wt in auditor.worktrees:
        auditor._probe_worktree(wt)
    auditor.run_scan()
    auditor.classify()
    auditor.finalize_usage()
    return auditor.to_dict()


def _resolve_roots(workspace: Optional[str], repo: Optional[str]) -> Tuple[str, str]:
    repo_arg = os.path.abspath(repo or os.getcwd())
    code, out, err = run_git(["worktree", "list", "--porcelain"], repo_arg)
    if code != 0:
        raise RuntimeError(f"git worktree list failed for {repo_arg}: {err.strip()}")
    blocks = parse_worktree_porcelain(out)
    if not blocks:
        raise RuntimeError(f"no Git worktrees found for {repo_arg}")
    main_path = os.path.abspath(blocks[0]["path"])
    if workspace:
        ws = os.path.abspath(workspace)
    else:
        ws = os.path.dirname(main_path.rstrip("\\/"))
    if not os.path.isdir(ws):
        raise RuntimeError(f"workspace directory does not exist: {ws}")
    if not os.path.isdir(main_path):
        raise RuntimeError(f"repository worktree does not exist: {main_path}")
    return ws, main_path


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(
        description=(
            "Read-only storage audit for The Pilot: Git worktrees, cooked GIS generations, "
            "old exports and Godot import caches. Writes only the requested JSON/Markdown reports."
        )
    )
    parser.add_argument("--workspace", help="Workspace containing worktrees, clones, exports and .tools (default: parent of the main worktree)")
    parser.add_argument("--repo", help="Any worktree of the repository (default: current directory)")
    parser.add_argument("--json", dest="json_path", help="Path for the JSON report")
    parser.add_argument("--markdown", dest="markdown_path", help="Path for the concise Markdown report")
    parser.add_argument("--top-cleanup", type=int, default=20, help="Cleanup rows shown in Markdown (default 20)")
    parser.add_argument("--top-review", type=int, default=10, help="Review rows shown in Markdown (default 10)")
    parser.add_argument("--top-astra", type=int, default=12, help="Astra priority rows shown in Markdown (default 12)")
    parser.add_argument("--fail-on-errors", action="store_true", help="Exit 1 if scan errors were recorded")
    args = parser.parse_args(argv)

    try:
        workspace, repo = _resolve_roots(args.workspace, args.repo)
        report = audit(workspace, repo)
    except Exception as exc:  # noqa: BLE001 - CLI must report cleanly
        print(f"build_storage_audit: error: {exc}", file=sys.stderr)
        return 2

    if args.json_path:
        _write_text(args.json_path, json.dumps(report, indent=2, sort_keys=False) + "\n")
    if args.markdown_path:
        _write_text(
            args.markdown_path,
            render_markdown(report, args.top_cleanup, args.top_review, args.top_astra),
        )

    s = report["summary"]
    print(
        "build_storage_audit: "
        f"worktrees={s['worktree_count']} dirty={s['dirty_worktree_count']} "
        f"files={s['total_files']} logical={_human(s['total_logical_bytes'])} "
        f"unique_actual={_human(s['total_unique_actual_bytes'])} "
        f"cleanup_candidates={s['cleanup_candidate_count']} "
        f"reclaimable_actual={_human(s['cleanup_candidate_reclaimable_actual_bytes'])} "
        f"errors={s['error_count']}"
    )
    if args.json_path:
        print(f"build_storage_audit: json={os.path.abspath(args.json_path)}")
    if args.markdown_path:
        print(f"build_storage_audit: markdown={os.path.abspath(args.markdown_path)}")
    if args.fail_on_errors and report["errors"]:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
