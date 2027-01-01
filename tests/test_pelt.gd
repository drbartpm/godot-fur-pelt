extends SceneTree
## godot --headless --path . --script res://tests/test_pelt.gd    grows coats and checks them, no graphics card
## godot --path . --script res://tests/test_pelt.gd               the same, and looks at what is drawn and how it moves

const Zoo := preload("res://demo/zoo.gd")

var bad := 0


func _initialize() -> void:
	_run.call_deferred()


func ok(name: String, good: bool, seen: Variant = "") -> void:
	print("  ", "ok   " if good else "FAIL ", name, "  ", seen)
	if not good:
		bad += 1


func _run() -> void:
	AudioServer.set_bus_mute(0, true)
	for kind: String in ["bull", "ball"]:
		_check_coat(kind)
	_check_refusals()
	if DisplayServer.get_name() != "headless":
		await _check_picture()
	print("PASS" if bad == 0 else "FAIL (%d)" % bad)
	quit(mini(bad, 1))


func _small(kind: String, mi: MeshInstance3D) -> PeltRecipe:
	var r := Zoo.recipe(kind, mi)
	r.long_hairs = 3000
	r.short_hairs = 2000
	r.guides = 128
	return r


func _check_coat(kind: String) -> void:
	var n := Zoo.model(kind)
	root.add_child(n)
	Zoo.fit(n, kind)
	var mi := Zoo.mesh_of(n)
	var r := _small(kind, mi)
	var d := PeltGrower.grow(mi, r)
	ok(kind + " grows", d != null)
	if d == null:
		return
	ok(kind + " has every part", d.long_hairs.size() == 3 and d.short_hairs != null and d.guide_count == 128 and d.guide_data.size() == 128 * (d.guide_points + 3) * 4)
	# the roots of the hairs lie on the skin, and the hairs are as long as they should be, in metres in the scene
	var binds := PeltGrower.binds_of(mi, PeltGrower.skeleton_of(mi), true)
	var faces := PackedVector3Array()
	for s in mi.mesh.get_surface_count():
		var a := mi.mesh.surface_get_arrays(s)
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		for i: int in a[Mesh.ARRAY_INDEX]:
			faces.append(_posed(binds, a, v, i))
	var a := d.long_hairs[0].surface_get_arrays(0)
	var p: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var lengths := PackedFloat32Array()
	var off := 0
	for h in range(0, p.size() / 10, 10):
		var line := PackedVector3Array()
		for k in 5:
			line.append(_posed(binds, a, p, h * 10 + k * 2))
		if h % 30 == 0 and not _on_skin(line[0], faces):
			off += 1
		var l := 0.0
		for k in 4:
			l += line[k].distance_to(line[k + 1])
		lengths.append(l)
	lengths.sort()
	ok(kind + " hairs stand on the skin", off == 0, "%d of %d off it" % [off, lengths.size() / 3])
	var middle := lengths[lengths.size() / 2]
	ok(kind + " hair length in metres", middle > 0.05 and middle < 0.17 and lengths[-1] <= d.longest * 1.2, "middle %.3f, longest %.3f of %.3f" % [middle, lengths[-1], d.longest])
	if kind == "bull":
		var furry := d.layer.surface_get_array_index_len(0) / 3
		var all := faces.size() / 3
		ok("eyes, horns and hooves stay bare", furry < all and furry > all / 2, "%d of %d triangles" % [furry, all])
		ok("surfaces of one texture are one draw", d.layer.get_surface_count() == 1)
	n.free()


## Within 1.5 mm of one of the triangles. (TriangleMesh rays miss near edges.)
func _on_skin(p: Vector3, faces: PackedVector3Array) -> bool:
	for t in range(0, faces.size(), 3):
		var x := faces[t + 1] - faces[t]
		var y := faces[t + 2] - faces[t]
		var n := x.cross(y)
		var to := p - faces[t]
		if n.length_squared() < 1e-16 or absf(to.dot(n.normalized())) > 0.0015:
			continue
		var u := to.cross(y).dot(n) / n.length_squared()
		var v := x.cross(to).dot(n) / n.length_squared()
		if u > -0.02 and v > -0.02 and u + v < 1.02:
			return true
	return false


func _posed(binds: Array[Transform3D], a: Array, v: PackedVector3Array, i: int) -> Vector3:
	if a[Mesh.ARRAY_BONES] == null:
		return binds[0] * v[i]
	var o := Vector3.ZERO
	for k in 4:
		o += binds[a[Mesh.ARRAY_BONES][i * 4 + k]] * v[i] * a[Mesh.ARRAY_WEIGHTS][i * 4 + k]
	return o


func _check_refusals() -> void:
	var n := Zoo.model("ball")
	root.add_child(n)
	var r := PeltRecipe.new()
	r.length = 0.0
	var g := PeltGrower.new()
	g.recipe = r
	ok("a coat without length is refused with a reason", g._grow(Zoo.mesh_of(n)) == null and g.error != "", g.error)
	n.free()


# ---------------------------------------------------------------- with a graphics card

func _picture() -> Image:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.resize(320, 180, Image.INTERPOLATE_BILINEAR)
	return img


func _middle(a: Image) -> Color:
	var sum := Color(0, 0, 0, 0)
	for y in 30:
		for x in 30:
			sum += a.get_pixel(145 + x, 75 + y) / 900.0
	return sum


func _differ(a: Image, b: Image) -> int:
	var n := 0
	for y in a.get_height():
		for x in a.get_width():
			var c := a.get_pixel(x, y) - b.get_pixel(x, y)
			if absf(c.r) + absf(c.g) + absf(c.b) > 0.12:
				n += 1
	return n


func _check_picture() -> void:
	root.size = Vector2i(1280, 720)
	var demo: Node = (load("res://demo/demo.tscn") as PackedScene).instantiate()
	root.add_child(demo)
	demo.panel.visible = false
	for kind: String in ["bull", "horse", "sheep"]:
		demo.animals[kind].visible = false
	demo.look = 4          # the ball: no animation of its own, whatever moves is hair
	demo.orbit = Vector3(12, -8, 2.0)
	demo.each("wind", Vector3.ZERO)
	await create_timer(1.5).timeout
	var coat: PeltCoat = demo.coats[3]
	var simulated := PeltSim.available()
	ok("simulated here" if simulated else "no simulation in this renderer: springs instead", simulated == (coat._sim != null and coat._sim.ready))
	var with_fur := await _picture()
	demo.each("visible", false)
	await create_timer(0.3).timeout
	var without := await _picture()
	ok("the coat is drawn", _differ(with_fur, without) > 1500, "%d points differ" % _differ(with_fur, without))
	var c := _middle(with_fur) - _middle(without)
	ok("the coat has the colour of the model", maxf(absf(c.r), maxf(absf(c.g), absf(c.b))) < 0.1, c)
	demo.each("visible", true)
	await create_timer(1.0).timeout
	var still := await _picture()
	var hair := _differ(with_fur, still)
	ok("no wind: the hair is at rest", hair < 150, "%d points differ" % hair)
	demo.each("wind", Vector3(12, 0, 4))
	await create_timer(1.0).timeout
	var blown := _differ(still, await _picture())
	ok("wind moves the hair", blown > 300, "%d points differ" % blown)
	demo.each("simulate", false)
	await create_timer(0.3).timeout
	var stiff := _differ(still, await _picture())
	ok("simulation off: stiff again", stiff < blown, "%d points differ" % stiff)
	demo.each("simulate", true)
	if RenderingServer.get_current_rendering_method() == "forward_plus":          # the only renderer with TAA
		root.use_taa = true
		await create_timer(1.0).timeout
		ok("motion vectors: the shaders' clock is known", coat.get_viewport().use_taa and PeltClock.split_for(root) > 0.0, PeltClock.split_for(root))
		root.use_taa = false
	# the same colour check on an animal with a skeleton, seen from its side
	demo.animals.bull.visible = true
	demo.look = 1
	demo.orbit = Vector3(-50, -8, 3.4)
	(demo.animals.bull.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer).pause()
	await create_timer(1.2).timeout
	var bull := _middle(await _picture())
	demo.each("visible", false)
	await create_timer(0.3).timeout
	bull -= _middle(await _picture())
	ok("a skinned animal has its colour too", maxf(absf(bull.r), maxf(absf(bull.g), absf(bull.b))) < 0.15, bull)
	demo.each("visible", true)
	# put on and taken off: nothing stays on the card
	await _cycle()
	var before := Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)
	var nodes := Performance.get_monitor(Performance.OBJECT_COUNT)
	for i in 6:
		await _cycle()
	var grown := (Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) - before) / 1048576.0
	var left := Performance.get_monitor(Performance.OBJECT_COUNT) - nodes
	ok("six coats on and off leave nothing behind", grown < 2.0 and left < 10, "%.1f MB, %d objects" % [grown, left])
	demo.queue_free()
	await create_timer(0.2).timeout


func _cycle() -> void:
	var n := Zoo.dressed("ball")
	root.add_child(n)
	n.position = Vector3(3.4, 1.5, 0)
	await create_timer(0.25).timeout
	n.queue_free()
	await create_timer(0.15).timeout
