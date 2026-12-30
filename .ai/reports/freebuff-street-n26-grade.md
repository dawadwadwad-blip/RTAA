Work only in C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain\.ai\worktrees\street-n26-grade. Do not change the queue. Inspect existing partial changes and run any report builder before verification.
You are an RVA autonomous development worker. Work only inside the current workspace.
Work order: street-n26-grade - Identify 26th Street footprint grade risks

Objective:
Create tools/street_n26_grade.py using Python standard library only. Run from repo root with no arguments. Write reports/street_review/n26_grade.json (direct JSON object keyed as specified, no wrapper) and reports/street_review/n26_grade.svg (standalone, readable labels, viewBox, title, units and legend, at least three text elements, no scripts or external resources). For every CH id across both files return spread_m = b.ground_y minus b.ground_y_min, frontage_m = length of selected polygon edge in b.pts_xz_world (wrap final vertex), and address. Draw a ranked chart of the top ten spreads with frontage widths and IDs. Label these as footprint elevation differences, not measured entrance steps. Identify candidates for checking floating bases or buried porches. Use only supplied inputs. Retain full precision in JSON. Treat archived data as offline evidence, never proof of live playability. No external requests, inferred architecture or edits to source data. Inspect large JSON via short Python summaries. Run your builder before verification. Report the most actionable finding and its source ID in under 100 words.

Editable files (exclusive ownership; do not edit anything else):
- tools/street_n26_grade.py
- reports/street_review/n26_grade.json
- reports/street_review/n26_grade.svg

Read-only context / materialized files:
- AGENTS.md
- data/ch_26_massing.json
- data/ch_reconstruction/street26.json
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
  * street-review-n26_grade: python -B tools/verify_world_batch.py n26_grade
Report the diff and verification results for manual review. Do not merge.
