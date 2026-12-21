@tool
extends EditorPlugin
## Adds the Models dock. Whenever the editor opens with the plugin on, it also makes
## res://user_models (meshes, scenes, materials) if it's missing and makes sure it is in the
## project's .gitignore, so your own models never go to GitHub.

const SCR_DOCK := preload("res://addons/model_override/dock/model_override_dock.gd")

var _dckModels: EditorDock = null


func _enter_tree() -> void:
	_set_up_folder()
	_dckModels = SCR_DOCK.new()
	add_dock(_dckModels)


func _exit_tree() -> void:
	if _dckModels != null:
		remove_dock(_dckModels)
		_dckModels.queue_free()
		_dckModels = null


func _set_up_folder() -> void:
	if not SCR_DOCK.is_gitignored():
		SCR_DOCK.add_to_gitignore()
		print("ModelOverride: added /user_models/ to .gitignore.")
	if ModelOverride.is_using_other_folder():
		return
	var strFolder := ModelOverride.STR_DEFAULT_FOLDER
	if DirAccess.dir_exists_absolute(strFolder):
		return
	for strSub: String in ModelOverride.ARR_SUBFOLDERS:
		DirAccess.make_dir_recursive_absolute(strFolder.path_join(strSub))
	print("ModelOverride: made %s (meshes, scenes, materials) for your own models." % strFolder)
	EditorInterface.get_resource_filesystem().scan.call_deferred()
