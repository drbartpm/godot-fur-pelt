extends SceneTree
## Pictures of the demo into res://shots (not in git): godot --path . --script res://tests/shots.gd -- [name ...]

const SHOTS := {          # what to look at, orbit, pace, settings
	"all": [0, Vector3(12, -9, 9.0), 0, {}],
	"bull": [1, Vector3(12, -8, 3.4), 0, {}],
	"bull_near": [1, Vector3(20, -6, 1.5), 0, {"aim": Vector3(0.45, 0.1, 0.75)}],
	"bull_bare": [1, Vector3(12, -8, 3.4), 0, {"visible": false}],
	"bull_run": [1, Vector3(-50, -8, 4.0), 2, {}],
	"horse": [2, Vector3(12, -8, 3.6), 0, {}],
	"sheep": [3, Vector3(12, -8, 2.4), 0, {}],
	"ball": [4, Vector3(12, -8, 2.0), 0, {}],
	"raised": [1, Vector3(12, -8, 3.4), 0, {"raise": 1.0}],
	"wind": [1, Vector3(12, -8, 3.4), 0, {"wind": Vector3(12, 0, 4)}],
}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	AudioServer.set_bus_mute(0, true)
	root.size = Vector2i(1280, 720)
	DirAccess.make_dir_recursive_absolute("res://shots")
	FileAccess.open("res://shots/.gdignore", FileAccess.WRITE)
	var demo: Node = (load("res://demo/demo.tscn") as PackedScene).instantiate()
	root.add_child(demo)
	demo.panel.visible = OS.has_environment("PANEL")
	root.use_taa = OS.has_environment("TAA")
	var wanted := OS.get_cmdline_user_args()
	for shot: String in SHOTS:
		if not wanted.is_empty() and not shot in wanted:
			continue
		var s: Array = SHOTS[shot]
		for k: Array in [["visible", true], ["raise", 0.0], ["wind", Vector3(2, 0, 0.7)]]:
			demo.each(k[0], s[3].get(k[0], k[1]))
		demo.aim = s[3].get("aim", Vector3.ZERO)
		demo.look = s[0]
		demo.orbit = s[1]
		demo.set_pace(s[2])
		await create_timer(1.6).timeout
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_jpg("res://shots/%s%s.jpg" % [OS.get_environment("TAG"), shot], 0.92)
		print("SHOT ", shot)
	quit()
