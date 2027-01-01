# Godot Fur Pelt

Fur for Godot 4 (the addon is called **Pelt** in the editor): short fur in layers, and tens of thousands of single hairs that hang on guide hairs simulated on the graphics card. GDScript and shaders only, nothing to compile.

![Wind, raised hackles and a run](docs/moving.webp)

- **Works on the model you have.** Skinned or not, any scale, several materials, hard edges. Your mesh and materials are not changed.
- **Grows the fur for you.** Say how long it is on each bone (or paint a length map), press one button.
- **Moves.** Wind, inertia, raised hackles. Hairs keep their length and stay out of the body. Motion vectors are right, so TAA and FSR2 do not smear them.
- **Gets cheaper with distance.** Fewer, wider hairs further off. Short single hairs only within 5 m.

| The model | The same model with a coat |
|---|---|
| ![Without](docs/bare.jpg) | ![With](docs/coat.jpg) |

![Close up](docs/near.jpg)

[Install](#install) | [Put a coat on](#put-a-coat-on) | [If something goes wrong](#if-something-goes-wrong) | [Code](#from-code) | [Renderers](#renderers) | [Cost](#cost) | [Limits](#limits) | [Demo](#demo-and-tests)

## Install

You need Godot 4.8. Pelt was tested there, on Windows; older versions were not tried.

1. On this page press **Code > Download ZIP** and unpack it. The ZIP holds the addon only, without the demo.
2. Copy its `addons` folder into your project, next to `project.godot`. If you already have an `addons` folder, copy `pelt` into it. You should now have:
   ```
   your_project/
     project.godot
     addons/
       pelt/
         plugin.cfg
         pelt_coat.gd
         ...
   ```
3. Go back to Godot and let it import the files.
4. Open **Project > Project Settings > Addons** and tick **On** beside Pelt.

![Pelt in the project settings](docs/install_1_enable.jpg)

To update, close Godot, delete `addons/pelt` and copy the new one in. Your coats are in `pelt_coats` and stay.

To remove it, delete the `PeltCoat` nodes, switch the addon off, then delete `addons/pelt` and `pelt_coats`.

## Put a coat on

**1. Put your model in a scene, at the size it has in the game.** Lengths are in metres, so a model that is ten times too big gets fur that looks ten times too short. For an imported model, right-click it in the scene tree and tick **Editable Children**.

**2. Select its `MeshInstance3D`, then Project > Tools > Pelt: put a coat on the selected mesh.**

![The menu](docs/install_2_menu.jpg)

**3. Click the new `PeltCoat` node, then its Recipe.** Set at least `Length`, and `Bare Surfaces` for the parts without fur (eyes, hooves, claws): the numbers are those of the mesh's surfaces, counted from 0.

![The recipe](docs/install_3_recipe.jpg)

**4. Go back to the node and press Grow the coat.** The editor stands still for 5 to 30 seconds. The coat is saved in `res://pelt_coats/` and shown at once. Save the scene.

![The coat in the editor](docs/install_4_grown.jpg)

Press the button again after every change of the recipe. Everything on the `PeltCoat` node itself (colour, wind, stiffness, number of layers) works at once, also while the game runs.

### The recipe

| Setting | What it does |
|---|---|
| `length` | metres of fur where nothing else is said |
| `length_by_bone` | `"Neck": 0.15` sets all bones whose names begin with "Neck". The longest matching name wins |
| `length_map` | picture in the model's UVs, its red channel multiplies the length: black = bare |
| `bare_surfaces`, `bare_boxes` | parts without fur |
| `front`, `lie_back`, `limb_words` | which way the fur lies. `front` is where the model looks, +Z for most glTF files |
| `long_hairs`, `short_hairs`, `guides` | how many. File size and cost follow these |

### If something goes wrong

| What you see | What to do |
|---|---|
| The menu item is missing | Pelt is not enabled: step 4 of Install |
| "Select one MeshInstance3D first" | You picked the model's top node. Tick Editable Children and pick the mesh inside it |
| The fur is far too short or too long | The model's size changed after growing, or its size is not in metres. Fix the size, grow again |
| The fur lies the wrong way | Set `front` in the recipe to where the model looks |
| The fur has the wrong colour | The material uses its own shader. Give the recipe a `colour_map` |
| "This coat was grown for a skin with ... binds" | The model was exported again with other bones. Grow again |

### From code

```gdscript
var coat := PeltCoat.new()
coat.recipe = preload("res://bull_recipe.tres")
coat.data = preload("res://pelt_coats/bull.res")
mesh_instance.add_child(coat)

coat.wind = Vector3(6, 0, 2)   # metres a second
coat.raise = 1.0               # hackles up
coat.reset()                   # after a short teleport
```

`coat.grow()` grows a coat in a running game too, but it blocks: do it behind a loading screen.

## Renderers

| | Layers, single hairs | Simulated guides | Motion vectors |
|---|---|---|---|
| Forward+ | yes | yes | yes |
| Mobile | yes | yes | not needed (no TAA) |
| Compatibility | yes | no, simple springs instead | not needed |

In Compatibility, hairs on skinned meshes are lit from the camera's side, because that renderer loses the tangents of skinned meshes (seen in 4.8).

## Cost

A coat of 60,000 long and 120,000 short hairs over 12 layers, on an animal the size of a horse, took 1.65 ms of the graphics card from 2 m and 1.3 ms from 5 m (RTX 5070 laptop, 1920x1080, Forward+). That was measured in the game this fur comes from, with the same shaders. Other cards have not been measured.

Measure your own: `godot --path . --script res://tests/measure.gd`.

If it is too much: lower `detail` (hairs thin out earlier), `layers`, `short_hairs_within`, or grow the coat with fewer hairs.

## Limits

- The fur does not cast shadows of its own; the model below it does.
- Hairs do not collide with each other or with other objects.
- Blend shapes do not move the fur.
- If a material has its own shader, Pelt cannot read its colours: give the recipe a `colour_map`.

## Demo and tests

The demo is not in the ZIP. Get it with `git clone`, open the folder as a project in Godot and press play: a bull, a horse, a sheep and a ball without a skeleton, with controls for everything. Drag to look around, wheel to go nearer.

![The demo](docs/demo.jpg)

| Winter horse | Sheep | Raised hackles |
|---|---|---|
| ![Horse](docs/horse.jpg) | ![Sheep](docs/sheep.jpg) | ![Raised](docs/raised.jpg) |

```
godot --headless --path . --script res://tests/test_pelt.gd                 # growing
godot --path . --rendering-method forward_plus --script res://tests/test_pelt.gd   # and drawing: also mobile, gl_compatibility
godot --path . --script res://demo/make_coats.gd                            # grow the demo's coats again
```

## Licence

MIT. The demo's animals are by [Quaternius](https://quaternius.com), CC0.
