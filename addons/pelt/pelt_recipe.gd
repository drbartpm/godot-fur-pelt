@tool
class_name PeltRecipe
extends Resource
## What a coat should be like: how long, where, how dense. PeltGrower reads it; press "Grow the coat" on the PeltCoat again after a change.
## All lengths are metres at the size the model has in the scene.

@export_group("Length")
## Length of the fur where nothing below says otherwise.
@export_range(0.0, 0.5, 0.001, "suffix:m") var length := 0.03
## Bone name (or its beginning) -> length in metres, for example "Neck": 0.12. The longest matching name wins. Lengths blend where bones blend.
@export var length_by_bone: Dictionary[String, float] = {}
## Optional picture in the model's own UV layout. Its red channel multiplies the length: white = full, black = bare skin.
@export var length_map: Texture2D
## Fur that points at the ground grows this much longer (belly, throat). 0.5 = half as long again.
@export_range(0.0, 2.0, 0.05) var longer_below := 0.3

@export_group("Bare parts")
## Surfaces of the mesh that stay without fur: eyes, hooves, horns, claws.
@export var bare_surfaces: Array[int] = []
## Boxes without fur, in metres, in the space of the model's top node.
@export var bare_boxes: Array[AABB] = []

@export_group("Direction")
## Where the model looks, in the space of its top node. glTF animals usually look along +Z.
@export var front := Vector3(0, 0, 1)
## How far the fur lies back (towards the tail) against down.
@export_range(0.0, 1.0, 0.05) var lie_back := 0.45
## Bones whose name contains one of these words are limbs: the fur on them points straight down.
@export var limb_words: PackedStringArray = ["leg", "arm", "thigh", "shin", "calf", "foot", "hand", "hoof", "paw"]
## How much single hairs stray from the common direction.
@export_range(0.0, 1.0, 0.01) var wildness := 0.22

@export_group("Hairs")
## Fur longer than this gets simulated hairs. Shorter fur is drawn in layers, and in short single hairs from close by.
@export_range(0.002, 0.2, 0.001, "suffix:m") var long_from := 0.013
## Simulated long hairs from close by. Further off, about a third and a tenth of them are drawn, each wider.
@export_range(0, 200000, 1000) var long_hairs := 60000
## Short single hairs that are drawn only from close by.
@export_range(0, 300000, 1000) var short_hairs := 100000
## Guide hairs that the graphics card simulates. The long hairs hang on them.
@export_range(16, 8192, 16) var guides := 2048
@export var random_seed := 7

@export_group("Colour")
## Colour of the fur, if the mesh's own material has no texture that Pelt can read (own shaders). Same UV layout as the mesh.
@export var colour_map: Texture2D
