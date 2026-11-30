class_name Road
extends Node3D
## The asphalt ribbon with its markings, the tunnels, the railings along the drops, and the
## finish arch at the start of the last straight.
##
## Path width (GameSettings.PathWidth): WIDE is a two-lane road with a centre line, MEDIUM a
## single lane with edge lines only, THIN a pale gravel path with wooden rails.

enum RailStyle { METAL, WOOD }

const STEP := 2.0
const RAIL_OFFSET := 0.9 ## Guardrail distance beyond the asphalt edge.
## The tunnel tube runs this far out past each end of the hill, and the portal stands there.
## It must cover the slot the ground leaves for the tube (see Terrain), so no gap shows.
const PORTAL_OUT := 7.5
## Height of the portal face above the road (on the wide road; scaled like the tunnel).
const PORTAL_TOP := 13.6
## Wing walls run this far out in front of each portal face.
const PORTAL_WINGS := 6.5
## The road's edge slopes down past the asphalt, this wide and this deep, into the ground,
## so no gap shows under the road from beside it.
const VERGE_WIDTH := 1.1
const VERGE_DROP := 0.7

var course: Course
var field: WorldField
var road_material: Material
var concrete_material: Material
var rail_material: Material
var lamp_material: Material
var tube_material: Material
var path_width := 2 ## GameSettings.PathWidth
var rail_style := RailStyle.METAL
## Optional: your own railing (see PropSet). Null uses the built-in style.
var rail_section: Mesh
var rail_post: Mesh
var rail_post_spacing := 4.0
## Optional: what the rider passes through at the finish. Null uses a stone arch.
var end_structure: PackedScene
## A tunnel gateway of the player's own (PropSet tunnel_portal_*, see portal_choice) and its
## scale; null = the built-in concrete portals.
var portal_scene: PackedScene
var portal_scale := 1.0

## Per 2 m step, which sides have a guardrail (bit 1 = left, bit 2 = right). Props avoid them.
var rails := PackedByteArray()


func build(p_course: Course, p_field: WorldField) -> void:
	course = p_course
	field = p_field
	_build_ribbon()
	for t in course.tunnels:
		_build_tunnel(t)
	_plan_rails()
	_build_rails()
	_build_finish()


func _build_ribbon() -> void:
	var w := course.half_width + 0.35
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	var n := int(course.length / STEP) + 1
	var vw := w + VERGE_WIDTH
	var lanes := [-vw, -w, -course.half_width * 0.5, 0.0, course.half_width * 0.5, w, vw]
	if path_width == 0:
		lanes = [-vw, -w, 0.0, w, vw]
	for i in n:
		var s := minf(float(i) * STEP, course.length)
		var f := course.frame(s)
		var dark := course.tunnel_ramp(s, 8.0)
		for x: float in lanes:
			var verge := absf(x) > w + 0.01
			verts.append(f.origin + f.basis.x * x + Vector3(0, 0.04 - (VERGE_DROP if verge else 0.0), 0))
			norms.append((f.basis.y + f.basis.x * signf(x) * 0.35).normalized() if verge else f.basis.y)
			uvs.append(Vector2(x, s))
			cols.append(Color(dark, 0, 0))
	var m := lanes.size()
	for i in n - 1:
		for j in m - 1:
			var a := i * m + j
			var b := a + m
			idx.append_array([a, b, a + 1, a + 1, b, b + 1])
	add_child(_mesh_instance(verts, norms, uvs, cols, idx, road_material))


func _build_tunnel(t: Vector2) -> void:
	# A boxy tube with chamfered ceiling corners, faces pointing inwards, and a portal at each end.
	var hw := course.half_width + 1.3
	var edge := course.half_width + 0.3
	# Narrower roads get a lower, smaller tunnel to match.
	var k := tunnel_scale()
	var ch := 1.6 * k # the chamfer
	# Floor strip from the asphalt edge to the wall, up the wall, across the chamfered
	# ceiling, down and back along the floor: one loop, so every face points inwards.
	var section := [Vector2(-edge, 0.03), Vector2(-hw, 0.03), Vector2(-hw, 4.6 * k), Vector2(-hw + ch, 6.6 * k), Vector2(hw - ch, 6.6 * k), Vector2(hw, 4.6 * k), Vector2(hw, 0.03), Vector2(edge, 0.03)]
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	var s0 := t.x - PORTAL_OUT
	var s1 := t.y + PORTAL_OUT
	var n := int((s1 - s0) / STEP) + 1
	var m := section.size()
	for i in n:
		var s := minf(s0 + float(i) * STEP, s1)
		var f := course.frame(s)
		var up := Vector3.UP
		for j in m:
			var p: Vector2 = section[j]
			verts.append(f.origin + f.basis.x * p.x + up * p.y)
			var nn := Vector2.ZERO
			if j > 0:
				nn += (section[j] - section[j - 1]).orthogonal()
			if j < m - 1:
				nn += (section[j + 1] - section[j]).orthogonal()
			nn = nn.normalized()
			norms.append((f.basis.x * nn.x + up * nn.y).normalized())
			var shade := 0.4 if j <= 1 or j >= m - 2 else 0.62
			cols.append(Color(shade, shade, shade * 0.97))
	for i in n - 1:
		for j in m - 1:
			var a := i * m + j
			var b := a + m
			idx.append_array([a, a + 1, b, a + 1, b + 1, b])
	var tube := _mesh_instance(verts, norms, PackedVector2Array(), cols, idx, tube_material)
	tube.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	add_child(tube)
	# Ceiling lamps.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ls := s0 + 6.0
	while ls < s1 - 3.0:
		var f := course.frame(ls)
		var xf := Transform3D(Basis(f.basis.x, Vector3.UP, f.basis.x.cross(Vector3.UP)), f.origin + Vector3(0, 6.6 * k - 0.1, 0))
		Placeholders.box(st, xf, Vector3(0.5, 0.15, 2.2), Color.WHITE)
		ls += 12.0
	var lamps := MeshInstance3D.new()
	lamps.mesh = st.commit()
	lamps.material_override = lamp_material
	lamps.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lamps)
	# Portals: a concrete face around the opening at each end.
	var pst := SurfaceTool.new()
	pst.begin(Mesh.PRIMITIVE_TRIANGLES)
	for end: float in [s0, s1]:
		var f := course.frame(end)
		var fwd := f.basis.x.cross(Vector3.UP) # back up the road
		var b := Basis(f.basis.x, Vector3.UP, fwd)
		var o := f.origin
		var into := -1.0 if end == s0 else 1.0 # along b.z: into the hill
		var c := Color(0.86, 0.84, 0.8)
		var side := 7.0 * k
		var top := PORTAL_TOP * k # top of the face
		var wide := hw + maxf(side, 6.5)
		var own := portal_scene != null
		if own:
			# The player's gateway, front (+Z) facing out of the tunnel; the hidden block
			# behind it is the size of the model.
			var out := b.z * -into
			var g := portal_scene.instantiate() as Node3D
			if g != null:
				g.transform = Transform3D(Basis(Vector3.UP.cross(out), Vector3.UP, out).scaled(Vector3.ONE * portal_scale), o)
				add_child(g)
			top = course.portal_top
			wide = course.portal_half_wide
			# A kerb each side just outside the opening, over the strip of ground that is
			# opened round the face (Terrain), in case the gateway does not reach down there.
			for sx: float in [-1.0, 1.0]:
				Placeholders.box(pst, Transform3D(b, o + b.x * sx * (hw + 0.45) - b.z * into * 1.6 + Vector3(0, -0.7, 0)), Vector3(1.9, 1.5, 3.2), c.darkened(0.1))
		else:
			Placeholders.box(pst, Transform3D(b, o + b.x * (hw + side * 0.5) + Vector3(0, top * 0.5 - 1.0, 0)), Vector3(side, top + 2.0, 1.6), c)
			Placeholders.box(pst, Transform3D(b, o - b.x * (hw + side * 0.5) + Vector3(0, top * 0.5 - 1.0, 0)), Vector3(side, top + 2.0, 1.6), c)
			Placeholders.box(pst, Transform3D(b, o + Vector3(0, (6.6 * k + top) * 0.5, 0)), Vector3(hw * 2.0 + 0.1, top - 6.6 * k + 0.2, 1.6), c)
			Placeholders.box(pst, Transform3D(b, o + Vector3(0, top - 0.3, 0)), Vector3(hw * 2.0 + side * 2.0 + 0.6, 0.6, 2.0), c.darkened(0.15))
		# The portal is a solid block running back into the hill above the tube, so the ground
		# behind the face (kept below its top, see WorldField) is always covered: no gap shows
		# between the face and the hillside, from below or from above.
		var deep := WorldField.PORTAL_BLOCK + 1.0
		# Keep its underside clear of the tube's ceiling where the road inside runs higher.
		var rise := 0.0
		for i in 5:
			rise = maxf(rise, course.position(end - into * deep * float(i) / 4.0).y - o.y)
		var low := 6.6 * k + 0.3 + rise
		Placeholders.box(pst, Transform3D(b, o + b.z * into * (deep * 0.5) + Vector3(0, (low + top) * 0.5, 0)), Vector3(wide * 2.0, top - low, deep), c.darkened(0.06))
		for sx: float in [-1.0, 1.0]:
			# Beside the tube under the block, down to below the ground.
			Placeholders.box(pst, Transform3D(b, o + b.x * sx * (hw + 0.05 + (wide - hw) * 0.5) + b.z * into * (deep * 0.5) + Vector3(0, (6.6 * k + 0.3 - 3.0) * 0.5, 0)), Vector3(wide - hw - 0.1, 6.6 * k + 0.3 + 3.0, deep), c.darkened(0.06))
			# Wing walls out in front, so the ground can be opened round the portal unseen.
			if not own:
				Placeholders.box(pst, Transform3D(b, o + b.x * sx * (hw + side * 0.5) - b.z * into * (PORTAL_WINGS * 0.5) + Vector3(0, top * 0.35 - 1.0, 0)), Vector3(side, top * 0.7 + 2.0, PORTAL_WINGS), c.darkened(0.03))
		# Fill the two top corners of the opening down to the tube's chamfered ceiling.
		for sx: float in [-1.0, 1.0]:
			for dz: float in [-0.8, 0.8]:
				var a := Vector3(sx * hw, 4.6 * k, dz)
				var bb := Vector3(sx * hw, 6.6 * k + 0.1, dz)
				var cc := Vector3(sx * (hw - ch), 6.6 * k + 0.1, dz)
				var xf := Transform3D(b, o)
				Placeholders.tri(pst, xf, a, bb, cc, c)
				Placeholders.tri(pst, xf, a, cc, bb, c)
	var portals := MeshInstance3D.new()
	pst.index()
	portals.mesh = pst.commit()
	portals.material_override = concrete_material
	add_child(portals)


func _plan_rails() -> void:
	var n := int(course.length / STEP) + 1
	rails.resize(n)
	rails.fill(0)
	for side: float in [-1.0, 1.0]:
		var bit := 1 if side < 0.0 else 2
		var flags := PackedByteArray()
		flags.resize(n)
		for i in n:
			var s := float(i) * STEP
			if course.tunnel_ramp(s, 25.0) > 0.0 or s > course.length - course.final_approach + 40.0:
				continue
			var p := course.position(s)
			var r := course.right(s) * side
			var probe := p + r * (course.half_width + 7.0)
			var drop := p.y - field.height_at(probe.x, probe.z)
			flags[i] = 1 if drop > 2.2 else 0
		# Close short gaps, then drop short runs.
		_fill_runs(flags, 0, 10)
		_fill_runs(flags, 1, 12)
		for i in n:
			if flags[i] == 1:
				rails[i] |= bit


## Turns runs of `value` shorter than `shortest` steps into the other value.
static func _fill_runs(flags: PackedByteArray, value: int, shortest: int) -> void:
	var i := 0
	var n := flags.size()
	while i < n:
		if flags[i] != value:
			i += 1
			continue
		var j := i
		while j < n and flags[j] == value:
			j += 1
		if j - i < shortest and i > 0 and j < n:
			for k in range(i, j):
				flags[k] = 1 - value
		i = j


## Tunnels are made lower on narrower roads (1 on the wide road).
## The player's tunnel gateway for `path_width` (0 thin, 1 medium, 2 wide) from `props`, and
## its scale: [scene, scale], or [null, 1.0] for the built-in portals. A size left empty uses
## the nearest one given (the larger on a tie), scaled to the opening this path needs.
static func portal_choice(props: PropSet, p_path_width: int, half_widths: Array) -> Array:
	if props == null:
		return [null, 1.0]
	var given: Array = [props.tunnel_portal_small, props.tunnel_portal_medium, props.tunnel_portal_large]
	var best := -1
	for i in given.size():
		if given[i] == null:
			continue
		var d := absi(i - p_path_width)
		if best < 0 or d < absi(best - p_path_width) or (d == absi(best - p_path_width) and i > best):
			best = i
	if best < 0:
		return [null, 1.0]
	return [given[best], scale_for(half_widths[p_path_width]) / scale_for(half_widths[best])]


## The box round everything a scene draws, in its own space (made once, then freed).
static func scene_bounds(scene: PackedScene) -> AABB:
	var root := scene.instantiate()
	var box := AABB()
	var first := true
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		if n is VisualInstance3D:
			var xf := Transform3D()
			var up: Node = n
			while up != root and up != null:
				if up is Node3D:
					xf = (up as Node3D).transform * xf
				up = up.get_parent()
			var a := xf * (n as VisualInstance3D).get_aabb()
			box = a if first else box.merge(a)
			first = false
	root.free()
	return box


func tunnel_scale() -> float:
	return scale_for(course.half_width)


static func scale_for(half_width: float) -> float:
	return clampf(lerpf(0.62, 1.0, (half_width - 1.3) / 2.3), 0.62, 1.0)


func _build_rails() -> void:
	if rails.count(0) == rails.size():
		return
	var section := rail_section
	var post := rail_post
	if section == null:
		section = _wood_section() if rail_style == RailStyle.WOOD else _metal_section()
	if post == null and rail_section == null:
		post = _wood_post() if rail_style == RailStyle.WOOD else _metal_post()
	var spacing := maxf(rail_post_spacing if rail_section != null else (2.5 if rail_style == RailStyle.WOOD else 4.0), 0.5)
	var lat := course.half_width + RAIL_OFFSET
	# One surface tool per surface of the section mesh (each keeps its own material).
	var tools := []
	for si in section.get_surface_count():
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		tools.append(st)
	var post_xfs: Array[Transform3D] = []
	var n := rails.size()
	for side: float in [-1.0, 1.0]:
		var bit := 1 if side < 0.0 else 2
		var since_post := spacing # so each run starts with a post
		for i in n - 1:
			if (rails[i] & bit) == 0 or (rails[i + 1] & bit) == 0:
				if (rails[i] & bit) != 0 and i > 0 and (rails[i - 1] & bit) != 0:
					post_xfs.append(_rail_frame(float(i) * STEP, side, lat)) # end of the run
				since_post = spacing
				continue
			var s0 := float(i) * STEP
			for si in section.get_surface_count():
				_bend_into(tools[si], section, si, s0, side, lat)
			while since_post >= spacing:
				post_xfs.append(_rail_frame(s0 + (since_post - spacing), side, lat))
				since_post -= spacing
			since_post += STEP
	var mesh := ArrayMesh.new()
	for si in tools.size():
		var st: SurfaceTool = tools[si]
		st.index()
		st.commit(mesh)
		var m := section.surface_get_material(si)
		mesh.surface_set_material(si, m if m != null and rail_section != null else rail_material)
	var mi := MeshInstance3D.new()
	mi.name = "Railings"
	mi.mesh = mesh
	add_child(mi)
	if post != null and not post_xfs.is_empty():
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = post
		mm.instance_count = post_xfs.size()
		for k in post_xfs.size():
			mm.set_instance_transform(k, post_xfs[k])
		var posts := MultiMeshInstance3D.new()
		posts.name = "RailPosts"
		posts.multimesh = mm
		if rail_post == null or rail_section == null:
			posts.material_override = rail_material
		add_child(posts)


## A frame on the railing line at s: +X towards the drop, -Z along the road (for the left
## side, the frame is turned round so nothing is mirrored).
func _rail_frame(s: float, side: float, lat: float) -> Transform3D:
	var r := course.right(s)
	var b := Basis(r * side, Vector3.UP, -course.forward(s) * side)
	return Transform3D(b, course.position(s) + r * (side * lat))


## Adds one 2 m railing section at s0, bent to follow the road.
func _bend_into(st: SurfaceTool, mesh: Mesh, si: int, s0: float, side: float, lat: float) -> void:
	var arr := mesh.surface_get_arrays(si)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var norms = arr[Mesh.ARRAY_NORMAL]
	var cols = arr[Mesh.ARRAY_COLOR]
	var uvs = arr[Mesh.ARRAY_TEX_UV]
	var idx = arr[Mesh.ARRAY_INDEX]
	var s_ref := s0 if side > 0.0 else s0 + STEP
	var order: PackedInt32Array = idx if idx != null and not (idx as PackedInt32Array).is_empty() else PackedInt32Array(range(verts.size()))
	for k in order:
		var v := verts[k]
		var s := clampf(s_ref - side * v.z, 0.0, course.length)
		var r := course.right(s)
		var fwd := course.forward(s)
		if norms != null and not (norms as PackedVector3Array).is_empty():
			var nn: Vector3 = norms[k]
			st.set_normal((r * side * nn.x + Vector3.UP * nn.y - fwd * side * nn.z).normalized())
		if cols != null and not (cols as PackedColorArray).is_empty():
			st.set_color(cols[k])
		if uvs != null and not (uvs as PackedVector2Array).is_empty():
			st.set_uv(uvs[k])
		st.add_vertex(course.position(s) + r * (side * (lat + v.x)) + Vector3.UP * v.y)


# Built-in railings, in the same form as your own: 2 m along -Z, +X towards the drop.

static func _metal_section() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var metal := Color(0.86, 0.87, 0.9)
	# The beam: a shallow W profile, faces both ways.
	for band in [[0.48, 0.66, 0.0], [0.66, 0.84, 0.06]]:
		var y0: float = band[0]
		var y1: float = band[1]
		var bulge: float = band[2]
		var q := [Vector3(bulge, y0, 0), Vector3(bulge, y0, -STEP), Vector3(0.06 - bulge, y1, -STEP), Vector3(0.06 - bulge, y1, 0)]
		_double_quad(st, q, Vector3.LEFT, metal)
	return st.commit()


static func _metal_post() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	Placeholders.box(st, Transform3D(Basis(), Vector3(0.1, 0.4, 0)), Vector3(0.12, 1.4, 0.12), Color(0.62, 0.63, 0.66))
	return st.commit()


static func _wood_section() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wood := Color(0.62, 0.44, 0.28)
	for y: float in [0.45, 0.9]:
		Placeholders.box(st, Transform3D(Basis(), Vector3(0.0, y, -STEP * 0.5)), Vector3(0.07, 0.11, STEP + 0.02), wood.darkened(0.08 if y < 0.5 else 0.0))
	return st.commit()


static func _wood_post() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	Placeholders.box(st, Transform3D(Basis(), Vector3(0.06, 0.35, 0)), Vector3(0.14, 1.3, 0.14), Color(0.5, 0.35, 0.22))
	Placeholders.box(st, Transform3D(Basis(), Vector3(0.06, 1.03, 0)), Vector3(0.18, 0.06, 0.18), Color(0.44, 0.3, 0.19))
	return st.commit()


# --- The finish ---------------------------------------------------------------------------

## The frame at the finish line: origin on the middle of the road, -Z along it.
func finish_frame() -> Transform3D:
	var s := course.finish_s()
	return Transform3D(Basis(course.right(s), Vector3.UP, -course.forward(s)), course.position(s))


func _build_finish() -> void:
	var xf := finish_frame()
	if end_structure != null:
		var n := end_structure.instantiate()
		if n is Node3D:
			n.name = "EndStructure"
			add_child(n)
			(n as Node3D).global_transform = xf
			return
		n.free()
	# A stone arch over the road, with a little pennant on top.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw := course.half_width + 1.5
	var stone := Color(0.86, 0.82, 0.74)
	var h := 4.2 + course.half_width * 0.35
	for sx: float in [-1.0, 1.0]:
		var foot := xf.origin + xf.basis.x * (sx * (hw + 0.45))
		var ground := field.height_at(foot.x, foot.z) if field != null else foot.y
		var low := minf(ground, xf.origin.y) - 1.0
		var tall := xf.origin.y + h - low
		Placeholders.box(st, Transform3D(xf.basis, Vector3(foot.x, low + tall * 0.5, foot.z)), Vector3(0.9, tall, 0.9), stone)
		Placeholders.box(st, Transform3D(xf.basis, foot + Vector3(0, xf.origin.y - foot.y + h + 0.1, 0)), Vector3(1.15, 0.25, 1.15), stone.darkened(0.12))
	# The lintel, stepped, with a keystone.
	var top := xf.origin + Vector3(0, h + 0.2, 0)
	Placeholders.box(st, Transform3D(xf.basis, top + Vector3(0, 0.3, 0)), Vector3(hw * 2.0 + 2.2, 0.7, 1.0), stone)
	Placeholders.box(st, Transform3D(xf.basis, top + Vector3(0, 0.8, 0)), Vector3(hw * 2.0 + 1.2, 0.35, 0.8), stone.darkened(0.06))
	Placeholders.box(st, Transform3D(xf.basis, top + Vector3(0, 0.25, 0)), Vector3(0.8, 0.95, 1.1), stone.lightened(0.1))
	# Bunting under the lintel.
	var flags := [Color(0.95, 0.35, 0.3), Color(0.98, 0.82, 0.3), Color(0.3, 0.62, 0.85), Color(0.98, 0.97, 0.95)]
	var count := int(hw * 2.0 / 0.8)
	for i in count:
		var t := (float(i) + 0.5) / float(count)
		var x := lerpf(-hw + 0.3, hw - 0.3, t)
		var sag := 0.5 * (1.0 - pow(2.0 * t - 1.0, 2.0))
		var c := xf.origin + xf.basis.x * x + Vector3(0, h - 0.15 - sag, 0)
		var a := Vector3(-0.25, 0.0, 0.0)
		var b := Vector3(0.25, 0.0, 0.0)
		var d := Vector3(0.0, -0.45, 0.0)
		var col: Color = flags[i % flags.size()]
		Placeholders.tri(st, Transform3D(xf.basis, c), a, b, d, col)
		Placeholders.tri(st, Transform3D(xf.basis, c), a, d, b, col)
	st.index()
	var mi := MeshInstance3D.new()
	mi.name = "FinishArch"
	mi.mesh = st.commit()
	mi.material_override = concrete_material
	add_child(mi)


static func _double_quad(st: SurfaceTool, q: Array, n: Vector3, color: Color) -> void:
	for pass_i in 2:
		var order := [0, 1, 2, 0, 2, 3] if pass_i == 0 else [0, 2, 1, 0, 3, 2]
		var nn := n if pass_i == 0 else -n
		for k in order:
			st.set_color(color)
			st.set_normal(nn)
			st.add_vertex(q[k])


func _mesh_instance(verts: PackedVector3Array, norms: PackedVector3Array, uvs: PackedVector2Array, cols: PackedColorArray, idx: PackedInt32Array, mat: Material) -> MeshInstance3D:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	if not uvs.is_empty():
		arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	return mi
