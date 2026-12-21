class_name ModelSlot
extends Node3D
## A place in a scene where a model can be swapped. Its children are the placeholder (the
## meshes you see in the editor and in the repo). When the game runs and your models folder
## has a model for strModelId, the placeholder meshes are removed and yours is put here
## instead, with the map's extras (scale, offset, rotation, material, animation, particles).
##
## Marker3D children of the placeholder are kept, so anything that looks for them still
## finds them. If your model has a node with the same name (an empty, a Marker3D, any
## Node3D), get_marker() returns yours first. Nodes listed in dicAttach are moved onto a
## marker after a swap (e.g. a smoke emitter onto "Smoke").
##
## Drop it in: add a Node3D with this script where the model goes (its origin is the
## model's base, the model faces -Z), move the placeholder meshes under it, and set
## strModelId to a stable id like "train/engine". Nothing else: the Models dock finds it
## by scanning the project's scenes.

## Sent after the slot has its model: bolOverride is true when it is one of yours.
signal model_ready(nodModel: Node3D, bolOverride: bool)

## Stable id for this model, e.g. "train/engine" (a path-like name: it is also where a model
## is found by name, user_models/scenes/train/engine.glb).
@export var strModelId: String = ""
## Untick to always keep the placeholder here.
@export var bolAllowOverride: bool = true
## Nodes (paths from this slot, often "../Smoke") to move onto a marker of the model after a
## swap, so they sit where your model wants them. Key: node path, value: marker name.
@export var dicAttach: Dictionary[NodePath, String] = {}

## The model in use: your model, or this slot itself when it shows the placeholder.
var nodModel: Node3D = null
var bolIsOverride: bool = false


func _ready() -> void:
	nodModel = self
	if bolAllowOverride and strModelId != "" and not Engine.is_editor_hint():
		var nodOverride := ModelOverride.instantiate_override(strModelId)
		if nodOverride != null:
			_swap_in(nodOverride)
	model_ready.emit(nodModel, bolIsOverride)


## A marker (any Node3D) by name: from your model first, then from the placeholder's kept
## Marker3D children. Null if neither has it.
func get_marker(strName: String) -> Node3D:
	if bolIsOverride:
		var nodFound := nodModel.find_child(strName, true, false) as Node3D
		if nodFound != null:
			return nodFound
	return find_child(strName, true, false) as Node3D


func _swap_in(nodOverride: Node3D) -> void:
	for nodChild: Node in get_children():
		if nodChild is Marker3D:
			continue
		remove_child(nodChild)
		nodChild.queue_free()
	nodOverride.name = "Model"
	add_child(nodOverride)
	nodModel = nodOverride
	bolIsOverride = true
	for npaPath: NodePath in dicAttach:
		var nodTarget := get_node_or_null(npaPath) as Node3D
		var nodMarker := get_marker(dicAttach[npaPath])
		if nodTarget == null or nodMarker == null:
			push_warning("ModelOverride: %s can't attach %s to marker \"%s\" (not found)." % [strModelId, npaPath, dicAttach[npaPath]])
			continue
		nodTarget.global_transform = nodMarker.global_transform
