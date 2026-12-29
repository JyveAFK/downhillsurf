# Downhill Surf code map

Where things are, so you can go straight to the right script. What everything does, how to tune it
and how to add your own models is in [README.md](README.md).

## How it fits together

- The game opens on `game/title.tscn`. The choices go into `GameSettings` (an autoload), then
  `game/main.tscn` rides them.
- `game/main.gd` builds the whole run once from the seed, in this order: `Course` (the road's line),
  `Land` (natural hills), `WorldField` (a height grid with the road cut in), then the ground, road,
  scenery, town, lamps, island, sea and clouds. After that it runs the ride each frame.
- Most builders take the `Course` and `WorldField` and ask them where the road and ground are.
- A `PropSet` on Main swaps the built-in models (`Placeholders`) for your own.

## Building the run (`game/`)

| File | What it does | Connects to |
| --- | --- | --- |
| `main.gd`, `main.tscn` | Builds the run, materials, states, input, test options | Everything |
| `course.gd` | The road from the seed: bends, hairpins, tunnels, slope, ice | Read by nearly everything |
| `land.gd` | The hills before the road is cut in | `addons/noise_terrain/`, Course |
| `world_field.gd` | The height grid with the road cut in | Course, Land |
| `terrain.gd` | Ground meshes | WorldField, Land |
| `road.gd` | Road surface, tunnels, rails, finish arch | Course, WorldField |
| `scenery.gd` | Trees, grass, rocks, cottages | Course, WorldField, Land, Road |
| `tree_field.gd` | Draws the hill trees Scenery placed: full models, or baked imposters further off | Scenery, `addons/noise_terrain/impostor/`, `shaders/tree_imposter*` |
| `town.gd` | The town, the end square, and the trick that keeps it far away | Course, WorldField, `ending_boat.gd` |
| `street_lights.gd`, `bay_island.gd`, `ending_boat.gd`, `birds.gd`, `clouds.gd` | One thing each, as named | Made by Main; the boat by Town |
| `sea_coast.gd` | Shore distances for the sea shader | Land |
| `daylight.gd` | Sun, sky, fog and sea for each time of day | Main, the title |
| `placeholders.gd`, `prop_set.gd` | Built-in models; slots for your own | The builders above |
| `prop_models.gd`, `prop_model_holder.gd` | Fill the PropSet with your own models from the Models dock, by id (ids listed in `model_placeholders.cfg`) | Main, the title |
| `parallel.gd` | Runs building jobs on threads, and copies an object for one job to use alone (`Land.thread_copy()`) | WorldField, Terrain, SeaCoast, Land |

## The ride, sound and screens (`game/`)

| File | What it does |
| --- | --- |
| `rider.gd` | The ride along the road: speed, lean, drift, off the road, the ending |
| `chase_camera.gd` | Camera styles and the end orbit |
| `rider_model.gd`, `board.gd` (each with a `.tscn`) | The look of the rider and longboard |
| `rigged_rider.gd` | Poses your own rigged character from code, when it has none of the animations `rider_model.gd` knows |
| `offroad_spray.gd` | Grass, dust and ice spray |
| `audio.gd`, `music.gd` | Wind, wheels, surf and gulls; the seeded music |
| `title.gd`, `title_world.gd` | The title menu and the small world behind it |
| `hud.gd` | Loading, pause, finish card, touch controls, speed dial |
| `game_settings.gd`, `options_menu.gd` | Choices, saved options and controls; the options card |
| `ui.gd`, `glyph.gd` | Shared card style; drawn icons |
| `quality.gd` | The Quality autoload: automatic quality (its steps are `LADDER`), and the web build's settings, read from the Web Build group on Main |
| `warm_up.gd` | Draws every material once behind the loading bar on the web's renderer |
| `blob_shadow.gd` | The soft shadow under the rider when the sun casts none |
| `speed_dial_3d.gd`, `speed_dial.gd` | The dial in use; the older flat one, still usable through a PropSet |

## Riding with friends (`game/share/`)

Through a [NoisyServer](https://github.com/JyveAFK/NoisyServer), which only passes messages on.

| File | What it does | Connects to |
| --- | --- | --- |
| `friends.gd` | The Friends autoload: opening, joining and leaving a ride, who is how far, the start, and the clocks compared | Main, the title, the files below |
| `friend_rider.gd` | One friend on the road: a `Rider` that runs the same riding rules between messages; packs and reads those messages | `rider.gd`, Course, Town |
| `friend_riders.gd` | Makes and removes the friends in the world | Made by Main |
| `friends_card.gd` | The Friends card: name, server, share code | The title |
| `waiting_card.gd` | Who is ready at the top, and the countdown | Main |
| `server_settings.gd` | The type of `server_settings.tres` (in the root), which holds the server's address | Friends |
| `noisy_server.gd`, `live_room.gd` | Copied unchanged from NoisyServer's `godot/`, so fix things there | Friends |

## The rest

- `shaders/`: named by what they draw. `toon_light.gdshaderinc` is the shared lighting. Colours go through `source_light()` and `scene_colour()` (`addons/noise_terrain/shaders/colour.gdshaderinc`), so that the web shows them as the desktop does.
- `addons/noise_terrain/`: NoisyTerrain's height recipe, its `shaders/colour.gdshaderinc`, and its tree imposter baker (`impostor/`), copied unchanged but for a later NoisyTerrain fix: `impostor_mips.gdshader`, used by the baker, makes the smaller copies of the pictures.
- `addons/model_override/`: swaps placeholders for your own models by id (the Models dock), copied
  unchanged from JyveAFK/ModelOverride, so fix things there.
- `tools/`: `map.gd` draws a seed from above; `music_clip.gd` (with its scene) plays a seed's music;
  `rider_poses.gd` (with its scene) shows every pose of the rider side by side;
  `friends_check.gd` (with its scene) rides with friends on a real server and measures how well they are placed.

## Using parts in another project

[SnowTime](https://github.com/JyveAFK/SnowTime) began from the menus, models, camera, sound and
toon shaders here, and has since changed its copies. To reuse parts:

- **Menus:** `ui.gd`, `options_menu.gd` and `game_settings.gd`, with `game_settings.gd` as the
  `GameSettings` autoload (it asks the `Quality` autoload, `quality.gd`, for its defaults) and the lean, brake and push actions in the input map.
- **Rider and board models:** both scripts and scenes, `rigged_rider.gd`, `shaders/toon.gdshader` and
  `toon_light.gdshaderinc`, the colour helper it includes, and the `[shader_globals]` from `project.godot`.
- **Ride and camera:** `rider.gd` needs Course, Road and WorldField (it follows a road).
  `chase_camera.gd` needs Rider and WorldField.

## Where to start for common jobs

- **Ride feel:** exports on `rider.gd`; top speed is on Main. Friends' games run the same rules, so raise `Friends.VERSION` with any change.
- **Bends, hairpins, tunnels, length:** `course.gd`. Check with `tools/map.gd`.
- **Ground near the road:** `world_field.gd`. **Hills further out:** `land.gd`.
- **Colours and time of day:** `daylight.gd`; materials in `_make_materials()` in `main.gd`.
- **A rigged character's poses:** the functions named after them in `rigged_rider.gd`; look with
  `tools/rider_poses.tscn`.
- **The ending:** `town.gd` (the place), `rider.gd` (stopping), `chase_camera.gd` (the orbit),
  `hud.gd` (the card).
- **A new model slot:** `prop_set.gd`, then its id in `prop_models.gd` and `model_placeholders.cfg`.
- **Speed, sharpness, the web build:** `quality.gd`, and the Web Build and Automatic Quality groups on Main.
- **Distant trees:** `tree_field.gd` (`SWAP` is where imposters take over) and `shaders/tree_imposter.gdshaderinc`.
- **A new option:** `game_settings.gd`, then `options_menu.gd`; for a title choice, `title.gd` and
  `main.gd`.
