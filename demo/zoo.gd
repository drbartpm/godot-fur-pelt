extends RefCounted
## The demo's animals: model, materials and what coat each wears. Used by demo.gd, and by make_coats.gd which grows the coats.

const KINDS := ["bull", "horse", "sheep", "ball"]
const NAMES := {"bull": "Highland bull", "horse": "Winter horse", "sheep": "Sheep", "ball": "No skeleton at all"}
const CLIPS := {"bull": ["Idle", "Walk", "Gallop"], "horse": ["Idle", "Walk", "Gallop"], "sheep": ["Idle", "Walk", "Run"]}
const HEIGHT := {"bull": 1.55, "horse": 1.75, "sheep": 0.95, "ball": 0.7}


static func model(kind: String) -> Node3D:
	if kind == "ball":
		var holder := Node3D.new()
		var b := MeshInstance3D.new()
		var s := SphereMesh.new()
		s.radius = 0.35
		s.height = 0.7
		b.mesh = s
		b.material_override = paint(Color(0.80, 0.62, 0.42))
		b.set_surface_override_material(0, b.material_override)
		b.position.y = 0.35
		holder.add_child(b)
		return holder
	var n: Node3D = (load("res://demo/animals/quaternius_%s.glb" % kind) as PackedScene).instantiate()
	var mi := mesh_of(n)
	for s in mi.mesh.get_surface_count():
		var called := String(mi.mesh.surface_get_material(s).resource_name)
		if kind == "bull" and called == "Main":
			mi.set_surface_override_material(s, paint(Color(0.50, 0.31, 0.18)))
		if kind == "bull" and called == "Main_Light":
			mi.set_surface_override_material(s, paint(Color(0.62, 0.45, 0.29)))
		if kind == "horse" and called == "Main":
			mi.set_surface_override_material(s, paint(Color(0.50, 0.33, 0.20)))
		if kind == "horse" and called == "Hair":
			mi.set_surface_override_material(s, paint(Color(0.86, 0.78, 0.64)))
	return n


static func paint(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.8
	return m


static func mesh_of(n: Node) -> MeshInstance3D:
	return n.find_children("*", "MeshInstance3D", true, false)[0]


## Makes the animal as tall as it should be. Call it when it is in the tree.
static func fit(n: Node3D, kind: String) -> void:
	var low := 1e9
	var high := -1e9
	var mi := mesh_of(n)
	var binds := PeltGrower.binds_of(mi, PeltGrower.skeleton_of(mi), true)
	for s in mi.mesh.get_surface_count():
		var a := mi.mesh.surface_get_arrays(s)
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		for i in v.size():
			var t := binds[a[Mesh.ARRAY_BONES][i * 4]] if a[Mesh.ARRAY_BONES] != null else binds[0]
			var y := (t * v[i]).y
			low = minf(low, y)
			high = maxf(high, y)
	n.scale *= HEIGHT[kind] / (high - low)


static func recipe(kind: String, mi: MeshInstance3D) -> PeltRecipe:
	var r := PeltRecipe.new()
	for s in mi.mesh.get_surface_count():
		var m := mi.mesh.surface_get_material(s)
		var called := String(m.resource_name) if m else ""
		if called.begins_with("Eye") or called in ["Hooves", "Horns", "Muzzle"]:
			r.bare_surfaces.append(s)
	match kind:
		"bull":
			r.length = 0.10
			r.length_by_bone = {"Neck": 0.15, "Head": 0.10, "FrontUpperLeg": 0.07, "FrontLowerLeg": 0.035, "BackUpperLeg": 0.05, "BackLowerLeg": 0.035, "Tail": 0.05, "Tail5": 0.16, "Tail6": 0.16, "Tail7": 0.16}
			r.lie_back = 0.25
		"horse":
			r.length = 0.022
			r.length_by_bone = {"Neck": 0.03, "Head": 0.012, "Ear": 0.012, "FrontLowerLeg": 0.03, "BackLowerLeg": 0.03, "Tail": 0.18}
		"sheep":
			r.length = 0.05
			r.length_by_bone = {"Head": 0.008, "FrontLeg": 0.008, "BackLeg": 0.008}
			r.wildness = 0.9
		"ball":
			r.length = 0.12
			r.longer_below = 0.0
	# a demo should be small to download; a real animal can have twice as many
	r.long_hairs = 30000
	r.short_hairs = 40000 if kind != "ball" else 12000
	r.guides = 1024
	return r


## An animal with its coat on, ready to be added to a scene.
static func dressed(kind: String) -> Node3D:
	var n := model(kind)
	var coat := PeltCoat.new()
	coat.name = "PeltCoat"
	coat.recipe = load("res://demo/coats/%s_recipe.tres" % kind)
	coat.data = load("res://demo/coats/%s.res" % kind)
	coat.hair_width = 0.0032
	mesh_of(n).add_child(coat)
	return n
