extends Node3D
## Four coats on a turntable of controls. Drag = look around, wheel = nearer or farther, panel = everything a PeltCoat can do while it runs.

const Zoo := preload("res://demo/zoo.gd")
const SPOTS := {"bull": Vector3(-3.4, 0, 0), "horse": Vector3(-0.7, 0, -0.5), "sheep": Vector3(1.7, 0, 0.1), "ball": Vector3(3.4, 0, 0.4)}
const LOOKS := ["All", "Highland bull", "Winter horse", "Sheep", "No skeleton at all"]

var animals := {}
var coats: Array[PeltCoat] = []
var pace := 0
var look := 0
var orbit := Vector3(12, -9, 9.0)
var camera := Camera3D.new()
var info := Label.new()
var panel: Control
var aim := Vector3.ZERO          # looks beside the middle of the animal
var _at := Vector3(0, 0.8, 0)
var _time := 0.0


func _ready() -> void:
	_stage()
	for kind: String in Zoo.KINDS:
		var n := Zoo.dressed(kind)
		add_child(n)
		Zoo.fit(n, kind)
		n.position = SPOTS[kind]
		n.rotation.y = deg_to_rad(35)
		animals[kind] = n
		coats.append(Zoo.mesh_of(n).get_node("PeltCoat"))
	_panel()
	set_pace(0)


func _stage() -> void:
	var world := WorldEnvironment.new()
	var e := Environment.new()
	var sky := Sky.new()
	var sky_look := ProceduralSkyMaterial.new()
	sky_look.sky_horizon_color = Color(0.72, 0.76, 0.80)
	sky_look.ground_horizon_color = Color(0.62, 0.63, 0.60)
	sky_look.ground_bottom_color = Color(0.25, 0.26, 0.22)
	sky.sky_material = sky_look
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	e.ssao_enabled = RenderingServer.get_current_rendering_method() != "mobile"
	world.environment = e
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38, -35, 0)
	sun.light_color = Color(1.0, 0.94, 0.85)
	sun.light_energy = 1.5
	sun.shadow_enabled = true
	add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(80, 80)
	ground.mesh = plane
	ground.material_override = Zoo.paint(Color(0.36, 0.38, 0.28))
	add_child(ground)
	camera.fov = 40
	add_child(camera)


## 0 = stand, 1 = walk, 2 = run
func set_pace(p: int) -> void:
	pace = p
	for kind: String in Zoo.CLIPS:
		var player: AnimationPlayer = animals[kind].find_children("*", "AnimationPlayer", true, false)[0]
		for clip in player.get_animation_list():
			if clip.get_slice("|", clip.get_slice_count("|") - 1) == Zoo.CLIPS[kind][p]:
				player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
				player.play(clip, 0.3)
				break


func each(what: String, value: Variant) -> void:
	for c in coats:
		c.set(what, value)


func _process(delta: float) -> void:
	_time += delta
	var ball: Node3D = animals.ball
	ball.position.y = [0.0, 0.25, 0.6][pace] * absf(sin(_time * 4.0))
	ball.rotation.y += delta * [0.0, 1.0, 3.0][pace]
	var want := Vector3(0, 0.8, 0)
	if look > 0:
		var kind: String = Zoo.KINDS[look - 1]
		want = SPOTS[kind] + Vector3.UP * Zoo.HEIGHT[kind] * 0.62 + aim
	_at = _at.lerp(want, 1.0 - exp(-8.0 * delta))
	camera.position = _at + Basis.from_euler(Vector3(deg_to_rad(orbit.y), deg_to_rad(orbit.x), 0)) * Vector3(0, 0, orbit.z)
	camera.position.y = maxf(camera.position.y, 0.1)
	camera.look_at(_at)
	camera.h_offset = -0.12 * orbit.z if panel.visible else 0.0          # the panel covers the left side
	info.text = "%d fps" % Engine.get_frames_per_second()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		orbit.x -= event.relative.x * 0.3
		orbit.y = clampf(orbit.y - event.relative.y * 0.3, -85, 10)
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			orbit.z = maxf(orbit.z * 0.9, 0.6)
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			orbit.z = minf(orbit.z * 1.1, 60.0)


# ---------------------------------------------------------------- the panel

func _panel() -> void:
	var canvas := CanvasLayer.new()
	add_child(canvas)
	var box := PanelContainer.new()
	box.position = Vector2(16, 16)
	box.custom_minimum_size.x = 300
	canvas.add_child(box)
	panel = box
	var list := VBoxContainer.new()
	box.add_child(list)
	list.add_child(info)
	_choice(list, "Look at", LOOKS, func(i: int) -> void:
		look = i
		orbit.z = 9.0 if i == 0 else 3.2)
	_choice(list, "Pace", ["Stand", "Walk", "Run"], set_pace)
	_slider(list, "Wind", 0, 12, 2, func(v: float) -> void: each("wind", Vector3(v, 0, v * 0.35)))
	_slider(list, "Stiffness", 50, 1500, 420, func(v: float) -> void: each("stiffness", v))
	_slider(list, "Raised fur", 0, 1, 0, func(v: float) -> void: each("raise", v))
	_slider(list, "Hairs drawn", 0, 1, 1, func(v: float) -> void: each("density", v))
	_slider(list, "Layers", 0, 24, 12, func(v: float) -> void: each("layers", int(v)))
	_switch(list, "Simulated hair", func(on: bool) -> void: each("simulate", on))
	_switch(list, "Short hairs up close", func(on: bool) -> void: each("short_hairs_within", 5.0 if on else 0.0))
	_switch(list, "Coat on", func(on: bool) -> void: each("visible", on))


func _choice(list: Control, title: String, names: Array, done: Callable) -> void:
	var row := _row(list, title)
	var b := OptionButton.new()
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for n: String in names:
		b.add_item(n)
	b.item_selected.connect(done)
	row.add_child(b)


func _slider(list: Control, title: String, from: float, to: float, at: float, done: Callable) -> void:
	var row := _row(list, title)
	var s := HSlider.new()
	s.min_value = from
	s.max_value = to
	s.step = 1.0 if to > 20.0 else 0.01
	s.value = at
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.value_changed.connect(done)
	row.add_child(s)


func _switch(list: Control, title: String, done: Callable) -> void:
	var c := CheckBox.new()
	c.text = title
	c.button_pressed = true
	c.toggled.connect(done)
	list.add_child(c)


func _row(list: Control, title: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = title
	l.custom_minimum_size.x = 110
	row.add_child(l)
	list.add_child(row)
	return row
