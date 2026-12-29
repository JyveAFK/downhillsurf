class_name TreeField
extends Node3D
## Draws the hill trees that Scenery has placed, in one of two ways that can be switched
## while riding (show_imposters):
##
## - Full models all the way out.
## - Imposters: past SWAP metres each tree is a flat card of a few triangles, cut to the tree's
##   outline and showing pictures of it baked from 64 sides, with its normals, so the sun, dusk
##   and moonlight fall on it as on the model. Full models are drawn only near the camera.
##
## The imposters are baked from the tree models the first time they are wanted (this needs a
## display) with NoisyTerrain's TreeImpostorBaker. The next ride reuses those of any model that
## hasn't changed; the built-in broadleaf trees are shaped by the seed, so a new seed bakes them.

## Metres from the camera at which an imposter has fully taken over. Past the sun's shadows
## (110 m, see main.tscn), as the imposters cast none.
const SWAP := 150.0
## Metres before that over which it dissolves in.
const FADE := 30.0
## Trees are grouped in tiles this wide, so that the ones out of view are skipped: small
## for the models near the camera, large for what is drawn far away.
const NEAR_TILE := 128.0
const FAR_TILE := 512.0
const FAR_END := 4000.0

## The built-in trees' material.
var foliage_material: ShaderMaterial
## Are imposters on show now?
var imposters := false
## How far trees are drawn, times FAR_END (set_reach).
var _reach := 1.0


## One tree model and all the trees that use it.
class Kind:
	var mesh: Mesh
	var custom := false ## From the PropSet: it keeps its own materials.
	var trees: Array = [] ## Of [Transform3D, tint].
	var card: Mesh ## The imposter's, once baked.
	var card_material: ShaderMaterial


## The bakes of the latest ride, by what the model looks like (see _look).
static var _baked := {} # int -> TreeImpostor

var _kinds: Array[Kind] = []
var _baking := 0
var _busy := false


## Trees all of one model; `trees` is an Array of [Transform3D, tint].
func add_trees(mesh: Mesh, custom: bool, trees: Array) -> void:
	for kind in _kinds:
		if kind.mesh == mesh:
			kind.trees.append_array(trees)
			return
	var kind := Kind.new()
	kind.mesh = mesh
	kind.custom = custom
	kind.trees = trees.duplicate()
	_kinds.append(kind)


func count() -> int:
	var n := 0
	for kind in _kinds:
		n += kind.trees.size()
	return n


## Draw the trees, with or without imposters. Await it: the first time with imposters, they
## are baked over a few dozen frames.
func show_imposters(on: bool) -> void:
	if _busy:
		return
	_busy = true
	if on:
		on = await _bake_all()
	for c in get_children():
		c.queue_free()
	for kind in _kinds:
		var material: Material = null if kind.custom else foliage_material
		if on:
			for mmi in _plant(kind.mesh, material, kind.trees, NEAR_TILE):
				# Until the furthest tree in the tile has become an imposter.
				_visible_to(mmi, SWAP + mmi.multimesh.get_aabb().size.length() * 0.5, 20.0)
			for mmi in _plant(kind.card, kind.card_material, kind.trees, FAR_TILE):
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				_visible_far(mmi)
		else:
			for mmi in _plant(kind.mesh, material, kind.trees, FAR_TILE):
				_visible_far(mmi)
	imposters = on
	_busy = false


## Draw trees only this far, times the usual. Changes at once.
func set_reach(share: float) -> void:
	_reach = share
	for c in get_children():
		if c.has_meta("far"):
			(c as MultiMeshInstance3D).visibility_range_end = FAR_END * share


func _visible_to(mmi: MultiMeshInstance3D, distance: float, margin: float) -> void:
	mmi.visibility_range_end = distance
	mmi.visibility_range_end_margin = margin
	mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF


func _visible_far(mmi: MultiMeshInstance3D) -> void:
	mmi.set_meta("far", true)
	_visible_to(mmi, FAR_END * _reach, 150.0)


## One MultiMesh for each tile that has trees in it.
func _plant(mesh: Mesh, material: Material, trees: Array, tile: float) -> Array[MultiMeshInstance3D]:
	var tiles := {}
	for t: Array in trees:
		var at: Vector3 = (t[0] as Transform3D).origin
		var key := Vector2i(floori(at.x / tile), floori(at.z / tile))
		if not tiles.has(key):
			tiles[key] = []
		tiles[key].append(t)
	var out: Array[MultiMeshInstance3D] = []
	for key: Vector2i in tiles:
		var items: Array = tiles[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.use_colors = true # without instance colours the Compatibility renderer draws them black
		mm.mesh = mesh
		mm.instance_count = items.size()
		for i in items.size():
			mm.set_instance_transform(i, items[i][0])
			mm.set_instance_custom_data(i, Color(items[i][1], 0, 0, 0))
			mm.set_instance_color(i, Color.WHITE)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = material
		add_child(mmi)
		out.append(mmi)
	return out


# --- Baking --------------------------------------------------------------------------------

## Bakes the kinds that have no imposter yet, all at once. False if that can't be done here.
func _bake_all() -> bool:
	if DisplayServer.get_name() == "headless":
		print("[Trees] no display to bake imposters with: full models only")
		return false
	var t0 := Time.get_ticks_msec()
	var todo: Array[Kind] = []
	for kind in _kinds:
		if kind.card == null:
			todo.append(kind)
	var looks := {}
	for kind in _kinds:
		looks[_look(kind)] = true
	for look: int in _baked.keys():
		if not looks.has(look):
			_baked.erase(look) # only for an earlier seed's trees
	_baking = todo.size()
	var before := _baked.size()
	for kind in todo:
		_bake(kind)
	while _baking > 0:
		await get_tree().process_frame
	if _baked.size() > before:
		print("[Trees] baked %d imposters in %.2f s" % [_baked.size() - before, (Time.get_ticks_msec() - t0) / 1000.0])
	for kind in _kinds:
		if kind.card == null:
			push_warning("TreeField: an imposter could not be baked, using full models.")
			return false
	return true


func _bake(kind: Kind) -> void:
	var look := _look(kind)
	var imposter: TreeImpostor = _baked.get(look)
	if imposter == null:
		var baker := TreeImpostorBaker.new()
		baker.tile_size = 128 # a 15 m tree is about 90 pixels tall at SWAP on a 1080p screen
		imposter = await baker.bake(_bakeable(kind), self)
		if imposter != null:
			_baked[look] = imposter
	if imposter != null:
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/tree_imposter_plain.gdshader" if kind.custom else "res://shaders/tree_imposter.gdshader")
		# Four triangles hug a tree's outline, so little is shaded that isn't tree.
		imposter.apply(m, TreeImpostor.Layout.TRIANGLES, true)
		m.set_shader_parameter("normal_atlas", imposter.normal_atlas)
		m.set_shader_parameter("fade_start", SWAP - FADE)
		m.set_shader_parameter("fade_end", SWAP)
		if kind.custom:
			m.set_shader_parameter("tint_amount", 0.0) # your own materials aren't tinted either
		else:
			for uniform: String in ["sway", "sway_height"]:
				m.set_shader_parameter(uniform, foliage_material.get_shader_parameter(uniform))
		kind.card = imposter.make_mesh(TreeImpostor.Layout.TRIANGLES)
		kind.card_material = m
	_baking -= 1


## The model as the baker needs it: the built-in trees have no material of their own, only
## vertex colours that the foliage shader reads.
func _bakeable(kind: Kind) -> Mesh:
	if kind.custom:
		return kind.mesh
	var plain := StandardMaterial3D.new()
	plain.vertex_color_use_as_albedo = true
	plain.roughness = 1.0
	plain.metallic_specular = 0.0
	plain.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mesh: Mesh = _screen_colours(kind.mesh) if Quality.compatibility else kind.mesh.duplicate()
	for i in mesh.get_surface_count():
		mesh.surface_set_material(i, plain)
	return mesh


## On the web's renderer a standard material takes vertex colours for screen colours, where the
## foliage shader takes them for light: turned into screen colours, both show the same.
func _screen_colours(mesh: Mesh) -> Mesh:
	var out := ArrayMesh.new()
	for i in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(i)
		if arrays[Mesh.ARRAY_COLOR] != null:
			var colours: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
			for k in colours.size():
				colours[k] = colours[k].linear_to_srgb()
			arrays[Mesh.ARRAY_COLOR] = colours
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return out


## Tells models apart by their shape, colours and materials.
func _look(kind: Kind) -> int:
	var parts := []
	for i in kind.mesh.get_surface_count():
		parts.append(kind.mesh.surface_get_arrays(i))
		parts.append(kind.mesh.surface_get_material(i))
	return hash(parts)
