@tool
extends EditorDock
## The Models dock (editor only, never in the game). Lists every placeholder id the project
## uses (ModelSlot nodes in scenes, and ids registered for code in model_placeholders.cfg),
## shows what each will use, and lets you pick your own model and extras for each. Writes
## the map file in your models folder; settings for "use my models" and the folder go in
## user://model_override.cfg on this machine.

const INT_COL_ID := 0
const INT_COL_USING := 1
const STR_SCENE_FILTERS := "*.tscn, *.scn, *.glb, *.gltf ; Scenes and models,*.res, *.tres, *.obj, *.mesh ; Meshes"
const STR_MATERIAL_FILTERS := "*.tres, *.res, *.material ; Materials"
const STR_PARTICLE_FILTERS := "*.tscn, *.scn ; Particle scenes"
const STR_PLACEHOLDER_FILTERS := "*.tscn, *.scn ; Placeholder scenes"

var _chkEnabled: CheckBox
var _chkOtherFolder: CheckBox
var _lneFolder: LineEdit
var _lblFolder: Label
var _btnGitignore: Button
var _treIds: Tree
var _vbxEntry: VBoxContainer
var _lblEntryId: Label
var _lblEntryWhere: Label
var _chkEntryEnabled: CheckBox
var _lneScene: LineEdit
var _lneMaterial: LineEdit
var _lneParticles: LineEdit
var _lneMarker: LineEdit
var _lneAnimation: LineEdit
var _arrScale: Array[SpinBox] = []
var _arrOffset: Array[SpinBox] = []
var _arrRotation: Array[SpinBox] = []
var _lneNotes: LineEdit
var _lneNewId: LineEdit
var _lneNewPath: LineEdit
var _dlgFile: EditorFileDialog

var _strSelectedId: String = ""
var _bolFilling: bool = false
var _cbFilePicked: Callable
## id -> Array[String] of where it is used (from the scan and the registry).
var _dicUses: Dictionary = {}
var _tmrRescan: Timer


func _init() -> void:
	title = "Models"
	default_slot = EditorDock.DOCK_SLOT_RIGHT_UL
	layout_key = "model_override"
	icon_name = &"MeshInstance3D"
	custom_minimum_size = Vector2(260, 300)
	_build()


func _ready() -> void:
	ModelOverride.notifier().changed.connect(_refresh_soon)
	var efsFiles := EditorInterface.get_resource_filesystem()
	if efsFiles != null:
		efsFiles.filesystem_changed.connect(_refresh_soon)
	_refresh()


# ------------------------------------------------------------------ building the UI

func _build() -> void:
	var scrMain := ScrollContainer.new()
	scrMain.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scrMain)
	var vbxMain := VBoxContainer.new()
	vbxMain.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbxMain.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scrMain.add_child(vbxMain)

	# Settings for this machine.
	_chkEnabled = CheckBox.new()
	_chkEnabled.text = "Use my models"
	_chkEnabled.tooltip_text = "Off: the game always uses the placeholders (only on this machine)."
	_chkEnabled.toggled.connect(_on_enabled_toggled)
	vbxMain.add_child(_chkEnabled)

	_chkOtherFolder = CheckBox.new()
	_chkOtherFolder.text = "Look in another folder"
	_chkOtherFolder.tooltip_text = "Instead of res://user_models. Outside the project, .glb / .gltf load at run time and .obj can't be used."
	_chkOtherFolder.toggled.connect(_on_folder_changed.unbind(1))
	vbxMain.add_child(_chkOtherFolder)

	var hbxFolder := HBoxContainer.new()
	vbxMain.add_child(hbxFolder)
	_lneFolder = LineEdit.new()
	_lneFolder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lneFolder.placeholder_text = "Folder with your models"
	_lneFolder.text_submitted.connect(_on_folder_changed.unbind(1))
	_lneFolder.focus_exited.connect(_on_folder_changed)
	hbxFolder.add_child(_lneFolder)
	hbxFolder.add_child(_make_button("…", "Pick the folder", _on_pick_folder))

	_lblFolder = Label.new()
	_lblFolder.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbxMain.add_child(_lblFolder)
	_btnGitignore = _make_button("Add user_models/ to .gitignore", "So your models never go to GitHub.", _on_add_gitignore)
	vbxMain.add_child(_btnGitignore)

	var hbxTools := HBoxContainer.new()
	vbxMain.add_child(hbxTools)
	hbxTools.add_child(_make_button("Rescan", "Look for placeholders and models again.", _on_rescan))
	hbxTools.add_child(_make_button("Make folders", "Make the models folder with meshes, scenes and materials.", _on_make_folders))
	hbxTools.add_child(_make_button("Open folder", "Show the models folder in your file manager.", _on_open_folder))

	# The list of ids.
	_treIds = Tree.new()
	_treIds.columns = 2
	_treIds.column_titles_visible = true
	_treIds.set_column_title(INT_COL_ID, "Id")
	_treIds.set_column_title(INT_COL_USING, "Using")
	_treIds.set_column_expand_ratio(INT_COL_ID, 3)
	_treIds.set_column_expand_ratio(INT_COL_USING, 2)
	_treIds.set_column_clip_content(INT_COL_ID, false)
	_treIds.hide_root = true
	_treIds.select_mode = Tree.SELECT_ROW
	_treIds.custom_minimum_size = Vector2(0, 180)
	_treIds.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_treIds.item_selected.connect(_on_item_selected)
	vbxMain.add_child(_treIds)

	# The selected id's entry.
	_vbxEntry = VBoxContainer.new()
	vbxMain.add_child(_vbxEntry)
	_vbxEntry.add_child(HSeparator.new())
	_lblEntryId = Label.new()
	_lblEntryId.add_theme_font_size_override("font_size", 15)
	_vbxEntry.add_child(_lblEntryId)
	_lblEntryWhere = Label.new()
	_lblEntryWhere.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lblEntryWhere.modulate = Color(1, 1, 1, 0.6)
	_vbxEntry.add_child(_lblEntryWhere)
	_chkEntryEnabled = CheckBox.new()
	_chkEntryEnabled.text = "Use my model for this id"
	_chkEntryEnabled.toggled.connect(_commit.unbind(1))
	_vbxEntry.add_child(_chkEntryEnabled)

	var grdEntry := GridContainer.new()
	grdEntry.columns = 2
	_vbxEntry.add_child(grdEntry)
	_lneScene = _add_path_row(grdEntry, "Model", "Empty: found by name, scenes/<id>.glb (.tscn …) or meshes/<id>.res", STR_SCENE_FILTERS)
	_lneMaterial = _add_path_row(grdEntry, "Material", "Optional: put on every mesh of the model", STR_MATERIAL_FILTERS)
	_lneParticles = _add_path_row(grdEntry, "Particles", "Optional: a particle scene added to the model", STR_PARTICLE_FILTERS)
	_lneMarker = _add_text_row(grdEntry, "At marker", "Node in the model to put the particles on (e.g. Smoke)")
	_lneAnimation = _add_text_row(grdEntry, "Animation", "Optional: animation to play on the model's AnimationPlayer")
	_arrScale = _add_vector_row(grdEntry, "Scale", 0.001, 1000.0, 0.01)
	_arrOffset = _add_vector_row(grdEntry, "Offset (m)", -1000.0, 1000.0, 0.01)
	_arrRotation = _add_vector_row(grdEntry, "Rotation (°)", -360.0, 360.0, 1.0)
	_lneNotes = _add_text_row(grdEntry, "Notes", "Anything to remember about this model")

	var hbxEntryTools := HBoxContainer.new()
	_vbxEntry.add_child(hbxEntryTools)
	hbxEntryTools.add_child(_make_button("Clear entry", "Forget this id's model and extras (your files stay).", _on_clear_entry))
	hbxEntryTools.add_child(_make_button("Unregister id", "Remove this id from model_placeholders.cfg (for ids made from code).", _on_unregister))

	# Registering an id made from code.
	vbxMain.add_child(HSeparator.new())
	var lblRegister := Label.new()
	lblRegister.text = "Register an id made from code"
	lblRegister.tooltip_text = "For ModelOverride.instantiate(\"id\"): the id and its placeholder scene go in res://model_placeholders.cfg (committed)."
	lblRegister.mouse_filter = Control.MOUSE_FILTER_STOP
	vbxMain.add_child(lblRegister)
	_lneNewId = LineEdit.new()
	_lneNewId.placeholder_text = "Id, e.g. train/carriage"
	vbxMain.add_child(_lneNewId)
	var hbxNewPath := HBoxContainer.new()
	vbxMain.add_child(hbxNewPath)
	_lneNewPath = LineEdit.new()
	_lneNewPath.placeholder_text = "Placeholder scene (res://…)"
	_lneNewPath.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbxNewPath.add_child(_lneNewPath)
	hbxNewPath.add_child(_make_button("…", "Pick the placeholder scene", func() -> void:
		_open_file_dialog(EditorFileDialog.FILE_MODE_OPEN_FILE, EditorFileDialog.ACCESS_RESOURCES, "res://", STR_PLACEHOLDER_FILTERS,
				func(strPath: String) -> void: _lneNewPath.text = strPath)))
	vbxMain.add_child(_make_button("Register", "Add the id to res://model_placeholders.cfg.", _on_register))

	_dlgFile = EditorFileDialog.new()
	_dlgFile.file_selected.connect(_on_file_dialog_picked)
	_dlgFile.dir_selected.connect(_on_file_dialog_picked)
	add_child(_dlgFile)

	_tmrRescan = Timer.new()
	_tmrRescan.one_shot = true
	_tmrRescan.wait_time = 0.3
	_tmrRescan.timeout.connect(_refresh)
	add_child(_tmrRescan)


func _make_button(strText: String, strTip: String, cbPressed: Callable) -> Button:
	var btnNew := Button.new()
	btnNew.text = strText
	btnNew.tooltip_text = strTip
	btnNew.pressed.connect(cbPressed)
	return btnNew


func _add_label(grdParent: GridContainer, strText: String) -> void:
	var lblNew := Label.new()
	lblNew.text = strText
	grdParent.add_child(lblNew)


func _add_text_row(grdParent: GridContainer, strLabel: String, strTip: String) -> LineEdit:
	_add_label(grdParent, strLabel)
	var lneNew := LineEdit.new()
	lneNew.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lneNew.placeholder_text = strTip
	lneNew.tooltip_text = strTip
	lneNew.text_submitted.connect(_commit.unbind(1))
	lneNew.focus_exited.connect(_commit)
	grdParent.add_child(lneNew)
	return lneNew


func _add_path_row(grdParent: GridContainer, strLabel: String, strTip: String, strFilters: String) -> LineEdit:
	_add_label(grdParent, strLabel)
	var hbxRow := HBoxContainer.new()
	hbxRow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grdParent.add_child(hbxRow)
	var lneNew := LineEdit.new()
	lneNew.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lneNew.placeholder_text = strTip
	lneNew.tooltip_text = strTip + "\nPaths inside the models folder are stored relative to it."
	lneNew.text_submitted.connect(_commit.unbind(1))
	lneNew.focus_exited.connect(_commit)
	hbxRow.add_child(lneNew)
	hbxRow.add_child(_make_button("…", "Pick a file", func() -> void: _pick_into(lneNew, strFilters)))
	return lneNew


func _add_vector_row(grdParent: GridContainer, strLabel: String, fltMin: float, fltMax: float, fltStep: float) -> Array[SpinBox]:
	_add_label(grdParent, strLabel)
	var hbxRow := HBoxContainer.new()
	hbxRow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grdParent.add_child(hbxRow)
	var arrOut: Array[SpinBox] = []
	for strAxis: String in ["x", "y", "z"]:
		var spnAxis := SpinBox.new()
		spnAxis.min_value = fltMin
		spnAxis.max_value = fltMax
		spnAxis.step = fltStep
		spnAxis.prefix = strAxis
		spnAxis.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		spnAxis.custom_minimum_size.x = 60
		spnAxis.value_changed.connect(_commit.unbind(1))
		hbxRow.add_child(spnAxis)
		arrOut.append(spnAxis)
	return arrOut


# ------------------------------------------------------------------ filling it in

func _refresh_soon() -> void:
	if _tmrRescan != null and _tmrRescan.is_inside_tree():
		_tmrRescan.start()


func _refresh() -> void:
	_bolFilling = true
	_chkEnabled.button_pressed = ModelOverride.is_enabled()
	_chkOtherFolder.button_pressed = ModelOverride.is_using_other_folder()
	if not _lneFolder.has_focus():
		_lneFolder.text = ModelOverride.get_other_folder()
	_lneFolder.editable = _chkOtherFolder.button_pressed
	_bolFilling = false
	_update_folder_label()
	_fill_tree()
	_fill_entry()


func _update_folder_label() -> void:
	var strFolder := ModelOverride.get_folder()
	var arrLines: Array[String] = ["Using " + strFolder]
	var bolExists := DirAccess.dir_exists_absolute(strFolder)
	if not bolExists:
		arrLines.append("It doesn't exist yet: Make folders makes it.")
	elif not ModelOverride.is_folder_in_project():
		arrLines.append("Outside the project: .glb / .gltf load at run time, no import settings.")
	if not ModelOverride.is_enabled():
		arrLines.append("Use my models is off: everything uses placeholders.")
	_btnGitignore.visible = strFolder == ModelOverride.STR_DEFAULT_FOLDER and not is_gitignored()
	if _btnGitignore.visible:
		arrLines.append("Not in .gitignore yet!")
	_lblFolder.text = "\n".join(arrLines)


func _fill_tree() -> void:
	_dicUses = ModelSlotScanner.scan()
	var dicRegistered := ModelOverride.get_registered_placeholders()
	for strId: String in dicRegistered:
		if not _dicUses.has(strId):
			_dicUses[strId] = [] as Array[String]
		(_dicUses[strId] as Array[String]).append("registered: " + str(dicRegistered[strId]))
	var arrIds: Array[String] = []
	for strId: String in _dicUses:
		arrIds.append(strId)
	for strId: String in ModelOverride.get_mapped_ids():
		if not arrIds.has(strId):
			arrIds.append(strId)
	arrIds.sort()

	_treIds.clear()
	var treRoot := _treIds.create_item()
	var treSelect: TreeItem = null
	for strId: String in arrIds:
		var treItem := _treIds.create_item(treRoot)
		treItem.set_text(INT_COL_ID, strId)
		treItem.set_metadata(INT_COL_ID, strId)
		var arrWhere: Array[String] = _dicUses.get(strId, [] as Array[String])
		var strUsing := ModelOverride.describe(strId)
		var strWhere := "Not used by the game." if arrWhere.is_empty() else "\n".join(arrWhere)
		if arrWhere.is_empty():
			treItem.set_custom_color(INT_COL_ID, Color(1, 1, 1, 0.45))
		treItem.set_tooltip_text(INT_COL_ID, strId + "\n" + strWhere)
		var strShort := strUsing.get_slice(":", 0)
		var colUsing := Color(1, 1, 1, 0.6)
		if strShort == "missing":
			strShort = "missing!"
			colUsing = Color(1.0, 0.45, 0.4)
		elif strShort == "mapped" or strShort == "by name":
			strShort = "mine (%s)" % strShort
			colUsing = Color(0.5, 0.95, 0.55)
		if not ModelOverride.is_enabled() and strUsing != "placeholder" and strUsing != "off":
			strShort += ", all off"
			colUsing = Color(1, 1, 1, 0.6)
		treItem.set_text(INT_COL_USING, strShort)
		treItem.set_tooltip_text(INT_COL_USING, strUsing)
		treItem.set_custom_color(INT_COL_USING, colUsing)
		if strId == _strSelectedId:
			treSelect = treItem
	if treSelect != null:
		treSelect.select(INT_COL_ID)
	elif _strSelectedId != "":
		_strSelectedId = ""


func _fill_entry() -> void:
	_vbxEntry.visible = _strSelectedId != ""
	if _strSelectedId == "":
		return
	_bolFilling = true
	var dicEntry := ModelOverride.get_entry(_strSelectedId)
	_lblEntryId.text = _strSelectedId
	var arrWhere: Array[String] = _dicUses.get(_strSelectedId, [] as Array[String])
	_lblEntryWhere.text = "Placeholder: " + ("not used by the game." if arrWhere.is_empty() else ", ".join(arrWhere)) \
			+ "\nUsing: " + ModelOverride.describe(_strSelectedId)
	_chkEntryEnabled.button_pressed = bool(dicEntry["enabled"])
	_set_line(_lneScene, str(dicEntry["scene"]))
	_set_line(_lneMaterial, str(dicEntry["material"]))
	_set_line(_lneParticles, str(dicEntry["particles"]))
	_set_line(_lneMarker, str(dicEntry["particles_marker"]))
	_set_line(_lneAnimation, str(dicEntry["animation"]))
	_set_line(_lneNotes, str(dicEntry["notes"]))
	_set_vector(_arrScale, dicEntry["scale"])
	_set_vector(_arrOffset, dicEntry["offset"])
	_set_vector(_arrRotation, dicEntry["rotation"])
	_bolFilling = false


func _set_line(lneTarget: LineEdit, strText: String) -> void:
	if not lneTarget.has_focus():
		lneTarget.text = strText


func _set_vector(arrSpins: Array[SpinBox], vc3Value: Vector3) -> void:
	arrSpins[0].set_value_no_signal(vc3Value.x)
	arrSpins[1].set_value_no_signal(vc3Value.y)
	arrSpins[2].set_value_no_signal(vc3Value.z)


func _get_vector(arrSpins: Array[SpinBox]) -> Vector3:
	return Vector3(arrSpins[0].value, arrSpins[1].value, arrSpins[2].value)


## Is the default models folder in res://.gitignore?
static func is_gitignored() -> bool:
	if not FileAccess.file_exists("res://.gitignore"):
		return false
	for strLine: String in FileAccess.get_file_as_string("res://.gitignore").split("\n"):
		var strClean := strLine.strip_edges().trim_prefix("/").trim_suffix("/")
		if strClean == "user_models" or strClean == "user_models/*" or strClean == "user_models/**":
			return true
	return false


## Adds user_models/ to res://.gitignore (makes the file if there is none).
static func add_to_gitignore() -> void:
	var strText := ""
	if FileAccess.file_exists("res://.gitignore"):
		strText = FileAccess.get_file_as_string("res://.gitignore")
	if strText != "" and not strText.ends_with("\n"):
		strText += "\n"
	strText += "\n# Your own models for ModelOverride: never on GitHub.\n/user_models/\n"
	var filOut := FileAccess.open("res://.gitignore", FileAccess.WRITE)
	if filOut != null:
		filOut.store_string(strText)
		filOut.close()


# ------------------------------------------------------------------ handlers

func _on_enabled_toggled(bolOn: bool) -> void:
	if not _bolFilling:
		ModelOverride.set_enabled(bolOn)


func _on_folder_changed() -> void:
	if _bolFilling:
		return
	var strFolder := _lneFolder.text.strip_edges()
	if strFolder.is_absolute_path() and not strFolder.begins_with("res://"):
		var strLocal := ProjectSettings.localize_path(strFolder)
		if strLocal.begins_with("res://"):
			strFolder = strLocal
	if _chkOtherFolder.button_pressed == ModelOverride.is_using_other_folder() \
			and strFolder == ModelOverride.get_other_folder():
		return
	ModelOverride.set_other_folder(_chkOtherFolder.button_pressed, strFolder)


func _on_pick_folder() -> void:
	_open_file_dialog(EditorFileDialog.FILE_MODE_OPEN_DIR, EditorFileDialog.ACCESS_FILESYSTEM,
			ProjectSettings.globalize_path(ModelOverride.get_folder()), "",
			func(strPath: String) -> void:
				_lneFolder.text = strPath
				_chkOtherFolder.button_pressed = true
				_on_folder_changed())


func _on_add_gitignore() -> void:
	add_to_gitignore()
	_update_folder_label()


func _on_rescan() -> void:
	ModelOverride.reload()


func _on_make_folders() -> void:
	var intErr := ModelOverride.make_folders()
	if intErr != OK:
		push_warning("ModelOverride: couldn't make %s (error %d)." % [ModelOverride.get_folder(), intErr])
	if ModelOverride.is_folder_in_project():
		EditorInterface.get_resource_filesystem().scan()
	_refresh()


func _on_open_folder() -> void:
	var strFolder := ModelOverride.get_folder()
	if not DirAccess.dir_exists_absolute(strFolder):
		ModelOverride.make_folders()
	OS.shell_show_in_file_manager(ProjectSettings.globalize_path(strFolder), true)


func _on_item_selected() -> void:
	var treItem := _treIds.get_selected()
	_strSelectedId = "" if treItem == null else str(treItem.get_metadata(INT_COL_ID))
	_fill_entry()


func _commit() -> void:
	if _bolFilling or _strSelectedId == "":
		return
	var dicEntry: Dictionary = {
		"enabled": _chkEntryEnabled.button_pressed,
		"scene": _lneScene.text.strip_edges(),
		"material": _lneMaterial.text.strip_edges(),
		"particles": _lneParticles.text.strip_edges(),
		"particles_marker": _lneMarker.text.strip_edges(),
		"animation": _lneAnimation.text.strip_edges(),
		"scale": _get_vector(_arrScale),
		"offset": _get_vector(_arrOffset),
		"rotation": _get_vector(_arrRotation),
		"notes": _lneNotes.text.strip_edges(),
	}
	if dicEntry == ModelOverride.get_entry(_strSelectedId):
		return
	var intErr := ModelOverride.set_entry(_strSelectedId, dicEntry)
	if intErr != OK:
		push_warning("ModelOverride: couldn't save %s (error %d)." % [ModelOverride.get_map_path(), intErr])


func _on_clear_entry() -> void:
	if _strSelectedId != "":
		ModelOverride.remove_entry(_strSelectedId)


func _on_unregister() -> void:
	if _strSelectedId != "":
		ModelOverride.unregister_placeholder(_strSelectedId)
		_refresh()


func _on_register() -> void:
	var strId := _lneNewId.text.strip_edges()
	var strPath := _lneNewPath.text.strip_edges()
	if strId == "" or strPath == "":
		push_warning("ModelOverride: give an id and a placeholder scene to register.")
		return
	ModelOverride.register_placeholder(strId, strPath)
	_lneNewId.text = ""
	_lneNewPath.text = ""
	_strSelectedId = strId
	_refresh()


func _pick_into(lneTarget: LineEdit, strFilters: String) -> void:
	var strFolder := ModelOverride.get_folder()
	var intAccess := EditorFileDialog.ACCESS_RESOURCES if ModelOverride.is_folder_in_project() else EditorFileDialog.ACCESS_FILESYSTEM
	_open_file_dialog(EditorFileDialog.FILE_MODE_OPEN_FILE, intAccess, strFolder, strFilters,
			func(strPath: String) -> void:
				lneTarget.text = ModelOverride.relative_path(strPath)
				_commit())


func _open_file_dialog(intMode: EditorFileDialog.FileMode, intAccess: EditorFileDialog.Access, strDir: String, strFilters: String, cbPicked: Callable) -> void:
	_cbFilePicked = cbPicked
	_dlgFile.file_mode = intMode
	_dlgFile.access = intAccess
	_dlgFile.clear_filters()
	if strFilters != "":
		for strGroup: String in _split_filter_groups(strFilters):
			var arrParts: PackedStringArray = strGroup.split(";")
			_dlgFile.add_filter(arrParts[0].strip_edges(), arrParts[1].strip_edges() if arrParts.size() > 1 else "")
	if DirAccess.dir_exists_absolute(strDir):
		_dlgFile.current_dir = strDir
	_dlgFile.popup_file_dialog()


## "*.a, *.b ; Name,*.c ; Other" -> ["*.a, *.b ; Name", "*.c ; Other"].
func _split_filter_groups(strFilters: String) -> Array[String]:
	var arrOut: Array[String] = []
	var strCurrent := ""
	for strPart: String in strFilters.split(","):
		strCurrent = strPart if strCurrent == "" else strCurrent + "," + strPart
		if strPart.find(";") >= 0:
			arrOut.append(strCurrent.strip_edges())
			strCurrent = ""
	if strCurrent.strip_edges() != "":
		arrOut.append(strCurrent.strip_edges())
	return arrOut


func _on_file_dialog_picked(strPath: String) -> void:
	if _cbFilePicked.is_valid():
		_cbFilePicked.call(strPath)
