@tool
class_name ModelSlotScanner
extends RefCounted
## Editor helper: finds every ModelSlot in the project's scenes by reading the .tscn files
## as text (fast, nothing is loaded or run). Skips .godot/ and the models folder.

const STR_SLOT_SCRIPT := "model_slot.gd"


## id -> Array[String] of "res://scene.tscn: NodeName" where a slot with that id sits.
static func scan(strRoot: String = "res://") -> Dictionary:
	var dicOut: Dictionary = {}
	var arrScenes: Array[String] = []
	_collect(strRoot, arrScenes)
	for strScene: String in arrScenes:
		_scan_scene(strScene, dicOut)
	return dicOut


static func _collect(strDir: String, arrScenes: Array[String]) -> void:
	for strName: String in DirAccess.get_directories_at(strDir):
		if strName.begins_with("."):
			continue
		var strSub := strDir.path_join(strName)
		if strSub == ModelOverride.STR_DEFAULT_FOLDER or strSub == ModelOverride.get_folder():
			continue
		if FileAccess.file_exists(strSub.path_join(".gdignore")):
			continue
		_collect(strSub, arrScenes)
	for strName: String in DirAccess.get_files_at(strDir):
		if strName.get_extension() == "tscn":
			arrScenes.append(strDir.path_join(strName))


static func _scan_scene(strScene: String, dicOut: Dictionary) -> void:
	var strText := FileAccess.get_file_as_string(strScene)
	if strText.find(STR_SLOT_SCRIPT) < 0:
		return
	var strSlotResId := ""
	var strNode := ""
	var bolIsSlot := false
	var strId := ""
	for strLine: String in strText.split("\n"):
		if strLine.begins_with("[ext_resource") and strLine.find(STR_SLOT_SCRIPT) >= 0:
			strSlotResId = _attribute(strLine, "id")
		elif strLine.begins_with("["):
			_add_found(dicOut, strScene, strNode, bolIsSlot, strId)
			bolIsSlot = false
			strId = ""
			strNode = _attribute(strLine, "name") if strLine.begins_with("[node") else ""
		elif strNode != "" and strSlotResId != "" \
				and strLine.strip_edges() == "script = ExtResource(\"%s\")" % strSlotResId:
			bolIsSlot = true
		elif strNode != "" and strLine.begins_with("strModelId = "):
			strId = strLine.substr("strModelId = ".length()).strip_edges().trim_prefix("\"").trim_suffix("\"")
	_add_found(dicOut, strScene, strNode, bolIsSlot, strId)


static func _add_found(dicOut: Dictionary, strScene: String, strNode: String, bolIsSlot: bool, strId: String) -> void:
	if not bolIsSlot or strId == "":
		return
	if not dicOut.has(strId):
		dicOut[strId] = [] as Array[String]
	(dicOut[strId] as Array[String]).append("%s: %s" % [strScene, strNode])


static func _attribute(strLine: String, strName: String) -> String:
	var strKey := " %s=\"" % strName
	var intStart := strLine.find(strKey)
	if intStart < 0:
		return ""
	intStart += strKey.length()
	var intEnd := strLine.find("\"", intStart)
	return strLine.substr(intStart, intEnd - intStart)
