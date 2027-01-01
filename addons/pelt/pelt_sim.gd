@tool
class_name PeltSim
extends RefCounted
## Guide hairs simulated on the graphics card (shaders/sim.glsl), one per coat. Every guide is a small chain hung on the skinned skin: it springs back
## to its rest shape, feels air and wind, keeps its length and stays out of the body. The result is a texture of world offsets
## (guide x point; rows 0..K-1 = now, K..2K-1 = a frame ago) that shaders/hair.gdshader reads. All card calls run on the render thread.

const SHADER := preload("shaders/sim.glsl")

var texture := Texture2DRD.new()
var ready := false          ## the texture holds something
var stiffness := 420.0      ## 1/s2 for a 30 cm hair, shorter ones are stiffer. Too low, and every step of a gallop pumps the coat up.
var drag := 4.0             ## 1/s, how much the air holds
var damping := 18.0         ## 1/s, against the skin's own movement
var wind := Vector3.ZERO    ## m/s
var raise := 0.0            ## 0..1, the hair on top of the body stands up

var _data: PeltData
var _rd: RenderingDevice
var _shader: RID
var _pipeline: RID
var _rest: RID
var _bones: RID
var _state: RID
var _tex: RID
var _set: RID
var _reset := 1.0
var _time := 0.0
var _made := false
var _dead := false


## False in the Compatibility renderer and without a screen: the hair then moves by the simpler springs of PeltCoat.
static func available() -> bool:
	return RenderingServer.get_rendering_device() != null


func _init(data: PeltData) -> void:
	_data = data
	if available():
		RenderingServer.call_on_render_thread(_make)


func _make() -> void:
	_rd = RenderingServer.get_rendering_device()
	_shader = _rd.shader_create_from_spirv(SHADER.get_spirv())
	_pipeline = _rd.compute_pipeline_create(_shader)
	var k := _data.guide_points
	var rest := _data.guide_data.to_byte_array()
	_rest = _rd.storage_buffer_create(rest.size(), rest)
	_bones = _rd.storage_buffer_create(_data.bind_count * 48)
	_state = _rd.storage_buffer_create(_data.guide_count * k * 32)
	var f := RDTextureFormat.new()
	f.width = _data.guide_count
	f.height = k * 2
	f.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	f.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT
	_tex = _rd.texture_create(f, RDTextureView.new())
	_rd.texture_clear(_tex, Color(0, 0, 0, 0), 0, 1, 0, 1)
	var uniforms: Array[RDUniform] = []
	for i in 4:
		var u := RDUniform.new()
		u.binding = i
		u.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE if i == 3 else RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
		u.add_id([_rest, _bones, _state, _tex][i])
		uniforms.append(u)
	_set = _rd.uniform_set_create(uniforms, _shader, 0)
	_made = true


## One frame. `binds` = world transform of every bind of the skin (mesh x bone x bind pose), in bind order; a mesh without a skin gives its own transform.
func step(binds: Array[Transform3D], delta: float) -> void:
	if _dead or not _made:
		return
	if not ready:
		texture.texture_rd_rid = _tex
		ready = true
	var b := PackedFloat32Array()
	b.resize(_data.bind_count * 12)
	var i := 0
	for n in mini(binds.size(), _data.bind_count):
		var t := binds[n]
		for r in 3:
			b[i] = t.basis.x[r]
			b[i + 1] = t.basis.y[r]
			b[i + 2] = t.basis.z[r]
			b[i + 3] = t.origin[r]
			i += 4
	_time += delta
	var p := PackedFloat32Array([wind.x, wind.y, wind.z, delta, stiffness, drag, damping, _reset, _time, _data.guide_count, _data.guide_points, raise])
	_reset = 0.0
	RenderingServer.call_on_render_thread(_run.bind(b.to_byte_array(), p.to_byte_array()))


## The next step starts from the rest shape: after a teleport, or when the animal was hidden.
func reset() -> void:
	_reset = 1.0


func _run(bones: PackedByteArray, params: PackedByteArray) -> void:
	if _dead:
		return
	_rd.buffer_update(_bones, 0, bones.size(), bones)
	var l := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(l, _pipeline)
	_rd.compute_list_bind_uniform_set(l, _set, 0)
	_rd.compute_list_set_push_constant(l, params, params.size())
	_rd.compute_list_dispatch(l, ceili(_data.guide_count / 64.0), 1, 1)
	_rd.compute_list_end()


## Call it before the owner goes: the texture must not point at something freed.
func free_card() -> void:
	if _dead:
		return
	_dead = true
	ready = false
	texture.texture_rd_rid = RID()
	if available():
		RenderingServer.call_on_render_thread(_drop)


func _drop() -> void:
	for r: RID in [_set, _tex, _state, _bones, _rest, _pipeline, _shader]:
		if r.is_valid():
			_rd.free_rid(r)
