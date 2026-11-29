class_name PropSet
extends Resource
## The models used for the scenery, the rider and the board. Everything left empty uses the
## built-in placeholder.
##
## To use your own models: make a PropSet (.tres) in the inspector (New Resource, PropSet),
## fill in what you like, and set it as `props` on the Main node. When a list has several
## entries, each placed prop picks one at random (from the seed, so a run always looks the
## same).
##
## Sizes: trees, bushes, grass, flowers and rocks should be about 1 unit tall (or wide for
## rocks) with their base at the origin; they are scaled when placed. Everything else is used
## at its real size in metres, front facing +Z (cottages and houses face the road or the sea).
## Vertex colours and the mesh's own materials are kept.

@export_group("Planted in thousands (meshes only)")
@export var conifers: Array[Mesh] = []
@export var broadleaf_trees: Array[Mesh] = []
@export var bushes: Array[Mesh] = []
@export var grass: Array[Mesh] = []
@export var flowers: Array[Mesh] = []
@export var rocks: Array[Mesh] = []
## Overall amount of trees (1 = default). The Detail option scales it too.
@export_range(0.0, 3.0) var tree_density := 1.0
## Overall amount of grass tufts by the road (1 = default).
@export_range(0.0, 3.0) var grass_density := 1.0

@export_group("Buildings (meshes or scenes)")
## Cottages along the road. A scene can carry its own particles, animation and scripts
## (chimney smoke, a turning windmill...).
@export var cottages: Array[Mesh] = []
@export var cottage_scenes: Array[PackedScene] = []
## Your own cottages stand on a stone plinth where the ground slopes, as the built-in ones do.
## Turn this off if your models carry their own plinth: each then stands at the lowest corner
## of the ground under it (its floor at the origin) and digs into the slope, so give it a
## plinth deep enough for the steepest plots. The built-in cottages always keep theirs.
@export var cottage_plinths := true
## Houses and hotels in the seaside town.
@export var town_houses: Array[Mesh] = []
@export var town_house_scenes: Array[PackedScene] = []

@export_group("Along the road")
## What the rider passes through at the finish, at the start of the last straight (an arch,
## a flag...). Its origin sits on the middle of the road; the road runs along -Z.
@export var end_structure: PackedScene
## A street lamp, placed now and then by the road (origin at its foot, the road on its +X
## side). Lamps glow at magic hour and at night: give it a node called "Glow" (a mesh with
## an emissive material) and/or an OmniLight3D/SpotLight3D, and they are switched on for you.
@export var street_light: PackedScene
## Railings along the drops. A section is a mesh about 2 m long, running from z = 0 to
## z = -2 along the road, x = 0 at the railing's line (+X towards the drop), y = 0 at road
## level; it is bent to follow each curve. A post is placed every `rail_post_spacing` m.
@export var rail_section: Mesh
@export var rail_post: Mesh
@export_range(1.0, 10.0) var rail_post_spacing := 4.0
## Tunnel gateways of your own, one for each path width (Thin path, Medium road, Wide road),
## used at both ends of every tunnel. Origin at the base, in the middle of the road at the
## opening; front facing +Z, which is turned out of the tunnel towards the road. Openings to
## leave (width x height, metres, from the road; the top corners cut off at 45 degrees):
## small 5.2 x 4.1, medium 7.4 x 5.3, large 9.8 x 6.6. A size left empty uses the nearest one
## you gave, scaled to fit; all empty = the built-in concrete. A hidden block the size of
## your gateway (its bounding box) runs back into the hill behind it, so no ground or gap
## shows above or beside it: make the face roughly fill that box, seen from the front.
@export var tunnel_portal_small: PackedScene
@export var tunnel_portal_medium: PackedScene
@export var tunnel_portal_large: PackedScene

@export_group("The ending")
## A one-off building in the village where the ride ends (a clock tower, a fountain...):
## at the back corner of the end square, where you roll to a stop. Origin at its base, front
## facing +Z (towards the road and the sea). Empty = a clock tower.
@export var ending_landmark: PackedScene
## A boat (or any vessel) out on the water in front of the end square. Origin at sea level,
## bow along -Z. Easiest: duplicate res://game/ending_boat.tscn and put your model and
## particles under its "Float" node, which bobs and rocks. Empty = that scene with a
## placeholder sailing boat.
@export var ending_boat: PackedScene
## The island out in the bay, off the seafront (always there, so you glimpse it from the
## mountain). Origin at sea level in the middle of the island. Empty = a green wooded island.
@export var bay_island: PackedScene
## Something to stand on the island (a lighthouse, a chapel...): origin at its base, front
## facing +Z, which is turned towards the town. On the built-in island it stands on the
## seaward shoulder; on your own island, at its origin. Empty = nothing.
@export var island_scene: PackedScene

@export_group("Materials")
## Materials of your own for the built-in surfaces. Empty = the built-in toon look.
## Any material works (StandardMaterial3D, ORMMaterial3D, or a ShaderMaterial). A shader
## of your own may declare any of the built-in shader's uniforms to receive them too: the
## road gets half_width, centre_line, edge_lines and gravel (see shaders/road.gdshader); the
## water gets coast_tex, coast_rect, town_offset and the time of day's colours (see
## shaders/water.gdshader). UVs: the road's are x = metres across from the middle, y = metres
## along; the terrain has none (use world position / triplanar).
@export var road_material: Material
## Tunnel portals, the finish arch's concrete.
@export var concrete_material: Material
## The inside of the tunnels.
@export var tube_material: Material
## The built-in railings (a rail_section mesh of your own keeps its own material instead).
@export var rail_material: Material
@export var terrain_material: Material
@export var water_material: Material

@export_group("Extras")
## A few dozen of these are scattered beside the road for flavour, from the seed.
@export var special_scenes: Array[PackedScene] = []
@export_range(0, 200) var special_count := 30

@export_group("Rider and board")
## The rider: see game/rider_model.gd for what it needs (an AnimationPlayer with named
## animations, or code of your own). Empty = res://game/rider_model.tscn.
@export var rider_model: PackedScene
## The board: see game/board.gd. Empty = res://game/board.tscn.
@export var board: PackedScene

@export_group("Screen")
## The speedometer in the top-left corner. A 3D scene (see game/speed_dial_3d.gd: a dial
## about 1 unit across facing +Z, with a node named `Needle`) is lit by the world's sun and
## sky as you ride; a 2D Control scene is shown as it is. Either gets `kmh` (and a 3D dial
## `value`, 0 to 1) set every frame. Empty = res://game/speed_dial_3d.tscn.
@export var speed_dial: PackedScene
