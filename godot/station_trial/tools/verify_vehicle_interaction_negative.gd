extends SceneTree
## Run the real vehicle interaction gate against test-only faults.
## Every fault must make verify_vehicle_interaction.gd fail with the expected check.

const GATE := "res://tools/verify_vehicle_interaction.gd"
const FAULTS := {
	"moving_exit": "A moving truck allowed exit",
	"blocked_exit": "The player exited with both doors obstructed",
	"remote_entry": "Remote entry was allowed",
	"no_passenger_fallback": "The alternate door did not produce a supported exit",
	"reject_entry": "Walking back missed re-entry into the original truck",
	"double_toggle": "The alternate door did not produce a supported exit",
	"missing_feedback": "A moving truck did not show the stop restriction",
}


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var executable := OS.get_executable_path()
	var project := ProjectSettings.globalize_path("res://")
	var missed: Array[String] = []
	for fault: String in FAULTS:
		var output: Array = []
		var args := PackedStringArray([
			"--headless", "--fixed-fps", "60", "--path", project,
			"--script", GATE, "--", "--negative-control=" + fault,
		])
		var code := OS.execute(executable, args, output, true)
		var text := "\n".join(output)
		var expected: String = FAULTS[fault]
		if code != 0 and text.contains(expected):
			print("PASS: negative control '%s' caught: %s" % [fault, expected])
		else:
			missed.append(fault)
			print("FAIL: negative control '%s' was not caught (exit %d, expected '%s')" % [fault, code, expected])
			print(text.right(1500))
	if missed.is_empty():
		print("PASS: %d vehicle interaction negative controls caught." % FAULTS.size())
		quit(0)
	else:
		print("FAIL: %d of %d negative controls missed: %s" % [missed.size(), FAULTS.size(), str(missed)])
		quit(1)
