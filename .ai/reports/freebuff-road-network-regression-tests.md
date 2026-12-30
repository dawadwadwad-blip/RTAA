Manual Freebuff handoff. Use a separate workspace. Before starting, confirm this order is still blocked in .ai/work-orders/blocked.json in the source checkout. Stop if it was requeued or completed. Do not update the queue.

You are an RVA autonomous development worker. Work only inside the current workspace.
Work order: road-network-regression-tests - Add regression tests for road network validation edge cases

Objective:
Create tests/test_road_network_regressions.py with additional unittest regression cases for the existing tools/road_network_validate.py. Focus on: (1) malformed lane/edge links (for example edges with missing/unknown endpoint node references or malformed node links), (2) disconnected road networks or disconnected intersections, and (3) invalid intersection node references. Build small synthetic fixture JSON files inside the tests with tempfile so existing fixtures are untouched. Do not modify the validator or existing tests; characterize the validator's current deterministic behavior (structured report failures where supported, or explicit non-zero exit/exception rejection for malformed input) and ensure every new test passes against the unmodified tool. Do not modify production gameplay, road geometry, cooked assets, existing test expectations, or generated files outside the owned test file.

Editable files (exclusive ownership; do not edit anything else):
- tests/test_road_network_regressions.py

Read-only context / materialized files:
- AGENTS.md
- docs/Road_Network_Validation.md
- tests/fixtures/road_network/broken_city.json
- tests/fixtures/road_network/clean_city.json
- tests/test_road_network_validate.py
- tools/road_network_validate.py

Forbidden files/patterns:
- tools/**
- tests/test_road_network_validate.py
- tests/fixtures/**
- godot/**
- data/**
- outputs/**
- .ai/**

Rules:
- Edit only files allowed by the editable file patterns above. Never create files outside them.
- Preserve existing local changes, existing tests and existing test expectations.
- Do not change production gameplay, road geometry, cooked assets or credentials.
- Never run git merge, git push, git rebase, git reset or git checkout; never modify credentials.
- Do not invent unsupported geographic or architectural details.
- Run the verification commands below yourself and fix routine failures:
  * road-network-regression-suite: python -m unittest tests.test_road_network_validate tests.test_road_network_regressions -v
Report the diff and verification results for manual review. Do not merge.
