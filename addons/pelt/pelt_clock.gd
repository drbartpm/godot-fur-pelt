@tool
class_name PeltClock
extends Node
## The shaders' TIME, known to scripts. With TAA or FSR2 Godot draws moving things twice: as they are, and as they were a frame ago, with last frame's
## TIME but this frame's uniforms. `split` lies between the two TIMEs, so a shader that sees TIME < split must read last frame's hair.
## Without it, simulated hair has no motion vectors and smears. One node for the whole game, made by the first coat that needs it.

const LONG_USEC := 120000          # a frame longer than this puts TIME out of step: read it again

static var _one: PeltClock

var split := 0.0
var _t := 0.0
var _last := 0.0
var _drawn := 0
var _roll := 3600.0
var _off := 0.0
var _known := false
var _count := 0
var _view: SubViewport
var _asked := 0.0
var _wall := 0
var _turn := 0


## 0 while the viewport does not need it, or until the clock has been read.
static func split_for(v: Viewport) -> float:
	if v == null or not (v.use_taa or v.scaling_3d_mode in [Viewport.SCALING_3D_MODE_FSR2, Viewport.SCALING_3D_MODE_METALFX_TEMPORAL]):
		return 0.0
	if not is_instance_valid(_one):
		if RenderingServer.get_rendering_device() == null:
			return 0.0
		_one = PeltClock.new()
		_one.name = "PeltClock"
		v.get_tree().root.add_child.call_deferred(_one, false, INTERNAL_MODE_BACK)
	return _one.split


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = -1000
	_roll = float(ProjectSettings.get_setting("rendering/limits/time/time_rollover_secs", 3600.0))
	_view = SubViewport.new()
	_view.size = Vector2i(4, 4)
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_view)
	var shader := Shader.new()          # writes TIME into two pixels
	shader.code = "shader_type canvas_item; void fragment() { float t = TIME; COLOR = UV.x < 0.5 ? vec4(floor(mod(t / 256.0, 256.0)) / 255.0, floor(mod(t, 256.0)) / 255.0, floor(fract(t) * 256.0) / 255.0, 1.0) : vec4(floor(fract(t * 256.0) * 256.0) / 255.0, 0.0, 0.0, 1.0); }"
	var rect := ColorRect.new()
	rect.size = Vector2(4, 4)
	rect.material = ShaderMaterial.new()
	(rect.material as ShaderMaterial).shader = shader
	_view.add_child(rect)
	_read_again()


func _read_again() -> void:
	_known = false
	_count = 8
	_turn += 1


func _process(delta: float) -> void:
	var drawn := Engine.get_frames_drawn()
	if drawn != _drawn:          # a frame that was not drawn did not move TIME
		_t = fmod(_t + _last, _roll)
		_drawn = drawn
	_last = delta
	var now := Time.get_ticks_usec()
	if _wall > 0 and now - _wall > LONG_USEC:
		_read_again()
	_wall = now
	if _count > 0:
		_count -= 1
		if _count == 1:
			_view.render_target_update_mode = SubViewport.UPDATE_ONCE
			_asked = _t + delta
		elif _count == 0:
			RenderingServer.call_on_render_thread(_ask.bind(_view.get_texture().get_rid(), _turn, _asked))
	split = fmod(_t + _off + delta * 0.5, _roll) if _known else 0.0


func _ask(texture: RID, turn: int, asked: float) -> void:          # fetched without waiting for the card
	var tex := RenderingServer.texture_get_rd_texture(texture)
	if tex.is_valid():
		RenderingServer.get_rendering_device().texture_get_data_async(tex, 0, _got.bind(turn, asked))


func _got(d: PackedByteArray, turn: int, asked: float) -> void:
	if turn != _turn or d.size() != 64:
		return
	_off = float(d[16]) * 256.0 + float(d[17]) + float(d[18]) / 256.0 + float(d[28]) / 65536.0 - asked
	_known = true
