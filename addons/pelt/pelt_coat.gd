@tool
class_name PeltCoat
extends Node3D
## Fur for a MeshInstance3D, skinned or not. Put it under the mesh, give it a PeltRecipe, press "Grow the coat".
## Three things are drawn: short fur in layers, short single hairs from close by, and long hairs that hang on simulated guide hairs.
## The mesh and its material are not changed. The editor shows the coat too.

## [from metres, to metres, width of a hair] of the three meshes of long hairs
const LEVELS := [[0.0, 7.0, 1.0], [7.0, 16.0, 1.75], [16.0, 90.0, 2.9]]
const OVERLAP := 0.6                 # the levels overlap a little: no gap at the change
const LAYER_SHADER := preload("shaders/layer.gdshader")
const HAIR_SHADER := preload("shaders/hair.gdshader")

## The mesh that wears the coat. Empty = the parent.
@export var target: MeshInstance3D:
	set(v):
		target = v
		_rebuild()
## What to grow.
@export var recipe: PeltRecipe
@export_tool_button("Grow the coat", "Reload") var grow_button := grow_and_save
## What was grown. Kept in its own .res file.
@export var data: PeltData:
	set(v):
		data = v
		_rebuild()

@export_group("Look")
@export var tint := Color.WHITE:
	set(v):
		tint = v
		_dress()
## Thickness of a hair near the root.
@export_range(0.0005, 0.01, 0.0001, "suffix:m") var hair_width := 0.0022:
	set(v):
		hair_width = v
		_dress()
## Share of the hairs that is drawn.
@export_range(0.0, 1.0, 0.01) var density := 1.0:
	set(v):
		density = v
		_dress()
## Hairs per metre in the layers.
@export_range(50.0, 1000.0, 5.0) var grain := 260.0:
	set(v):
		grain = v
		_dress()

@export_group("Movement")
## Off = the hair is carried along stiffly.
@export var simulate := true:
	set(v):
		simulate = v
		if _sim:
			_sim.reset()
		_dress()
## Wind in metres a second, world space.
@export var wind := Vector3(2.0, 0.0, 0.7):
	set(v):
		wind = v
		_dress()
@export_range(50.0, 1500.0, 5.0) var stiffness := 420.0
## Raised hackles.
@export_range(0.0, 1.0, 0.01) var raise := 0.0

@export_group("Cost")
## Drawings of the short fur, one over the other. Each is one draw call per colour texture.
@export_range(0, 24) var layers := 12:
	set(v):
		layers = v
		_rebuild()
## The short single hairs are there within this distance. 0 = never.
@export_range(0.0, 20.0, 0.1, "suffix:m") var short_hairs_within := 5.0:
	set(v):
		short_hairs_within = v
		_dress()
## Stretches the distances at which fewer hairs are drawn. Below 1 = cheaper.
@export_range(0.1, 4.0, 0.05) var detail := 1.0:
	set(v):
		detail = v
		_dress()

var _mi: MeshInstance3D
var _sk: Skeleton3D
var _sim: PeltSim
var _layer_node: MeshInstance3D
var _short_node: MeshInstance3D
var _long_nodes: Array[MeshInstance3D] = []
var _layer_mats: Array[ShaderMaterial] = []
var _pose: Array[Transform3D] = []          # per bind: bone x bind pose, as last posed
var _bones := PackedInt32Array()
var _queued := false
var _points := -1
var _scale := 0.0
var _place := Vector3.ZERO
var _speed := Vector3.ZERO
var _lag := Vector3.ZERO
var _lag_speed := Vector3.ZERO
var _fresh := true


func _enter_tree() -> void:
	_rebuild()


func _exit_tree() -> void:
	_strip()


## Grow a new coat from the recipe. Takes 10 to 30 seconds; the game stands still meanwhile, so do it in the editor or behind a loading screen.
func grow() -> bool:
	if recipe == null:
		recipe = PeltRecipe.new()
	var fresh := PeltGrower.grow(_wearer(), recipe)
	if fresh == null:
		return false
	data = fresh
	return true


## The button: grow, and keep the result in a file of its own (an .tscn with a coat inside would be a hundred MB of text).
func grow_and_save() -> void:
	var path := data.resource_path if data and data.resource_path.ends_with(".res") else ""
	if not grow():
		return
	if path == "":
		DirAccess.make_dir_recursive_absolute("res://pelt_coats")
		var stem := "res://pelt_coats/%s_%s" % [String(PeltGrower.model_root(_wearer()).name).to_snake_case(), String(_wearer().name).to_snake_case()]
		path = stem + ".res"
		var n := 2
		while FileAccess.file_exists(path):          # never write over another animal's coat
			path = "%s_%d.res" % [stem, n]
			n += 1
	var err := ResourceSaver.save(data, path, ResourceSaver.FLAG_COMPRESS)
	if err != OK:
		push_error("Pelt: could not save %s (%s)" % [path, error_string(err)])
		return
	data.take_over_path(path)
	notify_property_list_changed()
	print("Pelt: grew ", path, " ", data.triangles())


## Start again from the rest shape: call it after a teleport of less than 2 m (longer ones are noticed).
func reset() -> void:
	_fresh = true
	if _sim:
		_sim.reset()


func _get_configuration_warnings() -> PackedStringArray:
	if _wearer() == null:
		return ["Put this node under a MeshInstance3D, or set `target`."]
	if data == null:
		return ["No coat yet: press \"Grow the coat\"."]
	return []


func _wearer() -> MeshInstance3D:
	return target if target else get_parent() as MeshInstance3D


# ---------------------------------------------------------------- putting it on

func _rebuild() -> void:
	if _queued or not is_inside_tree():
		return
	_queued = true
	_build.call_deferred()          # (the parent may still be busy with its children)


func _strip() -> void:
	if RenderingServer.frame_pre_draw.is_connected(_draw_soon):
		RenderingServer.frame_pre_draw.disconnect(_draw_soon)
	if is_instance_valid(_sk) and _sk.skeleton_updated.is_connected(_posed):
		_sk.skeleton_updated.disconnect(_posed)
	if _sim:
		for n in _long_nodes:
			if is_instance_valid(n):
				(n.material_override as ShaderMaterial).set_shader_parameter("offs", null)
		_sim.free_card()
		_sim = null
	for n: Variant in [_layer_node, _short_node] + _long_nodes:
		if is_instance_valid(n):
			n.queue_free()
	_layer_node = null
	_short_node = null
	_long_nodes.clear()
	_layer_mats.clear()


func _build() -> void:
	_queued = false
	_strip()
	update_configuration_warnings()
	_mi = _wearer()
	if data == null or _mi == null or not is_inside_tree():
		return
	_sk = PeltGrower.skeleton_of(_mi)
	var binds := _mi.skin.get_bind_count() if _sk else 1
	if binds != data.bind_count:
		push_warning("Pelt: this coat was grown for a skin with %d binds, the mesh has %d. Grow it again." % [data.bind_count, binds])
		return
	if layers > 0:
		_layer_node = _part(data.layer)
		for s in data.layer.get_surface_count():
			var last: ShaderMaterial = null
			for i in layers:
				var m := ShaderMaterial.new()
				m.shader = LAYER_SHADER
				m.set_shader_parameter("tex", data.layer_textures[s])
				m.set_shader_parameter("h", (i + 1.0) / layers)
				if last:
					last.next_pass = m
				else:
					_layer_node.set_surface_override_material(s, m)
				last = m
				_layer_mats.append(m)
	if data.short_hairs:
		_short_node = _part(data.short_hairs, _hair_material())
	for m in data.long_hairs:
		_long_nodes.append(_part(m, _hair_material()))
	if data.guide_count > 0 and PeltSim.available():
		_sim = PeltSim.new(data)
	_bones.clear()
	_pose.clear()
	if _sk:
		for i in binds:
			_bones.append(PeltGrower.bind_bone(_mi.skin, _sk, i))
		_sk.skeleton_updated.connect(_posed)
		_posed()
	else:
		_pose.append(Transform3D.IDENTITY)
	_scale = 0.0
	_fresh = true
	_dress()
	RenderingServer.frame_pre_draw.connect(_draw_soon)


func _hair_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = HAIR_SHADER
	m.set_shader_parameter("no_tangent", _sk != null and not PeltSim.available())
	return m


func _part(mesh: Mesh, m: Material = null) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = m
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.extra_cull_margin = data.longest * 2.0 * maxf(1.0, PeltGrower._scale_of(_mi.global_basis) / data.grown_scale)
	n.layers = _mi.layers
	_mi.add_child(n, false, INTERNAL_MODE_BACK)
	if _sk:
		n.skin = _mi.skin
		n.skeleton = n.get_path_to(_sk)
	return n


func _dress() -> void:
	if _mi == null or data == null:
		return
	var linear := tint.srgb_to_linear()
	var dye := Vector3(linear.r, linear.g, linear.b)
	var short := _short_node != null and short_hairs_within > 0.0
	for m in _layer_mats:
		for p: Array in [["tint", dye], ["longest", data.longest], ["unit", 1.0 / data.grown_scale], ["grain", grain], ["comb", data.comb], ["tallest_near", 0.010 if short else 0.055], ["near", short_hairs_within]]:
			m.set_shader_parameter(p[0], p[1])
	if _layer_node:
		_layer_node.visibility_range_end = LEVELS[-1][1] * detail
	for i in _long_nodes.size():
		var n := _long_nodes[i]
		n.visibility_range_begin = LEVELS[i][0] * detail
		n.visibility_range_end = LEVELS[i][1] * detail + OVERLAP
		_dress_hair(n, dye, LEVELS[i][2], 0.0, 1.0)
	if _short_node:
		_short_node.visible = short
		_short_node.visibility_range_end = short_hairs_within + 2.0          # (+ 2: the range counts from the animal's middle)
		_dress_hair(_short_node, dye, 1.0, short_hairs_within, 0.5)
	_points = -1


func _dress_hair(n: MeshInstance3D, dye: Vector3, fatten: float, near: float, sway: float) -> void:
	var m: ShaderMaterial = n.material_override
	for p: Array in [["tint", dye], ["longest", data.longest], ["width", hair_width], ["fatten", fatten], ["density", density], ["near", near], ["wind", wind * 0.018], ["sway_k", sway if simulate else 0.0]]:
		m.set_shader_parameter(p[0], p[1])


# ---------------------------------------------------------------- every frame

## The skeleton stands in this frame's pose, after all its modifiers. (Read later, the modifiers' work is gone again.)
func _posed() -> void:
	_pose.resize(_bones.size())
	for i in _bones.size():
		_pose[i] = (_sk.get_bone_global_pose(_bones[i]) if _bones[i] >= 0 else Transform3D.IDENTITY) * _mi.skin.get_bind_pose(i)


## Just before the frame is drawn: everything stands where it will be drawn.
func _draw_soon() -> void:
	if not is_instance_valid(_mi) or not _mi.is_inside_tree():
		return
	if not _mi.is_visible_in_tree() or not visible:
		_show(visible)
		reset()
		return
	_show(true)
	var g := _mi.global_transform
	var s := PeltGrower._scale_of(g.basis) / data.grown_scale
	if not is_equal_approx(s, _scale):
		_scale = s
		for n in _long_nodes + [_short_node]:
			if n:
				n.material_override.set_shader_parameter("size", s)
	var dt := get_process_delta_time() if can_process() or Engine.is_editor_hint() else 0.0
	if dt <= 0.0:
		return
	if _sim and simulate:
		_sim.wind = wind
		_sim.stiffness = stiffness
		_sim.raise = raise
		var world: Array[Transform3D] = []
		for p in _pose:
			world.append(g * p)
		_sim.step(world, dt)
	var points := data.guide_points if _sim and simulate and _sim.ready else 0
	if points != _points:
		_points = points
		for n in _long_nodes:
			n.material_override.set_shader_parameter("points", points)
			n.material_override.set_shader_parameter("offs", _sim.texture if points > 0 else null)
	if points > 0:
		var split := PeltClock.split_for(get_viewport())
		for n in _long_nodes:
			n.material_override.set_shader_parameter("split", split)
	_swing(g.origin, minf(dt, 0.05), points > 0)


## The hairs without guides: the animal's speed pushes their tips back, a change of speed swings them.
func _swing(at: Vector3, dt: float, short_only: bool) -> void:
	if _fresh or at.distance_to(_place) > 2.0:
		_speed = Vector3.ZERO
		_lag = Vector3.ZERO
		_lag_speed = Vector3.ZERO
		_place = at
		_fresh = false
	_speed = _speed.lerp((at - _place) / dt, 1.0 - exp(-dt / 0.05))
	_place = at
	var want := (-_speed * 0.065).limit_length(0.8)
	_lag_speed += ((want - _lag) * 90.0 - _lag_speed * 9.0) * dt
	_lag = (_lag + _lag_speed * dt).limit_length(1.0)
	var out := _lag if simulate else Vector3.ZERO
	if _short_node:
		_short_node.material_override.set_shader_parameter("lag", out)
	if not short_only:
		for n in _long_nodes:
			n.material_override.set_shader_parameter("lag", out)


func _show(on: bool) -> void:
	if _layer_node:
		_layer_node.visible = on
	for n in _long_nodes:
		n.visible = on
	if _short_node:
		_short_node.visible = on and short_hairs_within > 0.0
