@tool
class_name PeltData
extends Resource
## A grown coat: the meshes and guide hairs that PeltGrower makes and PeltCoat wears. Save it as .res, never inside a .tscn (it is several MB).

## Short fur: the furry part of the skin. One surface per colour texture. COLOR = tint (rgb) and length / longest (a), CUSTOM0 = place at rest, metres.
@export var layer: ArrayMesh
@export var layer_textures: Array[Texture2D] = []
## Long hairs for near, middle and far. NORMAL = along the hair, TANGENT = out of the skin, UV = (edge, root..tip), UV2 = (random, 0), CUSTOM0 = two guides, share of the first, length against theirs.
@export var long_hairs: Array[ArrayMesh] = []
## Short single hairs for close by.
@export var short_hairs: ArrayMesh
## Length that the alpha channel's 1.0 stands for, metres.
@export var longest := 0.1
## Global scale of the mesh when the coat was grown. The fur grows and shrinks with the animal.
@export var grown_scale := 1.0
## Way the fur lies, in the posed mesh's space.
@export var comb := Vector3(0, -0.75, -0.6)

@export_group("Guides")
@export var guide_count := 0
@export var guide_points := 5
@export var bind_count := 1
## Per guide: `guide_points` x (x, y, z, 0), normal, 4 bind numbers, 4 weights. In the mesh's own space.
@export var guide_data := PackedFloat32Array()


func triangles() -> Dictionary:
	var out := {"layer": _count(layer), "short": _count(short_hairs), "long": []}
	for m in long_hairs:
		out.long.append(_count(m))
	return out


func _count(m: ArrayMesh) -> int:
	var n := 0
	if m:
		for s in m.get_surface_count():
			n += m.surface_get_array_index_len(s) / 3
	return n
