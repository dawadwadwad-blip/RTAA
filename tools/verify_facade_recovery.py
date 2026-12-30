"""Prove cold, warm and interrupted fitting against copies of the same local batch."""
import ctypes
import os
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

from build_facades import godot
from facade_area import OUT, read, sha, write
from fit_facade_openings import fit

BATCH = OUT/"ten-building-batch"


def worker(folder):
    from evaluate_facade_openings import run
    rows = run(batch=folder)
    profiles, _ = fit(read(folder/"wall-alignment/report.json"), rows)
    write(folder/"profiles.json",profiles)
    write(folder/"memory.json", dict(peak_working_set_bytes=peak_working_set()))


def peak_working_set():
    class ProcessMemory(ctypes.Structure):
        _fields_ = [("size",ctypes.c_ulong),("page_faults",ctypes.c_ulong)] + [
            (name,ctypes.c_size_t) for name in ("peak_working_set","working_set","peak_paged_pool",
                                              "paged_pool","peak_nonpaged_pool","nonpaged_pool",
                                              "page_file","peak_page_file")
        ]
    get_memory = ctypes.WinDLL("psapi",use_last_error=True).GetProcessMemoryInfo
    get_memory.argtypes = (ctypes.c_void_p, ctypes.POINTER(ProcessMemory), ctypes.c_ulong)
    memory = ProcessMemory()
    memory.size = ctypes.sizeof(memory)
    current_process = ctypes.WinDLL("kernel32").GetCurrentProcess
    current_process.restype = ctypes.c_void_p
    if not get_memory(current_process(),ctypes.byref(memory),memory.size):
        raise ctypes.WinError(ctypes.get_last_error())
    return memory.peak_working_set


def measure(folder):
    started = time.perf_counter()
    subprocess.run([sys.executable,__file__,"--worker",folder],check=True,
                   env=os.environ | {"RVA_DETECTION_CACHE":str(folder/"detection-cache")})
    return dict(seconds=round(time.perf_counter()-started,3),**read(folder/"memory.json"))


def meshes(folder):
    result = folder/"mesh-hashes.json"
    godot(["--script","res://tools/hash_facade_openings.gd"],"ten-building-batch/retry-bake",
          env={"RVA_RETRY_PROFILES":str(folder/"profiles.json"),"RVA_RETRY_MESH_HASHES":str(result)})
    return read(result)


def run():
    with tempfile.TemporaryDirectory(prefix="offline-fit-",dir=BATCH) as name:
        folder = Path(name)
        (folder/"wall-alignment").mkdir()
        shutil.copy2(BATCH/"wall-alignment/report.json",folder/"wall-alignment/report.json")
        cold = measure(folder)
        reference = meshes(folder)
        evaluation = folder/"rectified-evaluation"
        profile_digest = sha(folder/"profiles.json")
        before = {p.name:sha(p) for p in evaluation.glob("*") if p.suffix in {".jpg",".png"}}
        warm = measure(folder)
        # Simulate a missing raster and an interrupted atomic JSON write in the copy.
        (evaluation/"3788059554801533-mask.png").unlink()
        (evaluation/"3788059554801533-evaluation.json.tmp").write_text("{")
        recovered = measure(folder)
        after = {p.name:sha(p) for p in evaluation.glob("*") if p.suffix in {".jpg",".png"}}
        assert before==after and profile_digest==sha(folder/"profiles.json")
        assert reference==meshes(folder)
        profiles = read(folder/"profiles.json")
        expected_walls = set(profiles)
        for profile in profiles.values():
            corner = profile.get("corner_treatment")
            if corner:
                expected_walls.update([corner["frontage"],corner["return"]])
        assert set(reference)==expected_walls
        siding = next(key for key,p in profiles.items() if p["family"]=="siding")
        profiles[siding]["openings"][0]["size_m"][0] *= 0.97
        write(folder/"profiles.json",profiles)
        altered_meshes = meshes(folder)
        affected_walls = sorted(key for key in reference if altered_meshes[key]!=reference[key])
        assert affected_walls==[siding]
        size = sum(p.stat().st_size for p in folder.rglob("*") if p.is_file())
        write(BATCH/"offline-retry.json",dict(cold=cold,warm=warm,retry=recovered,
              fitted_profile_sha256=profile_digest,render_mesh_buffers_sha256=reference,
              recovered_image_files=len(before),derived_working_bytes=size,profile_trial_changed_meshes=affected_walls,
              scope="Four local views, fresh detector and rectification caches, startup included. Raw imagery, weights and alignment preexist. Mesh validation is outside timed fitting."))


if __name__=="__main__":
    if len(sys.argv)>1 and sys.argv[1]=="--worker":
        worker(Path(sys.argv[2]))
    else:
        run()
