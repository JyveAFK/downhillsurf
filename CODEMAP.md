# Code map: Downhill Surf

Where things are. How the game plays, its settings, model slots and testing: [README.md](README.md).

## How it fits together

- `game/title.tscn` (the main scene) sets the choices in the `GameSettings` autoload, then opens
  `game/main.tscn`.
- `main.gd` builds the whole ride once, in `_build()`, and then runs it. Nothing streams. The order matters,
  as each step reads the ones before it: `Course` (road line), `Land` (natural hills), `WorldField` (height
  grid with the road carved in), then `Terrain`, `Road`, `Scenery`, `Town`, `StreetLights`, `BayIsland`,
  the sea with `SeaCoast`, and `Clouds`.
- `Rider` moves along the `Course` by distance, not physics. `ChaseCamera`, `Hud`, `RideAudio`, `RideMusic`,
  `Daylight` and `Birds` follow it, updated from `main.gd`.
- Everything comes from the seed. Models come from a `PropSet`, or from `Placeholders` where a slot is empty.

## `game/`

**The land and road**

| File | What it does | Connects to |
| --- | --- | --- |
| `course.gd` | Road line from the seed: bends, hairpins, slope, tunnels, ice. | Used by nearly everything |
| `land.gd` | Hills before the road is cut, from NoiseTerrain's recipe. | Course, the addon |
| `world_field.gd` | 4 m height grid with the road carved in; ground height and distance to the road. | Course, land |
| `terrain.gd` | Ground meshes at three levels of detail. | World field, land |
| `road.gd` | Road surface, tunnels, railings, finish arch. | Course, world field, prop set |
| `scenery.gd` | Trees, grass, rocks, cottages, as MultiMeshes. | World field, road, prop set |
| `town.gd` | The seaside town, end square and clocks, and the trick that keeps it far away. | Course, world field, prop set |
| `street_lights.gd`, `bay_island.gd`, `ending_boat.gd` | Lamps, the island in the bay, the moored boat. | Town, prop set |
| `sea_coast.gd` | Distance-from-shore texture for the water shader. | Land |
| `clouds.gd`, `birds.gd`, `daylight.gd` | Clouds, flocks, time of day. | `main.gd` |
| `parallel.gd` | Runs jobs on threads, or on the main thread where there are none (web). | World field, terrain, sea coast |

**The ride**

- `main.gd`: building, ride states, input, demo loop, and the command-line options for testing (listed at the
  top of the file).
- `rider.gd` (speed, lean, drift, stepping off, the ending) with `rider_model.gd` and `board.gd`, each with
  its own scene for your models; `offroad_spray.gd` (grass, dust and ice spray).
- `chase_camera.gd`: camera styles and the end orbit.
- `audio.gd` (`RideAudio`: wind, surf, gulls) and `music.gd` (`RideMusic`: seeded music).

**Screens**

- `title.gd` with `title_world.gd` (its small looping backdrop); `options_menu.gd`; `game_settings.gd` (saved
  options and ride choices).
- `hud.gd`: pause menu, loading bar, finish card, touch buttons, debug text. `ui.gd` is the shared menu
  style and `glyph.gd` the icons.
- `speed_dial_3d.gd` is the dial in use; `speed_dial.gd` is the old flat one, kept as an option.

**Models**: `prop_set.gd` lists every slot for your own; `placeholders.gd` builds the default ones.

## `shaders/`

- `toon_light.gdshaderinc`: shared lighting, included by `terrain`, `road`, `foliage`, `toon` and `hair_ripple`.
- `water`, `sky`, `cloud`, `bird`, `speed_blur` stand alone. `hair_ripple` is only for your own rider model.
- Global shader values are declared in `project.godot`: `rider_wind` (set in `rider.gd`), `tunnel_dark`
  (`main.gd`), `night_lights` and `sun_direction` (`daylight.gd`).

## `addons/noise_terrain/`

Only the two settings files from [NoisyTerrain](https://github.com/JyveAFK/NoisyTerrain), used by `land.gd`.
The copy is older than the original (it lacks the `tree_moisture()` and `ground_extra()` hooks, which this
game does not need). Make changes there first.

## `tools/`

- `map.gd`: top-down height map of a seed's run, no display needed.
- `music_clip.tscn` with `music_clip.gd`: plays a seed's music for recording.

There are no automatic tests: `main.tscn` with `--autoplay`, `--tour` or `--shots` does the checking (see
"Testing" in the README).

## Reusing parts elsewhere

- **Building and tree models:** `placeholders.gd` stands alone. TerrainTunnel holds a renamed copy.
- **Music:** `music.gd` needs `GameSettings` (its instrument choice) and a Music audio bus. SolarPunkGlider has an
  adapted copy, along with the birds, icons, menu style and settings layout.
- Class names here are plain (`Road`, `Terrain`, `Town`, `Ui`), so rename them when copying.

## Where to start for common jobs

- **Bends, hairpins, steepness, tunnels:** `course.gd`; check with `tools/map.gd`.
- **Hills and mountains:** `land.gd`. **Cuttings and embankments:** `world_field.gd`.
- **Road look, rails, tunnel portals:** `road.gd` and `road.gdshader`.
- **How the board feels:** the exports on `rider.gd`.
- **Trees, rocks, cottages:** `scenery.gd`. **Town, end square:** `town.gd`.
- **Your own models:** `prop_set.gd`.
- **Colours and time of day:** `daylight.gd`, and `_make_materials()` in `main.gd`.
- **A new option:** `game_settings.gd`, then `options_menu.gd` or `title.gd`.
- **Loading time:** `_build()` in `main.gd`, which prints how long each stage took.
