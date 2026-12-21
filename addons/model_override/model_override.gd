@tool
class_name ModelOverride
extends RefCounted
## Swaps placeholder models for your own. Game code asks for a model by a stable id (like
## "train/engine") and never loads a placeholder path itself. If your models folder has a
## model for that id, you get yours; if not (or it fails to load), you get the placeholder,
## with a warning in the output when a model you mapped is missing.
##
## Three files, three owners:
## - res://model_placeholders.cfg (in the game repo, committed): the ids the game uses and the
##   placeholder scene for each. Only needed for ids made from code with instantiate();
##   ModelSlot nodes in scenes are their own placeholders.
## - <models folder>/model_map.cfg (yours, never committed): which of your files goes with
##   which id, plus extras (particles, animation, material, scale, offset, rotation). Paths
##   in it are relative to the models folder, so the folder can move.
## - user://model_override.cfg (this machine only): "use my models" on or off, and whether to
##   look in another folder instead of res://user_models.
##
## With no map entry, a model is still found by name: scenes/<id>.tscn (.scn, .glb, .gltf)
## or meshes/<id>.res (.tres, .obj, a Mesh) in the models folder. So dropping
## user_models/scenes/train/engine.glb in is enough to replace "train/engine".
##
## Drop it in: copy addons/model_override into the project. Nothing else is needed at run
## time (static class, no autoload). Enable the plugin (Project Settings > Plugins) for the
## Models dock, which also makes user_models/ and adds it to .gitignore.
##
## Use it: put a ModelSlot node over the placeholder meshes in a scene, or from code:
## `var nodEngine: Node3D = ModelOverride.instantiate("train/engine")`.

## This machine's settings (not in the repo).
const STR_SETTINGS_PATH := "user://model_override.cfg"
const STR_DEFAULT_FOLDER := "res://user_models"
const STR_MAP_FILE := "model_map.cfg"
const STR_PLACEHOLDERS_PATH := "res://model_placeholders.cfg"
const STR_PLACEHOLDER_SECTION := "placeholders"
const ARR_SUBFOLDERS: Array[String] = ["meshes", "scenes", "materials"]
const ARR_SCENE_EXTENSIONS: Array[String] = ["tscn", "scn", "glb", "gltf"]
const ARR_MESH_EXTENSIONS: Array[String] = ["res", "tres", "obj", "mesh"]
## Keys a map entry can hold, with their defaults.
const DIC_ENTRY_DEFAULTS: Dictionary = {
	"enabled": true,
	"scene": "",
	"particles": "",
	"particles_marker": "",
	"animation": "",
	"material": "",
	"scale": Vector3.ONE,
	"offset": Vector3.ZERO,
	"rotation": Vector3.ZERO, # degrees
	"notes": "",
}

static var _bolLoaded: bool = false
static var _bolEnabled: bool = true
static var _bolUseOtherFolder: bool = false
static var _strOtherFolder: String = ""
static var _cfgMap: ConfigFile = null
## id -> PackedScene or Mesh, loaded once.
static var _dicCache: Dictionary = {}
## Warnings already printed, so a missing model warns once, not once per instance.
static var _dicWarned: Dictionary = {}
static var _objNotifier: ModelOverrideNotifier = null


# ------------------------------------------------------------------ settings (this machine)

## Is "use my models" on?
static func is_enabled() -> bool:
	_ensure_loaded()
	return _bolEnabled


static func set_enabled(bolEnabled: bool) -> void:
	_ensure_loaded()
	_bolEnabled = bolEnabled
	_save_settings()


## Looking in another folder instead of res://user_models?
static func is_using_other_folder() -> bool:
	_ensure_loaded()
	return _bolUseOtherFolder


static func get_other_folder() -> String:
	_ensure_loaded()
	return _strOtherFolder


static func set_other_folder(bolUse: bool, strFolder: String) -> void:
	_ensure_loaded()
	_bolUseOtherFolder = bolUse
	_strOtherFolder = strFolder.strip_edges().trim_suffix("/").trim_suffix("\\")
	_save_settings()


## The models folder in use (res://user_models unless another folder is ticked and set).
static func get_folder() -> String:
	_ensure_loaded()
	if _bolUseOtherFolder and _strOtherFolder != "":
		return _strOtherFolder
	return STR_DEFAULT_FOLDER


## Is the models folder inside the project? (Outside, .glb / .gltf are loaded at run time
## rather than imported, and .obj can't be used.)
static func is_folder_in_project() -> bool:
	return get_folder().begins_with("res://")


## Makes the models folder and its meshes, scenes and materials subfolders.
static func make_folders() -> Error:
	var strFolder := get_folder()
	for strSub: String in ARR_SUBFOLDERS:
		var intErr := DirAccess.make_dir_recursive_absolute(strFolder.path_join(strSub))
		if intErr != OK:
			return intErr
	return OK


## Re-reads the settings and the map and forgets loaded models (after editing files by hand).
static func reload() -> void:
	_bolLoaded = false
	_cfgMap = null
	_dicCache.clear()
	_dicWarned.clear()
	_ensure_loaded()
	notifier().changed.emit()


## Something to connect to for "settings or map changed".
static func notifier() -> ModelOverrideNotifier:
	if _objNotifier == null:
		_objNotifier = ModelOverrideNotifier.new()
	return _objNotifier


# ------------------------------------------------------------------ placeholders (game repo)

## Ids registered in res://model_placeholders.cfg, with their placeholder scene paths.
static func get_registered_placeholders() -> Dictionary:
	var dicOut: Dictionary = {}
	var cfgFile := ConfigFile.new()
	if cfgFile.load(STR_PLACEHOLDERS_PATH) != OK:
		return dicOut
	if not cfgFile.has_section(STR_PLACEHOLDER_SECTION):
		return dicOut
	for strId: String in cfgFile.get_section_keys(STR_PLACEHOLDER_SECTION):
		dicOut[strId] = str(cfgFile.get_value(STR_PLACEHOLDER_SECTION, strId, ""))
	return dicOut


## Adds (or changes) an id in res://model_placeholders.cfg. Editor use: the game itself
## should only read that file.
static func register_placeholder(strId: String, strScenePath: String) -> Error:
	var cfgFile := ConfigFile.new()
	cfgFile.load(STR_PLACEHOLDERS_PATH) # Missing is fine: it is made.
	cfgFile.set_value(STR_PLACEHOLDER_SECTION, strId, strScenePath)
	return cfgFile.save(STR_PLACEHOLDERS_PATH)


static func unregister_placeholder(strId: String) -> Error:
	var cfgFile := ConfigFile.new()
	if cfgFile.load(STR_PLACEHOLDERS_PATH) != OK:
		return OK
	if cfgFile.has_section_key(STR_PLACEHOLDER_SECTION, strId):
		cfgFile.erase_section_key(STR_PLACEHOLDER_SECTION, strId)
	return cfgFile.save(STR_PLACEHOLDERS_PATH)


# ------------------------------------------------------------------ the map (your folder)

## The map entry for an id, with every key filled in (defaults for anything not set).
static func get_entry(strId: String) -> Dictionary:
	_ensure_loaded()
	var dicEntry: Dictionary = DIC_ENTRY_DEFAULTS.duplicate()
	if _cfgMap.has_section(strId):
		for strKey: String in _cfgMap.get_section_keys(strId):
			dicEntry[strKey] = _cfgMap.get_value(strId, strKey)
	return dicEntry


## Is there an entry for this id in the map?
static func has_entry(strId: String) -> bool:
	_ensure_loaded()
	return _cfgMap.has_section(strId)


## Every id in the map (some may no longer be used by the game).
static func get_mapped_ids() -> Array[String]:
	_ensure_loaded()
	var arrOut: Array[String] = []
	for strId: String in _cfgMap.get_sections():
		arrOut.append(strId)
	return arrOut


## Stores an entry and saves the map. Keys left at their default are not written, so the
## file stays short and readable.
static func set_entry(strId: String, dicEntry: Dictionary) -> Error:
	_ensure_loaded()
	if _cfgMap.has_section(strId):
		_cfgMap.erase_section(strId)
	for strKey: String in DIC_ENTRY_DEFAULTS:
		var varValue: Variant = dicEntry.get(strKey, DIC_ENTRY_DEFAULTS[strKey])
		if varValue != DIC_ENTRY_DEFAULTS[strKey]:
			_cfgMap.set_value(strId, strKey, varValue)
	if not _cfgMap.has_section(strId):
		# Keep an empty entry so the id is still listed as "known" in the file.
		_cfgMap.set_value(strId, "scene", "")
	return _save_map_and_refresh(strId)


static func remove_entry(strId: String) -> Error:
	_ensure_loaded()
	if _cfgMap.has_section(strId):
		_cfgMap.erase_section(strId)
	return _save_map_and_refresh(strId)


## Full path of the map file in the models folder.
static func get_map_path() -> String:
	return get_folder().path_join(STR_MAP_FILE)


## Turns a path in the map (relative to the models folder) into a full one.
static func resolve_path(strPath: String) -> String:
	if strPath == "" or strPath.begins_with("res://") or strPath.begins_with("user://") \
			or strPath.is_absolute_path():
		return strPath
	return get_folder().path_join(strPath)


## Turns a full path into one relative to the models folder when it is inside it.
static func relative_path(strPath: String) -> String:
	var strFolder := get_folder().trim_suffix("/") + "/"
	var strFull := strPath
	if not strFolder.begins_with("res://") and strPath.begins_with("res://"):
		strFull = ProjectSettings.globalize_path(strPath)
	elif strFolder.begins_with("res://") and not strPath.begins_with("res://"):
		strFull = ProjectSettings.localize_path(strPath)
	if strFull.begins_with(strFolder):
		return strFull.substr(strFolder.length())
	return strPath


# ------------------------------------------------------------------ finding models

## The file of yours that would be used for an id ("" if none): the map's scene if set and
## the file exists, else a file named after the id. Doesn't load it.
static func find_override_path(strId: String) -> String:
	_ensure_loaded()
	var dicEntry := get_entry(strId)
	var strMapped := str(dicEntry["scene"])
	if strMapped != "":
		var strFull := resolve_path(strMapped)
		return strFull if _file_exists(strFull) else ""
	return _find_by_name(strId)


## Describes what an id will use, for the dock: "off", "placeholder", "missing: <path>",
## "mapped: <path>" or "by name: <path>".
static func describe(strId: String) -> String:
	_ensure_loaded()
	var dicEntry := get_entry(strId)
	var strMapped := str(dicEntry["scene"])
	if not bool(dicEntry["enabled"]):
		return "off"
	if strMapped != "":
		if _file_exists(resolve_path(strMapped)):
			return "mapped: " + strMapped
		return "missing: " + strMapped
	var strFound := _find_by_name(strId)
	if strFound != "":
		return "by name: " + relative_path(strFound)
	return "placeholder"


## Will instantiate() / ModelSlot use one of your models for this id?
static func has_override(strId: String) -> bool:
	_ensure_loaded()
	if not _bolEnabled or not bool(get_entry(strId)["enabled"]):
		return false
	return find_override_path(strId) != ""


## Your model for an id, set up with the map's extras, or null when there is none (or "use
## my models" is off, or it failed to load: that warns and gives null).
static func instantiate_override(strId: String) -> Node3D:
	_ensure_loaded()
	if not _bolEnabled:
		return null
	var dicEntry := get_entry(strId)
	if not bool(dicEntry["enabled"]):
		return null
	var varTemplate: Variant = _get_template(strId, dicEntry)
	if varTemplate == null:
		return null
	var nodModel: Node3D = null
	if varTemplate is PackedScene:
		var nodNew: Node = (varTemplate as PackedScene).instantiate()
		nodModel = nodNew as Node3D
		if nodModel == null:
			_warn_once(strId + ":type", "ModelOverride: %s is not a 3D scene (root is %s), using the placeholder." % [strId, nodNew.get_class()])
			nodNew.free()
			return null
	else:
		var nodMesh := MeshInstance3D.new()
		nodMesh.name = strId.get_file().to_pascal_case()
		nodMesh.mesh = varTemplate as Mesh
		nodModel = nodMesh
	nodModel.set_meta("model_override_id", strId)
	apply_extras(nodModel, dicEntry)
	return nodModel


## The model for an id: yours if there is one, else the placeholder registered in
## res://model_placeholders.cfg. Null (with an error) if neither exists.
static func instantiate(strId: String) -> Node3D:
	var nodModel := instantiate_override(strId)
	if nodModel != null:
		return nodModel
	var strPlaceholder := str(get_registered_placeholders().get(strId, ""))
	if strPlaceholder == "":
		push_error("ModelOverride: no placeholder registered for \"%s\" in %s, and none of your models matches." % [strId, STR_PLACEHOLDERS_PATH])
		return null
	var scnPlaceholder := load(strPlaceholder) as PackedScene
	if scnPlaceholder == null:
		push_error("ModelOverride: placeholder for \"%s\" (%s) didn't load." % [strId, strPlaceholder])
		return null
	return scnPlaceholder.instantiate() as Node3D


## Applies a map entry's extras to a model: scale, offset and rotation, a material on every
## mesh, an animation to play, and a particle scene placed at a marker (or the root).
static func apply_extras(nodModel: Node3D, dicEntry: Dictionary) -> void:
	var vc3Scale: Vector3 = dicEntry.get("scale", Vector3.ONE)
	var vc3Offset: Vector3 = dicEntry.get("offset", Vector3.ZERO)
	var vc3Rotation: Vector3 = dicEntry.get("rotation", Vector3.ZERO)
	nodModel.scale *= vc3Scale
	nodModel.position += vc3Offset
	nodModel.rotation_degrees += vc3Rotation

	var strMaterial := str(dicEntry.get("material", ""))
	if strMaterial != "":
		var matOverride := _load_resource(resolve_path(strMaterial)) as Material
		if matOverride == null:
			_warn_once("mat:" + strMaterial, "ModelOverride: material %s didn't load, keeping the model's own." % strMaterial)
		else:
			for nodMesh: Node in nodModel.find_children("*", "GeometryInstance3D", true, false):
				(nodMesh as GeometryInstance3D).material_override = matOverride
			if nodModel is GeometryInstance3D:
				(nodModel as GeometryInstance3D).material_override = matOverride

	var strAnimation := str(dicEntry.get("animation", ""))
	if strAnimation != "":
		var arrPlayers: Array[Node] = nodModel.find_children("*", "AnimationPlayer", true, false)
		var bolPlayed := false
		for nodPlayer: Node in arrPlayers:
			var aplPlayer := nodPlayer as AnimationPlayer
			if aplPlayer.has_animation(strAnimation):
				aplPlayer.autoplay = strAnimation
				if aplPlayer.is_inside_tree():
					aplPlayer.play(strAnimation)
				else:
					aplPlayer.ready.connect(aplPlayer.play.bind(strAnimation), CONNECT_ONE_SHOT)
				bolPlayed = true
				break
		if not bolPlayed:
			_warn_once("anim:" + strAnimation, "ModelOverride: no AnimationPlayer with \"%s\" in %s." % [strAnimation, nodModel.name])

	var strParticles := str(dicEntry.get("particles", ""))
	if strParticles != "":
		var scnParticles := _load_resource(resolve_path(strParticles)) as PackedScene
		if scnParticles == null:
			_warn_once("fx:" + strParticles, "ModelOverride: particle scene %s didn't load." % strParticles)
		else:
			var nodParent: Node = nodModel
			var strMarker := str(dicEntry.get("particles_marker", ""))
			if strMarker != "":
				var nodMarker := nodModel.find_child(strMarker, true, false)
				if nodMarker != null:
					nodParent = nodMarker
				else:
					_warn_once("marker:" + strMarker, "ModelOverride: marker \"%s\" not found in %s, particles at its origin." % [strMarker, nodModel.name])
			var nodFx := scnParticles.instantiate()
			nodFx.name = "ModelOverrideParticles"
			nodParent.add_child(nodFx)


# ------------------------------------------------------------------ inside

static func _ensure_loaded() -> void:
	if _bolLoaded:
		return
	_bolLoaded = true
	var cfgSettings := ConfigFile.new()
	if cfgSettings.load(STR_SETTINGS_PATH) == OK:
		_bolEnabled = bool(cfgSettings.get_value("models", "enabled", true))
		_bolUseOtherFolder = bool(cfgSettings.get_value("models", "use_other_folder", false))
		_strOtherFolder = str(cfgSettings.get_value("models", "other_folder", ""))
	_cfgMap = ConfigFile.new()
	var strMap := get_map_path()
	if _file_exists(strMap):
		var intErr := _cfgMap.load(strMap)
		if intErr != OK:
			push_warning("ModelOverride: couldn't read %s (error %d), using placeholders." % [strMap, intErr])
			_cfgMap = ConfigFile.new()


static func _save_settings() -> void:
	var cfgSettings := ConfigFile.new()
	cfgSettings.set_value("models", "enabled", _bolEnabled)
	cfgSettings.set_value("models", "use_other_folder", _bolUseOtherFolder)
	cfgSettings.set_value("models", "other_folder", _strOtherFolder)
	cfgSettings.save(STR_SETTINGS_PATH)
	# The folder may have changed: read its map, forget models from the old one.
	_cfgMap = null
	_bolLoaded = false
	_dicCache.clear()
	_dicWarned.clear()
	_ensure_loaded()
	notifier().changed.emit()


static func _save_map_and_refresh(strId: String) -> Error:
	DirAccess.make_dir_recursive_absolute(get_folder())
	var intErr := _cfgMap.save(get_map_path())
	_dicCache.erase(strId)
	_dicWarned.clear()
	notifier().changed.emit()
	return intErr


static func _find_by_name(strId: String) -> String:
	var strFolder := get_folder()
	for strExt: String in ARR_SCENE_EXTENSIONS:
		var strPath := strFolder.path_join("scenes").path_join(strId + "." + strExt)
		if _file_exists(strPath):
			return strPath
	for strExt: String in ARR_MESH_EXTENSIONS:
		var strPath := strFolder.path_join("meshes").path_join(strId + "." + strExt)
		if _file_exists(strPath):
			return strPath
	return ""


static func _file_exists(strPath: String) -> bool:
	if strPath == "":
		return false
	if strPath.begins_with("res://"):
		# Imported files (.glb, .obj) are found by their original path in exported games too.
		return ResourceLoader.exists(strPath) or FileAccess.file_exists(strPath)
	return FileAccess.file_exists(strPath)


## PackedScene or Mesh for an id, or null.
static func _get_template(strId: String, dicEntry: Dictionary) -> Variant:
	if _dicCache.has(strId):
		return _dicCache[strId]
	var strPath := find_override_path(strId)
	if strPath == "":
		var strMapped := str(dicEntry["scene"])
		if strMapped != "":
			_warn_once(strId, "ModelOverride: %s is mapped to %s, which isn't there. Using the placeholder." % [strId, resolve_path(strMapped)])
		return null
	var varTemplate: Variant = null
	var strExt := strPath.get_extension().to_lower()
	if not strPath.begins_with("res://") and strExt in ["glb", "gltf"]:
		varTemplate = _load_gltf(strPath)
	else:
		var resLoaded := _load_resource(strPath)
		if resLoaded is PackedScene:
			varTemplate = resLoaded
		elif resLoaded is Mesh:
			varTemplate = resLoaded
		elif resLoaded != null:
			_warn_once(strId, "ModelOverride: %s is a %s, not a scene or mesh. Using the placeholder." % [strPath, resLoaded.get_class()])
	if varTemplate == null:
		_warn_once(strId, "ModelOverride: %s didn't load for %s. Using the placeholder." % [strPath, strId])
		return null
	_dicCache[strId] = varTemplate
	return varTemplate


static func _load_resource(strPath: String) -> Resource:
	if strPath == "" or not _file_exists(strPath):
		return null
	return ResourceLoader.load(strPath)


## Loads a .glb / .gltf that isn't imported (outside the project) into a PackedScene.
static func _load_gltf(strPath: String) -> PackedScene:
	var gltfDoc := GLTFDocument.new()
	var gltfState := GLTFState.new()
	if gltfDoc.append_from_file(strPath, gltfState) != OK:
		return null
	var nodScene := gltfDoc.generate_scene(gltfState)
	if nodScene == null:
		return null
	for nodChild: Node in nodScene.find_children("*", "", true, false):
		if nodChild.owner == null:
			nodChild.owner = nodScene
	var scnPacked := PackedScene.new()
	var intErr := scnPacked.pack(nodScene)
	nodScene.free()
	return scnPacked if intErr == OK else null


static func _warn_once(strKey: String, strMessage: String) -> void:
	if _dicWarned.has(strKey):
		return
	_dicWarned[strKey] = true
	push_warning(strMessage)
