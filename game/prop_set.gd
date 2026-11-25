class_name PropSet
extends Resource
## The models used for the scenery. Every list left empty uses the built-in placeholder.
##
## To use your own models: make a PropSet (.tres) in the inspector, drop meshes into the
## lists, and set it as `props` on the Main node. When a list has several meshes, each
## placed prop picks one at random (from the seed, so a run always looks the same).
##
## Sizes: trees, bushes, grass, flowers and rocks should be about 1 unit tall (or wide for
## rocks) with their base at the origin; they are scaled when placed. Cottages and town
## buildings are used at their real size in metres, front facing +Z.
## Vertex colours and the mesh's own materials are kept.

@export var conifers: Array[Mesh] = []
@export var broadleaf_trees: Array[Mesh] = []
@export var bushes: Array[Mesh] = []
@export var grass: Array[Mesh] = []
@export var flowers: Array[Mesh] = []
@export var rocks: Array[Mesh] = []
@export var cottages: Array[Mesh] = []
@export var town_houses: Array[Mesh] = []

## Overall amount of trees (1 = default).
@export_range(0.0, 3.0) var tree_density := 1.0
## Overall amount of grass tufts by the road (1 = default). Lower it for phones and the web.
@export_range(0.0, 3.0) var grass_density := 1.0
