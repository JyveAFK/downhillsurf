class_name PropModels
extends RefCounted
## Fills a PropSet's slots with your own models from the ModelOverride addon: each slot has
## an id (listed in the Models dock through res://model_placeholders.cfg), and a model you
## picked for that id is used before the PropSet's own entry. Slots with no model of yours
## keep the PropSet's entry, or the built-in placeholder. The rest of the game only sees the
## PropSet, so it doesn't know where a model came from.
##
## Add a slot: a line in one of the tables below, and its id in model_placeholders.cfg.

## Slots holding a list take this many models of yours each: ids end in _1 to _4 (fill in as
## many as you like, in any order).
const VARIANTS := 4

## PropSet property -> id. One scene each.
const SCENES := {
	"rider_model": "ride/rider",
	"board": "ride/board",
	"speed_dial": "ride/speed_dial",
	"end_structure": "road/end_structure",
	"street_light": "road/street_light",
	"tunnel_portal_small": "road/tunnel_portal_small",
	"tunnel_portal_medium": "road/tunnel_portal_medium",
	"tunnel_portal_large": "road/tunnel_portal_large",
	"ending_landmark": "ending/landmark",
	"ending_boat": "ending/boat",
	"bay_island": "ending/island",
	"island_scene": "ending/island_top",
}
## One mesh each.
const MESHES := {
	"rail_section": "road/rail_section",
	"rail_post": "road/rail_post",
}
## Lists of meshes (planted in thousands, so a scene is flattened into one mesh).
const MESH_LISTS := {
	"conifers": "nature/conifer",
	"broadleaf_trees": "nature/broadleaf",
	"bushes": "nature/bush",
	"grass": "nature/grass",
	"flowers": "nature/flower",
	"rocks": "nature/rock",
}
## Lists of scenes -> [id, the PropSet's list of plain meshes for the same thing, if any].
const SCENE_LISTS := {
	"cottage_scenes": ["buildings/cottage", "cottages"],
	"town_house_scenes": ["buildings/town_house", "town_houses"],
	"special_scenes": ["extras/special", ""],
}
## Only the Material field of these ids is used.
const MATERIALS := {
	"road_material": "materials/road",
	"concrete_material": "materials/concrete",
	"tube_material": "materials/tube",
	"rail_material": "materials/rail",
	"terrain_material": "materials/terrain",
	"water_material": "materials/water",
}


## `props` (may be null) with your models filled in. It is a copy when anything changes, so
## the PropSet itself is never altered.
static func apply(props: PropSet) -> PropSet:
	var found := {}
	for slot: String in SCENES:
		var scene := _scene(SCENES[slot], slot)
		if scene != null:
			found[slot] = scene
	for slot: String in MESHES:
		var mesh := _mesh(MESHES[slot])
		if mesh != null:
			found[slot] = mesh
	for slot: String in MESH_LISTS:
		var meshes: Array[Mesh] = []
		for i in VARIANTS:
			var mesh := _mesh("%s_%d" % [MESH_LISTS[slot], i + 1])
			if mesh != null:
				meshes.append(mesh)
		if not meshes.is_empty():
			found[slot] = meshes
	for slot: String in SCENE_LISTS:
		var scenes: Array[PackedScene] = []
		for i in VARIANTS:
			var scene := _scene("%s_%d" % [SCENE_LISTS[slot][0], i + 1], slot)
			if scene != null:
				scenes.append(scene)
		if not scenes.is_empty():
			found[slot] = scenes
			if SCENE_LISTS[slot][1] != "":
				var none: Array[Mesh] = []
				found[SCENE_LISTS[slot][1]] = none
	for slot: String in MATERIALS:
		var material := _material(MATERIALS[slot])
		if material != null:
			found[slot] = material
	if found.is_empty():
		return props
	var out: PropSet = props.duplicate() if props != null else PropSet.new()
	for slot: String in found:
		out.set(slot, found[slot])
	print("[Models] your own: ", ", ".join(PackedStringArray(found.keys())))
	return out


## Your model for `id` as a scene, or null. A scene with the game's own script on its root is
## used as it is; any other model goes inside what the game expects there (so a plain .glb
## boat bobs, and a plain .glb dial's Needle turns).
static func _scene(id: String, slot: String) -> PackedScene:
	var model := ModelOverride.instantiate_override(id)
	if model == null:
		return null # none, or it didn't load (then the addon has warned)
	var ready_made := model is RiderModel or model is Board or model is EndingBoat or model is SpeedDial3D
	model.free()
	if ready_made:
		return load(ModelOverride.find_override_path(id)) as PackedScene
	var holder := PropModelHolder.new()
	holder.name = "Model"
	var root: Node3D = holder
	match slot:
		"ending_boat":
			root = EndingBoat.new()
			var floating := Node3D.new()
			floating.name = "Float"
			root.add_child(floating)
			floating.owner = root
			floating.add_child(holder)
		"speed_dial":
			root = SpeedDial3D.new()
			root.add_child(holder)
	if root != holder:
		holder.owner = root
	holder.id = id
	var scene := PackedScene.new()
	var err := scene.pack(root)
	root.free()
	return scene if err == OK else null


## Your model for `id` as one mesh, or null: every mesh in it, where it stands, with its
## materials and the map's scale, offset and rotation.
static func _mesh(id: String) -> Mesh:
	var model := ModelOverride.instantiate_override(id)
	if model == null:
		return null
	var parts: Array[MeshInstance3D] = []
	if model is MeshInstance3D:
		parts.append(model)
	for n in model.find_children("*", "MeshInstance3D", true, false):
		parts.append(n)
	var out: Mesh = null
	if parts.size() == 1 and _placed(parts[0], model).is_equal_approx(Transform3D()) and not _dressed(parts[0]):
		out = parts[0].mesh # as it is, with its own levels of detail
	else:
		var merged := ArrayMesh.new()
		for part in parts:
			if part.mesh == null:
				continue
			for i in part.mesh.get_surface_count():
				var st := SurfaceTool.new()
				st.append_from(part.mesh, i, _placed(part, model))
				st.set_material(part.get_active_material(i))
				st.commit(merged)
		if merged.get_surface_count() > 0:
			out = merged
	model.free()
	if out == null:
		push_warning("PropModels: there is no mesh in your model for %s, using the placeholder." % id)
	return out


## Where `node` stands in the model's parent's space (the model's own transform included).
static func _placed(node: Node3D, model: Node3D) -> Transform3D:
	var xf := node.transform
	var n: Node = node
	while n != model:
		n = n.get_parent()
		if n is Node3D:
			xf = (n as Node3D).transform * xf
	return xf


## Does this instance wear materials that aren't the mesh's own?
static func _dressed(part: MeshInstance3D) -> bool:
	if part.material_override != null:
		return true
	for i in part.get_surface_override_material_count():
		if part.get_surface_override_material(i) != null:
			return true
	return false


static func _material(id: String) -> Material:
	var entry := ModelOverride.get_entry(id)
	var path := str(entry["material"])
	if path == "" or not ModelOverride.is_enabled() or not bool(entry["enabled"]):
		return null
	path = ModelOverride.resolve_path(path)
	var material: Material = load(path) as Material if ResourceLoader.exists(path) else null
	if material == null:
		push_warning("PropModels: material %s for %s didn't load, using the built-in one." % [path, id])
	return material
