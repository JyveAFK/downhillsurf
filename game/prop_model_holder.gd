class_name PropModelHolder
extends Node3D
## Holds one of your ModelOverride models, made as soon as `id` is set (so it is there the
## moment a scene with this node is instantiated). The game places this node; the model
## inside keeps the scale, offset and rotation from the Models dock. Made by PropModels.

@export var id := "":
	set(v):
		id = v
		for c in get_children():
			c.free()
		var model := ModelOverride.instantiate_override(id) if id != "" else null
		if model != null:
			add_child(model)
