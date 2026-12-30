Work only in C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain\.ai\worktrees\street-jp-profile. Do not change the queue. Inspect existing partial changes and run any report builder before verification.
You are an RVA autonomous development worker. Work only inside the current workspace.
Work order: street-jp-profile - Plot Jefferson Park stairs and landing grades

Objective:
Create tools/street_jp_profile.py using Python standard library only. Run from repo root with no arguments. Write reports/street_review/jp_profile.json (direct JSON object keyed as specified, no wrapper) and reports/street_review/jp_profile.svg (standalone, readable labels, viewBox, title, units and legend, at least three text elements, no scripts or external resources). For each way keyed by string osm_id return kind from highway, run_m (sum of XZ segment lengths), rise_m (absolute first-to-last Y difference), length_m (summed 3D distance). Draw an elevation profile from bottom sidewalk toward overlook using connected endpoints, reversing ways where necessary. Distinguish steps from footways and mark the three named anchors at nearest profile positions. Show discontinuities rather than bridging gaps. Do not infer riser counts. Use only supplied inputs. Retain full precision in JSON. Treat archived data as offline evidence, never proof of live playability. No external requests, inferred architecture or edits to source data. Inspect large JSON via short Python summaries. Run your builder before verification. Report the most actionable finding and its source ID in under 100 words.

Editable files (exclusive ownership; do not edit anything else):
- tools/street_jp_profile.py
- reports/street_review/jp_profile.json
- reports/street_review/jp_profile.svg

Read-only context / materialized files:
- AGENTS.md
- data/jefferson_park_stairs_route.json
- tools/verify_world_batch.py

Forbidden files/patterns:
- godot/**
- data/**
- outputs/**
- tests/**
- tools/verify_world_batch.py
- AGENTS.md

Rules:
- Edit only files allowed by the editable file patterns above. Never create files outside them.
- Preserve existing local changes, existing tests and existing test expectations.
- Do not change production gameplay, road geometry, cooked assets or credentials.
- Never run git merge, git push, git rebase, git reset or git checkout; never modify credentials.
- Do not invent unsupported geographic or architectural details.
- Run the verification commands below yourself and fix routine failures:
  * street-review-jp_profile: python -B tools/verify_world_batch.py jp_profile
Report the diff and verification results for manual review. Do not merge.
