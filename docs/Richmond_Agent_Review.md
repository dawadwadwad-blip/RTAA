# Richmond review tools

Run from RTAA-EastMain in PowerShell 7. The CLI works without registering an MCP server.

```powershell
$python = '..\.tools\rva-mcp\blender-mcp-python\Scripts\python.exe'
& $python tools/rva_review.py inspect_building '{"address":"1205 N 26th St"}'
& $python tools/rva_review.py capture_building '{"address":"CH-755104121","angle":25}'
& $python tools/rva_review.py capture_viewpoint '{"x":862,"z":-623.65,"heading":38,"eye":2}'
& $python tools/rva_review.py inspect_road '{"x":862,"z":-623.65,"heading":38,"radius":10}'
```

For stdio MCP, use the absolute path to that Python interpreter and arguments consisting of the absolute path to tools/rva_review.py followed by serve. Allow at least 200 seconds per call. The interpreter has mcp 1.30.0. For CLI only, Python 3.11+ with the standard library suffices. Override RVA_GODOT_EXE if needed.

The scene is this checkout's richmond_free_drive.tscn. Each call starts an isolated process with its own Windows user data under outputs/agent_views. Run serially on a 16 GB laptop. Captures return a PNG alongside the JSON via MCP. CLI results include file paths. Keep request.json to reproduce a view. Scene SHA identifies the top-level file only. Referenced assets can change independently.

- Heading is clockwise from -Z. Pitch is positive up. FOV is vertical. Values are degrees and distances are metres. Absolute y overrides eye height above the top walkable hit. Check elevated roads and obstructions visually.
- Building lookup reads ch_26_massing and ch_reconstruction authoring records. Check for conflicts. Frontage cameras require embedded world footprints and a usable edge. No photo match or likeness is implied. Inspect both frontal and angled views before accepting work.
- Road samples are vertical rays at one-metre intervals along a straight line. Layer 1 is a separate collision mask and may be empty. A high delta can indicate a slope, crossing or deck switch. Use the full road validator for acceptance.
- Frame timings are 30 stationary post-draw intervals after warmup. They do not predict driving performance. Reject captures with pending loads, engine errors or incorrect framing.
