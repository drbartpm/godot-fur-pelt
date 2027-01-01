@tool
extends EditorPlugin
## Adds Project > Tools > "Pelt: put a coat on the selected mesh". Everything else is in the PeltCoat node.

const MENU := "Pelt: put a coat on the selected mesh"


func _enter_tree() -> void:
	add_tool_menu_item(MENU, _add_coat)


func _exit_tree() -> void:
	remove_tool_menu_item(MENU)


func _add_coat() -> void:
	var picked := get_editor_interface().get_selection().get_selected_nodes()
	if picked.size() != 1 or not picked[0] is MeshInstance3D:
		push_warning("Pelt: select one MeshInstance3D first. For an imported model, right-click it and tick Editable Children.")
		return
	var root := get_editor_interface().get_edited_scene_root()
	var coat := PeltCoat.new()
	coat.name = "PeltCoat"
	coat.recipe = PeltRecipe.new()
	var undo := get_undo_redo()
	undo.create_action("Put a coat on")
	undo.add_do_method(picked[0], "add_child", coat, true)
	undo.add_do_property(coat, "owner", root)
	undo.add_do_reference(coat)
	undo.add_undo_method(picked[0], "remove_child", coat)
	undo.commit_action()
