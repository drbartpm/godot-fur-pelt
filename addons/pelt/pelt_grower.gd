@tool
class_name PeltGrower
extends RefCounted
## Grows a coat on any mesh, skinned or not: reads the model as it stands in the scene and a PeltRecipe, returns a PeltData. Takes 10 to 30 seconds.
## All work is done in "coat space": metres, upright, in the axes of the model's top node, with the bones at rest.

const POINTS := 5                    # points of a guide hair
const MIN_FUR := 0.003               # metres; shorter = bare
const NEAR_SHORT := 0.045            # the short single hairs are never longer than this

var recipe: PeltRecipe
var error := ""

var _rng := RandomNumberGenerator.new()
var _to_coat: Array[Transform3D] = []          # per bind: mesh space at rest -> coat space
var _length_of: PackedFloat32Array = []        # per bind: metres of fur, -1 = the common length
var _limb: PackedByteArray = []                # per bind: 1 = part of a limb

# the skin, all surfaces in one, in coat space
var _pos := PackedVector3Array()
var _nor := PackedVector3Array()
var _uv := PackedVector2Array()
var _col := PackedColorArray()
var _bone := PackedInt32Array()
var _weight := PackedFloat32Array()
var _index := PackedInt32Array()
var _len := PackedFloat32Array()
var _limb_share := PackedFloat32Array()
var _raw := PackedVector3Array()               # the same corners in the mesh's own space
var _group := PackedInt32Array()               # per triangle: which colour texture
var _textures: Array[Texture2D] = []
var _images: Array[Image] = []
var _longest := 0.0
var _comb := Vector3.ZERO

# where hairs are sown
var _sum := PackedFloat32Array()
var _tri := PackedInt32Array()
var _spacing := 0.05
var _guides := []                              # [place, normal, length]
var _grid := {}


## The whole thing. Returns null and prints why if it cannot be done.
static func grow(mi: MeshInstance3D, with: PeltRecipe) -> PeltData:
	var g := PeltGrower.new()
	g.recipe = with
	var data := g._grow(mi)
	if data == null:
		push_error("Pelt: " + g.error)
	return data


## The topmost node of an imported model: the recipe's axes and boxes are in its space.
static func model_root(mi: Node3D) -> Node3D:
	var n: Node = mi
	while n:
		if n is Node3D and n.scene_file_path != "":
			return n
		n = n.get_parent()
	return mi


## World transform of every bind of the skin; a mesh without a skeleton has one: its own.
static func binds_of(mi: MeshInstance3D, sk: Skeleton3D, at_rest: bool) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	if sk == null or mi.skin == null:
		out.append(mi.global_transform)
		return out
	for i in mi.skin.get_bind_count():
		var b := bind_bone(mi.skin, sk, i)
		var pose := Transform3D.IDENTITY
		if b >= 0:
			pose = sk.get_bone_global_rest(b) if at_rest else sk.get_bone_global_pose(b)
		out.append(mi.global_transform * pose * mi.skin.get_bind_pose(i))
	return out


static func bind_bone(skin: Skin, sk: Skeleton3D, i: int) -> int:
	return sk.find_bone(skin.get_bind_name(i)) if skin.get_bind_name(i) != &"" else skin.get_bind_bone(i)


static func skeleton_of(mi: MeshInstance3D) -> Skeleton3D:
	return mi.get_node_or_null(mi.skeleton) as Skeleton3D if mi.skin else null


func _grow(mi: MeshInstance3D) -> PeltData:
	if mi == null or mi.mesh == null:
		error = "there is no mesh to put a coat on."
		return null
	if not mi.is_inside_tree():
		error = "the mesh must be in a scene, so that its size is known."
		return null
	_rng.seed = recipe.random_seed
	var top := model_root(mi)
	var sk := skeleton_of(mi)
	var upright := Transform3D(top.global_basis.orthonormalized(), top.global_position).affine_inverse()
	for t in binds_of(mi, sk, true):
		_to_coat.append(upright * t)
	_read_bones(mi, sk)
	var front := recipe.front.normalized() if recipe.front.length() > 0.01 else Vector3(0, 0, 1)
	_comb = (Vector3.DOWN * (1.0 - recipe.lie_back) - front * recipe.lie_back).normalized()
	if not _read_skin(mi):
		return null
	_lengths()
	var data := PeltData.new()
	data.grown_scale = _scale_of(mi.global_basis)
	data.comb = ((upright.basis * mi.global_basis).inverse() * _comb).normalized()
	data.longest = maxf(_longest, 0.01)
	data.bind_count = _to_coat.size()
	data.guide_points = POINTS
	_longest = data.longest
	data.layer = _layer()
	data.layer_textures = _textures
	if data.layer == null:
		error = "no fur anywhere: every surface is bare or the lengths are under 3 mm."
		return null
	if recipe.long_hairs > 0 and _sow(recipe.long_from, false):
		_grow_guides(data)
		for q: Array in [[1.0, 5], [0.3, 4], [0.1, 3]]:
			data.long_hairs.append(_hairs(int(recipe.long_hairs * q[0]), q[1], true))
	if recipe.short_hairs > 0 and _sow(MIN_FUR, true):
		data.short_hairs = _hairs(recipe.short_hairs, 3, false)
	return data


static func _scale_of(b: Basis) -> float:
	return pow(absf(b.determinant()), 1.0 / 3.0)


func _read_bones(mi: MeshInstance3D, sk: Skeleton3D) -> void:
	for i in _to_coat.size():
		var bone := ""
		if sk:
			var b := bind_bone(mi.skin, sk, i)
			bone = sk.get_bone_name(b) if b >= 0 else ""
		var best := -1
		var length := -1.0
		for key: String in recipe.length_by_bone:
			if key.length() > best and bone.to_lower().begins_with(key.to_lower()):
				best = key.length()
				length = recipe.length_by_bone[key]
		_length_of.append(length)
		var low := false
		for w in recipe.limb_words:
			low = low or bone.to_lower().contains(w.to_lower())
		_limb.append(1 if low else 0)


# ---------------------------------------------------------------- the skin

func _read_skin(mi: MeshInstance3D) -> bool:
	for s in mi.mesh.get_surface_count():
		if s in recipe.bare_surfaces:
			continue
		if mi.mesh is ArrayMesh and (mi.mesh as ArrayMesh).surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
			continue
		var a := mi.mesh.surface_get_arrays(s)
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		if a[Mesh.ARRAY_NORMAL] == null or v.is_empty():
			error = "surface %d has no normals." % s
			return false
		var n: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
		var first := _pos.size()
		var group := _read_colour(mi, s, a, v.size())
		var per := 0
		if a[Mesh.ARRAY_BONES] != null and _to_coat.size() > 1:
			per = (a[Mesh.ARRAY_BONES] as PackedInt32Array).size() / v.size()
		for i in v.size():
			var w := _four(a, i, per)
			var t := _blend(w[0], w[1])
			for k in 4:
				_bone.append(w[0][k])
				_weight.append(w[1][k])
			_raw.append(v[i])
			_pos.append(t * v[i])
			_nor.append((t.basis.orthonormalized() * n[i]).normalized())
		if a[Mesh.ARRAY_TEX_UV] != null:
			_uv.append_array(a[Mesh.ARRAY_TEX_UV])
		else:
			_uv.resize(_pos.size())
		var ix := PackedInt32Array()
		if a[Mesh.ARRAY_INDEX] != null:
			ix = a[Mesh.ARRAY_INDEX]
		else:
			ix = PackedInt32Array(range(v.size()))
		for q in ix.size():
			_index.append(first + ix[q])
			if q % 3 == 0:
				_group.append(group)
	if _pos.is_empty():
		error = "every surface is bare."
		return false
	_smooth()
	return true


## Hard-edged models have several normals on one spot. Fur needs one, or the layers tear open along every edge.
func _smooth() -> void:
	var at := {}
	for i in _pos.size():
		var key := Vector3i((_pos[i] * 5000.0).round())
		at[key] = at.get(key, Vector3.ZERO) + _nor[i]
	for i in _pos.size():
		var n: Vector3 = at[Vector3i((_pos[i] * 5000.0).round())]
		if n.length() > 0.1:          # (two sides of one leaf cancel out: they keep their own)
			_nor[i] = n.normalized()


## Colour of a surface: its texture (returned as a group number), and tint x vertex colour in _col, all as sRGB.
func _read_colour(mi: MeshInstance3D, s: int, a: Array, count: int) -> int:
	var tint := Color.WHITE
	var tex := recipe.colour_map
	var m := mi.get_active_material(s)
	var use_vertex := false
	var linear := true
	if m is BaseMaterial3D and tex == null:
		tint = m.albedo_color
		tex = m.albedo_texture
		use_vertex = m.vertex_color_use_as_albedo and a[Mesh.ARRAY_COLOR] != null
		linear = not m.vertex_color_is_srgb
	for i in count:
		var c := tint
		if use_vertex:
			var vc: Color = a[Mesh.ARRAY_COLOR][i]
			c *= vc.linear_to_srgb() if linear else vc
		c.a = 1.0
		_col.append(c)
	var group := _textures.find(tex)
	if group < 0:
		group = _textures.size()
		_textures.append(tex)
		_images.append(_read_image(tex))
	return group


func _read_image(tex: Texture2D) -> Image:
	if tex == null:
		return null
	var img := tex.get_image()
	if img == null or img.is_empty():
		push_warning("Pelt: cannot read the picture %s; its fur will be white." % tex.resource_path)
		return null
	if img.is_compressed():
		img.decompress()
	return img


## The four strongest bones of a corner, their weights summing to 1.
func _four(a: Array, i: int, per: int) -> Array:
	if per == 0:
		return [[0, 0, 0, 0], [1.0, 0.0, 0.0, 0.0]]
	var pairs := []
	for k in per:
		pairs.append([a[Mesh.ARRAY_WEIGHTS][i * per + k], a[Mesh.ARRAY_BONES][i * per + k]])
	return _strongest(pairs)


static func _strongest(pairs: Array) -> Array:
	pairs.sort_custom(func(x, y): return x[0] > y[0])
	var bones := []
	var weights := []
	var total := 0.0
	for k in 4:
		var p: Array = pairs[k] if k < pairs.size() else [0.0, 0]
		bones.append(int(p[1]))
		weights.append(float(p[0]))
		total += p[0]
	if total <= 0.0:
		return [bones, [1.0, 0.0, 0.0, 0.0]]
	for k in 4:
		weights[k] /= total
	return [bones, weights]


func _blend(bones: Array, weights: Array) -> Transform3D:
	if weights[0] > 0.999:
		return _to_coat[bones[0]]
	var x := Vector3.ZERO
	var y := Vector3.ZERO
	var z := Vector3.ZERO
	var o := Vector3.ZERO
	for k in 4:
		if weights[k] > 0.0:
			var t := _to_coat[bones[k]]
			x += t.basis.x * weights[k]
			y += t.basis.y * weights[k]
			z += t.basis.z * weights[k]
			o += t.origin * weights[k]
	return Transform3D(x, y, z, o)


## Metres of fur at every corner of the skin.
func _lengths() -> void:
	var map := _read_image(recipe.length_map)
	for i in _pos.size():
		var l := 0.0
		var limb := 0.0
		for k in 4:
			var w := _weight[i * 4 + k]
			var b := _bone[i * 4 + k]
			l += (_length_of[b] if _length_of[b] >= 0.0 else recipe.length) * w
			limb += _limb[b] * w
		l *= 1.0 + recipe.longer_below * clampf(-_nor[i].y, 0.0, 1.0) * (1.0 - limb)
		if map:
			l *= _pixel(map, _uv[i]).r
		for box in recipe.bare_boxes:
			if box.abs().has_point(_pos[i]):
				l = 0.0
		_len.append(l)
		_limb_share.append(limb)
		_longest = maxf(_longest, l)


static func _pixel(img: Image, uv: Vector2) -> Color:
	var s := img.get_size()
	return img.get_pixelv(Vector2i(uv.posmod(1.0) * Vector2(s)).clamp(Vector2i.ZERO, s - Vector2i.ONE))


## The furry part of the skin, one surface per texture: PeltCoat draws it several times, one shell over the other.
func _layer() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var kept: Array[Texture2D] = []
	for g in _textures.size():
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		var new_of := {}
		var v := PackedVector3Array()
		var n := PackedVector3Array()
		var u := PackedVector2Array()
		var c := PackedColorArray()
		var rest := PackedFloat32Array()
		var b := PackedInt32Array()
		var w := PackedFloat32Array()
		var ix := PackedInt32Array()
		for t in _index.size() / 3:
			var p := [_index[t * 3], _index[t * 3 + 1], _index[t * 3 + 2]]
			if _group[t] != g or maxf(_len[p[0]], maxf(_len[p[1]], _len[p[2]])) < MIN_FUR:
				continue
			for i: int in p:
				if not new_of.has(i):
					new_of[i] = v.size()
					var back := _blend(_corner(_bone, i), _corner(_weight, i)).basis.orthonormalized().inverse()
					v.append(_raw[i])
					n.append((back * _nor[i]).normalized())
					u.append(_uv[i])
					c.append(Color(_col[i], clampf(_len[i] / _longest, 0.0, 1.0)))
					rest.append_array([_pos[i].x, _pos[i].y, _pos[i].z])
					for k in 4:
						b.append(_bone[i * 4 + k])
						w.append(_weight[i * 4 + k])
				ix.append(new_of[i])
		if ix.is_empty():
			continue
		a[Mesh.ARRAY_VERTEX] = v
		a[Mesh.ARRAY_NORMAL] = n
		a[Mesh.ARRAY_TEX_UV] = u
		a[Mesh.ARRAY_COLOR] = c
		a[Mesh.ARRAY_CUSTOM0] = rest
		if _to_coat.size() > 1:
			a[Mesh.ARRAY_BONES] = b
			a[Mesh.ARRAY_WEIGHTS] = w
		a[Mesh.ARRAY_INDEX] = ix
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
		kept.append(_textures[g])
	_textures = kept
	return mesh if mesh.get_surface_count() > 0 else null


static func _corner(from: Variant, i: int) -> Array:
	return [from[i * 4], from[i * 4 + 1], from[i * 4 + 2], from[i * 4 + 3]]


# ---------------------------------------------------------------- hairs

## Which triangles hairs may stand on, and how many go on each. False = none.
func _sow(from: float, short: bool) -> bool:
	_sum.clear()
	_tri.clear()
	var total := 0.0
	var area := 0.0
	for t in _index.size() / 3:
		var x := _index[t * 3]
		var y := _index[t * 3 + 1]
		var z := _index[t * 3 + 2]
		if minf(_len[x], minf(_len[y], _len[z])) < from:
			continue
		var l := (_len[x] + _len[y] + _len[z]) / 3.0
		var here := (_pos[y] - _pos[x]).cross(_pos[z] - _pos[x]).length() * 0.5
		area += here
		# short fur needs more hairs to cover the skin, long fur more to look full
		total += here * (clampf(0.015 / l, 0.4, 2.5) if short else clampf(l / 0.05, 0.4, 1.4))
		_sum.append(total)
		_tri.append(t)
	_spacing = sqrt(area / maxf(recipe.guides, 1.0))
	return total > 0.0


## A random spot on the furry skin.
func _spot() -> Dictionary:
	var t := _tri[mini(_sum.bsearch(_rng.randf() * _sum[-1]), _tri.size() - 1)]
	var u := _rng.randf()
	var v := _rng.randf()
	if u + v > 1.0:
		u = 1.0 - u
		v = 1.0 - v
	var share := [1.0 - u - v, u, v]
	var s := {"p": Vector3.ZERO, "n": Vector3.ZERO, "l": 0.0, "limb": 0.0, "uv": Vector2.ZERO, "c": Color(0, 0, 0, 0), "g": _group[t]}
	var by := {}
	for q in 3:
		var i := _index[t * 3 + q]
		var k: float = share[q]
		s.p += _pos[i] * k
		s.n += _nor[i] * k
		s.l += _len[i] * k
		s.limb += _limb_share[i] * k
		s.uv += _uv[i] * k
		s.c += _col[i] * k
		for e in 4:
			var b := _bone[i * 4 + e]
			by[b] = by.get(b, 0.0) + _weight[i * 4 + e] * k
	var pairs := []
	for b in by:
		pairs.append([by[b], b])
	var four := _strongest(pairs)
	s["b"] = four[0]
	s["w"] = four[1]
	s["back"] = _blend(four[0], four[1]).affine_inverse()          # coat space -> mesh space
	s.n = (s.n as Vector3).normalized()
	return s


## The line of a hair from its root, coat space: out of the skin, laid along the comb (limbs: down), long tips hanging.
func _line(s: Dictionary, count: int, wild: float) -> PackedVector3Array:
	var n: Vector3 = s.n
	var comb := _comb.lerp(Vector3.DOWN, s.limb)
	comb = comb - n * comb.dot(n) + Vector3(_rng.randf_range(-wild, wild), _rng.randf_range(-wild, wild), _rng.randf_range(-wild, wild))
	comb = (comb - n * comb.dot(n)).normalized()
	var length: float = s.l * (_rng.randf_range(0.8, 1.15) if wild > 0.0 else 1.0)
	var hang := clampf((float(s.l) - 0.05) / 0.08, 0.0, 1.0)
	var fine := PackedVector3Array([s.p])
	var p: Vector3 = s.p
	for i in 12:
		var u := (i + 0.5) / 12.0
		var d := (n * lerpf(0.75, 0.10, minf(u * 1.6, 1.0)) + comb + Vector3.DOWN * hang * u * 0.8).normalized()
		if d.dot(n) < 0.03:
			d = (d + n * (0.03 - d.dot(n))).normalized()
		p += d * length / 12.0
		fine.append(p)
	var out := PackedVector3Array()
	for i in count:
		var x := i * 12.0 / (count - 1)
		var j := mini(int(x), 11)
		out.append(fine[j].lerp(fine[j + 1], x - j))
	return out


func _cell(p: Vector3) -> Vector3i:
	return Vector3i((p / (_spacing * 3.0)).floor())


## Guide hairs, spread evenly: always the candidate farthest from those already chosen.
func _grow_guides(data: PeltData) -> void:
	var spots := []
	for i in recipe.guides * 4:
		spots.append(_spot())
	var gap := PackedFloat32Array()
	gap.resize(spots.size())
	gap.fill(1e9)
	var places := PackedVector3Array()
	for s in spots:
		places.append(s.p)
	var at := 0
	var d := PackedFloat32Array()
	for q in recipe.guides:
		var s: Dictionary = spots[at]
		var p: Vector3 = s.p
		var far := -1.0
		for i in places.size():
			var e := minf(gap[i], p.distance_squared_to(places[i]))
			gap[i] = e
			if e > far:
				far = e
				at = i
		var back: Transform3D = s.back
		for v in _line(s, POINTS, 0.0):
			var r := back * v
			d.append_array([r.x, r.y, r.z, 0.0])
		var n: Vector3 = (back.basis * s.n).normalized()
		d.append_array([n.x, n.y, n.z, 0.0])
		for e in 4:
			d.append(float(s.b[e]))
		for e in 4:
			d.append(s.w[e])
		_grid.get_or_add(_cell(p), []).append(q)
		_guides.append([p, s.n, s.l])
	data.guide_count = recipe.guides
	data.guide_data = d


## The two nearest guides on the hair's own side of the body: numbers, share of the first, length against theirs.
func _follow(s: Dictionary) -> Array:
	var c := _cell(s.p)
	var a := -1
	var b := -1
	var da := 1e9
	var db := 1e9
	for x in range(-1, 2):
		for y in range(-1, 2):
			for z in range(-1, 2):
				for q: int in _grid.get(c + Vector3i(x, y, z), []):
					var e: float = (s.p as Vector3).distance_to(_guides[q][0]) + _spacing * 2.5 * (s.n as Vector3).distance_to(_guides[q][1])
					if e < da:
						b = a
						db = da
						a = q
						da = e
					elif e < db:
						b = q
						db = e
	if a < 0:          # (a lone spot: it stays as it grew)
		return [0, 0, 1.0, 0.0]
	if b < 0:
		b = a
		db = da
	var w := db / maxf(da + db, 1e-6)
	return [a, b, w, minf(s.l / maxf(_guides[a][2] * w + _guides[b][2] * (1.0 - w), 0.005), 1.4)]


func _hairs(count: int, points: int, follow: bool) -> ArrayMesh:
	var total := count * points * 2
	var skinned := _to_coat.size() > 1
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var t := PackedFloat32Array()
	var u := PackedVector2Array()
	var u2 := PackedVector2Array()
	var c := PackedColorArray()
	var b := PackedInt32Array()
	var w := PackedFloat32Array()
	var custom := PackedByteArray()
	var ix := PackedInt32Array()
	v.resize(total)
	n.resize(total)
	t.resize(total * 4)
	u.resize(total)
	u2.resize(total)
	c.resize(total)
	custom.resize(total * 8)
	b.resize(total * 4)
	w.resize(total * 4)
	ix.resize(count * (points - 1) * 6)
	var j := 0
	var q := 0
	for h in count:
		var s := _spot()
		if not follow:
			s.l = minf(s.l, NEAR_SHORT)
		var p := _line(s, points, recipe.wildness)
		var col: Color = s.c
		if _images[s.g]:
			col *= _pixel(_images[s.g], s.uv)
		col.a = clampf(s.l / _longest, 0.0, 1.0)
		var rnd := _rng.randf()
		var guide := _follow(s) if follow else []
		var back: Transform3D = s.back
		for r in points:
			var d := (p[mini(r + 1, points - 1)] - p[maxi(r - 1, 0)]).normalized()
			var o: Vector3 = (s.n - d * (s.n as Vector3).dot(d)).normalized()
			var raw := back * p[r]
			var along := (back.basis * d).normalized()
			var out := (back.basis * o).normalized()
			for e in 2:
				v[j] = raw
				n[j] = along
				t[j * 4] = out.x
				t[j * 4 + 1] = out.y
				t[j * 4 + 2] = out.z
				t[j * 4 + 3] = 1.0
				u[j] = Vector2(e, float(r) / (points - 1))
				u2[j] = Vector2(rnd, 0.0)
				c[j] = col
				for k in 4:
					b[j * 4 + k] = s.b[k]
					w[j * 4 + k] = s.w[k]
					if follow:
						custom.encode_half(j * 8 + k * 2, guide[k])
				j += 1
			if r > 0:
				for k: int in [4, 3, 2, 3, 1, 2]:
					ix[q] = j - k
					q += 1
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = v
	a[Mesh.ARRAY_NORMAL] = n
	a[Mesh.ARRAY_TANGENT] = t
	a[Mesh.ARRAY_TEX_UV] = u
	a[Mesh.ARRAY_TEX_UV2] = u2
	a[Mesh.ARRAY_COLOR] = c
	if skinned:
		a[Mesh.ARRAY_BONES] = b
		a[Mesh.ARRAY_WEIGHTS] = w
	a[Mesh.ARRAY_INDEX] = ix
	var flags := 0
	if follow:
		a[Mesh.ARRAY_CUSTOM0] = custom
		flags = Mesh.ARRAY_CUSTOM_RGBA_HALF << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, flags)
	return mesh
