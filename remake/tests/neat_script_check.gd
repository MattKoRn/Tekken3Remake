extends SceneTree
## Load a script with project autoloads registered, without instantiating it.
## godot --headless --path remake --script res://tests/neat_script_check.gd -- res://app/game.gd

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or not args[0].begins_with("res://") or not args[0].ends_with(".gd"):
		printerr("Expected one res:// GDScript path")
		quit(1)
		return
	var path := args[0]
	var script := load(path) as GDScript
	if script == null or not script.can_instantiate():
		printerr("Failed to compile script: " + path)
		quit(1)
		return
	print("Script check passed: " + path)
	quit(0)
