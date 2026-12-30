Manual Freebuff handoff. Use a separate workspace. Before starting, confirm this order is still blocked in .ai/work-orders/blocked.json in the source checkout. Stop if it was requeued or completed. Do not update the queue.

You are an RVA autonomous development worker. Work only inside the current workspace.
Work order: street-n21-walls - Locate gaps along North 21st frontages

Objective:
Create tools/street_n21_walls.py using Python standard library only. Run from repo root with no arguments. Write reports/street_review/n21_walls.json (direct JSON object keyed as specified, no wrapper) and reports/street_review/n21_walls.svg (standalone, readable labels, viewBox, title, units and legend, at least three text elements, no scripts or external resources). For each North 21st Street wall draw wall_a_xz to wall_b_xz and the perpendicular or nearest-endpoint connection from road_xz to that segment. Key by wall_id. Return setback_m (shortest XZ distance to finite segment), width_m (segment length) and side from source. Group street order by side and station. Highlight the smallest setbacks for in-game inspection. Never call setback sidewalk clearance. Use only supplied inputs. Retain full precision in JSON. Treat archived data as offline evidence, never proof of live playability. No external requests, inferred architecture or edits to source data. Inspect large JSON via short Python summaries. Run your builder before verification. Report the most actionable finding and its source ID in under 100 words.

Editable files (exclusive ownership; do not edit anything else):
- tools/street_n21_walls.py
- reports/street_review/n21_walls.json
- reports/street_review/n21_walls.svg

Read-only context / materialized files:
- AGENTS.md
- outputs/n21/rows.json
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
  * street-review-n21_walls: python -B tools/verify_world_batch.py n21_walls
Report the diff and verification results for manual review. Do not merge.
