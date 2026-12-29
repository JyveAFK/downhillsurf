class_name BlobShadow
extends MeshInstance3D
## A soft dark oval on the ground under the rider. It shows only when the sun casts no real
## shadows: in web builds, and on the lowest steps of the automatic quality (see Quality).

static var _material: ShaderMaterial


## `size`: metres across and along.
static func create(size: Vector2) -> BlobShadow:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = load("res://shaders/blob_shadow.gdshader")
	var blob := BlobShadow.new()
	blob.name = "BlobShadow"
	var plane := PlaneMesh.new()
	plane.size = size
	blob.mesh = plane
	blob.material_override = _material
	blob.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return blob


func _ready() -> void:
	Quality.changed.connect(_look)
	_look()


func _look() -> void:
	visible = Quality.sun_shadows() <= 0.0
