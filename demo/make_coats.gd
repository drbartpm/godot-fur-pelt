extends SceneTree
## Grows the demo's coats again: godot --path . --script res://demo/make_coats.gd [-- bull horse]

const Zoo := preload("res://demo/zoo.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var wanted := OS.get_cmdline_user_args()
	for kind: String in Zoo.KINDS:
		if not wanted.is_empty() and not kind in wanted:
			continue
		var n := Zoo.model(kind)
		root.add_child(n)
		Zoo.fit(n, kind)
		var mi := Zoo.mesh_of(n)
		var recipe := Zoo.recipe(kind, mi)
		var from := Time.get_ticks_msec()
		var data := PeltGrower.grow(mi, recipe)
		if data == null:
			quit(1)
			return
		ResourceSaver.save(recipe, "res://demo/coats/%s_recipe.tres" % kind)
		ResourceSaver.save(data, "res://demo/coats/%s.res" % kind, ResourceSaver.FLAG_COMPRESS)
		print("GREW %s in %.1f s, longest %.3f m, scale %.3f, comb %s, %s" % [kind, (Time.get_ticks_msec() - from) / 1000.0, data.longest, data.grown_scale, data.comb, data.triangles()])
		n.free()
	quit()
