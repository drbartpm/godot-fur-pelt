extends SceneTree
## What the bull's coat costs on this graphics card: the coat shown and hidden in turns, middle of all frames. About 40 s, with nothing else on the card.
## godot --path . --script res://tests/measure.gd


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	AudioServer.set_bus_mute(0, true)
	root.size = Vector2i(1920, 1080)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var demo: Node = (load("res://demo/demo.tscn") as PackedScene).instantiate()
	root.add_child(demo)
	demo.panel.visible = false
	for kind: String in ["horse", "sheep", "ball"]:
		demo.animals[kind].queue_free()
	demo.set_process(false)
	var coat: PeltCoat = demo.coats[0]
	demo.coats.assign([coat])
	var view := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(view, true)
	for far: float in [2.2, 5.0, 12.0, 30.0]:
		demo.camera.position = Vector3(-3.4, 1.4, 0) + Vector3(0.45, 0.1, 1.0).normalized() * far
		demo.camera.look_at(Vector3(-3.4, 0.9, 0))
		for what: Array in [["whole coat", {}], ["without simulation", {"simulate": false}], ["without short hairs", {"short_hairs_within": 0.0}]]:
			if far != 2.2 and what[0] != "whole coat":
				continue
			for k: String in what[1]:
				coat.set(k, what[1][k])
			var card := {true: [], false: []}
			var script := {true: [], false: []}
			for turn in 10:
				var on := turn % 2 == 0
				coat.visible = on
				await create_timer(0.2).timeout
				var end := Time.get_ticks_msec() + 350
				while Time.get_ticks_msec() < end:
					await process_frame
					card[on].append(RenderingServer.viewport_get_measured_render_time_gpu(view))
					script[on].append(RenderingServer.viewport_get_measured_render_time_cpu(view))
			print("COST from %.1f m, %s: card %.2f ms (scene without it %.2f), render thread %.2f ms" % [far, what[0], _mid(card[true]) - _mid(card[false]), _mid(card[false]), _mid(script[true]) - _mid(script[false])])
			coat.simulate = true
			coat.short_hairs_within = 5.0
	quit()


func _mid(a: Array) -> float:
	a.sort()
	return a[a.size() / 2]
