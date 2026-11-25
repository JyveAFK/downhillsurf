# Downhill Surf (prototype)

A slow, dreamy longboard ride down twisting mountain roads to a seaside town, in a bright
anime style. Built in Godot 4.5 with GDScript and shaders only; there are no imported
assets (every model, the clouds, the wind and the chimes are made at start-up).

Open the project in Godot 4.5 and press Play (`game/main.tscn`).

![Six points along seed 2026: rock pass, tunnel, hillside with guardrail, inlet with cottages, tunnel portal, rolling into town](docs/screenshots.jpg)

| Control | Keyboard / pad | Touch |
| --- | --- | --- |
| Lean | A / D, arrow keys, left stick | hold the left or right third of the screen |
| Brake | S, Down, Space, pad A / right trigger | hold the lower middle, or both sides |
| Push off (slow) / tuck (fast) | W, Up, pad X | hold the upper middle |
| Camera style for hairpins: close / wide | C | |
| Restart / new seed | R / N | |
| Mute / speed blur / info | M / B / F3 | |
| Menu | Esc | |

Letting go of the controls still rides the road: the rider leans into bends by themselves
(`assist` on `Rider`), and eases off a little before hairpins. A hands-off run takes about
five minutes on the Towering and Steep mountains, and about sixteen on the Long one.

Speed has a soft top (`top_speed_kmh` on the Main node, 70 to start with): the air drags
much harder as you near it, so you ease into it rather than hit a wall. Tucking runs a
little past it.

## The mountain

`mountain` on the Main node (or Mountain on the menu) picks how the run is made taller,
by `mountain_scale` (3):

- **Towering**: the usual length of road, starting a bit higher, on the shoulder of a big
  peak (3x the old start height) that rises beside the first part of the ride.
- **Long**: starts 3x higher, with a road 3x longer at about the same steepness.
- **Steep**: starts 3x higher on the usual length of road. Hairpins on this one need real
  braking.

Trees thin out to open meadows high up, and cottages on steep ground stand on stone bases.

## The end

The ride ends as you roll into the village. A card fades in with the ride's stats (time,
top speed, distance and drop, how often you stepped off, mountain and seed) and *Ride
again* / *New seed*, while you coast on along the seafront road (`Course.along`, built from
the town's promenade) until you roll to a stop. The sea there is bright blue with a sun
path, turquoise shallows and foam lines rolling in to break on the beach (`SeaCoast` makes
a small shore-distance texture for the shader), with a gentle surf sound as you come near.
The road's edges slope down into the ground (`Road.VERGE_WIDTH`, `VERGE_DROP`), so no gap
shows under it.

W does one thing depending on speed: when slow or stopped it pushes (a kick of the foot,
then the foot comes back); when rolling it tucks down for less drag and more speed.

The white edge line is not a wall. Go wide (or take a hairpin too fast) and the board runs
onto the grass, which drags it down, harder the further out you go. Keep going out and you
roll to a stop, step off and stand, then sit, to enjoy the view: A / D or a drag looks
around (it starts looking back up the road). W hops back on and pushes off. Guardrails and
tunnel walls still stop you.

## Hairpins

Each seed picks its own plan: a single hairpin or two, several spread out, or stacks of
three to six switchbacks down one face of a hill, placed where the land suits. Tunnels,
rock passes and crests keep clear of them. The town shows briefly as you swing round a
hairpin, then is lost again; trees along the face hide the leg of road below you until you
turn the corner.

## The run is a seed

Everything comes from the seed on the menu: the road's bends, rises and dips, tunnels,
rock passes, the land, every tree, rock and cottage, and the clouds. The same seed is
always the same ride; change it for a different one.

## The town that never gets closer

The town and its hills are one piece (`game/town.gd`). Its true place is where the road
ends, but for most of the ride it is pushed further out along the coast, held at about the
distance it had at the start (`hold_distance`). It only moves while you cannot see it:
behind a crest, a cutting, rocks, out of view on a bend, or while you are in a tunnel. It
checks this ten times a second by marching sight lines from the camera to points on the
town's roofs and hills over the ground heights. From about 60% of the run the hold eases
off, and by about 86% the town is back in its true place for good, so the last stretch
really does roll down into town.

Press F3 while riding to see it: how far the town is from its true place, whether it is
hidden, and how often it has moved.

## How the world is made

| File | What it does |
| --- | --- |
| `game/course.gd` | The road from the seed: bends (a smooth curvature profile) and hairpins (radius 13 to 18 m), the descent (steeper at first, gentler later, so from high up you see over the lower land), crests, tunnels, rock passes. |
| `game/land.gd` | The land before the road is cut in. Hills come from NoiseTerrain's height recipe (below). |
| `game/world_field.gd` | A 4 m height grid around the road with the road carved in: flat road and shoulders, cuttings into hills on the uphill side, embankments and drops on the downhill side, and a hill over each tunnel. Built on worker threads. |
| `game/terrain.gd` | Ground meshes: 4 m triangles near the road, 16 m further out, 64 m to the horizon, with skirts between levels. |
| `game/road.gd` | Road surface and markings, tunnels (tube, lamps, portals), guardrails wherever the ground drops away beside the road. |
| `game/scenery.gd` | Trees, bushes, grass, flowers, rocks (in cuttings, at rock passes, on the hills) and cottages, all upright. |
| `game/town.gd` | The seaside town, its hills, pier, boats and lighthouse, and the moving trick. |
| `game/rider.gd`, `game/chase_camera.gd` | The rider and board, the ride (gravity, drag, brake, lean), and the low chase camera. |
| `game/clouds.gd`, `shaders/cloud.gdshader` | Fluffy cumulus: clusters of puffs with a flat base, painted in soft bands. |
| `game/audio.gd` | Wind rush that rises with speed, and slow pentatonic chimes with reverb. |
| `shaders/` | Toon lighting shared by everything (`toon_light.gdshaderinc`), ground, road, water, foliage, sky, speed blur. |

### About NoiseTerrain

`addons/noise_terrain/noise_terrain_settings.gd` is copied unchanged from
[NoisyTerrain](https://github.com/JyveAFK/NoisyTerrain). It supplies the hills (its biome,
detail and ridged noise), with its lakes and dunes switched off. The land is not tilted:
`Land` lays those hills on a slope that follows the road down to the sea, adds a side tilt
(so the road runs along hillsides with a wall on one side and a drop on the other), then
the road is carved in, and trees and houses stand upright on top.

NoisyTerrain's streaming node (`NoiseTerrain`, endless quadtree cells for flying) is not
used: a ride is a fixed few kilometres, so the whole world is built once at the start
(about 2 to 3 seconds), which is also what lets the road be carved in.

### About PaintedClouds

[PaintedClouds](https://github.com/JyveAFK/paintedclouds) makes far richer clouds, but it
raymarches in a compositor effect, which needs Forward+ / Vulkan and rules out web and
most phones. The clouds here are cheap meshes that work on every renderer. PaintedClouds
could be added later as a desktop-only option.

## Your own models

Make a `PropSet` resource (in the FileSystem dock: New Resource, PropSet), drop meshes into
its lists (conifers, broadleaf trees, bushes, grass, flowers, rocks, cottages, town
houses), and set it as `props` on the Main node. Empty lists keep the built-in
placeholders. Trees, bushes, grass and rocks should be about 1 unit tall with their base at
the origin; cottages and town houses are used at real size, front facing +Z. The PropSet
also has tree and grass density sliders.

Tunnel portals are placeholder concrete for now. The tube runs `Road.PORTAL_OUT` metres
out past each end of the hill, and the portal stands there; a model of your own could
replace the portal boxes later (not wired up yet).

## Look and feel settings

- Sky, ambient light, fog, glow and colour: the `WorldEnvironment` node in `game/main.tscn`.
- Sun height and direction: `sun_elevation`, `sun_azimuth` on Main. The sun's colour and
  shadows: the `Sun` node.
- Ground, road, water and cloud colours: shader parameters (see `_make_materials()` in
  `game/main.gd`, or the uniforms at the top of each shader).
- Ride feel: `Rider` (assist, speeds, drag, brake, lean). Camera: `ChaseCamera`.
- Town trick: `hold_distance`, `release_start`, `release_end`, `hidden_delay`, `creep` on `Town`.
- Length of the ride: `length` in `game/course.gd`.

## Desktop, web and phones

Made on Forward+ (desktop). Everything also runs on the Compatibility renderer used for
web and many phones (`godot --rendering-method gl_compatibility --path .`), with no
features removed: no compute shaders, compositor effects or 3D textures. When a web build
has no threads, the world is built on the main thread a few milliseconds per frame instead
(a slower loading bar, same world). For phones and the web, lower `grass_density` and
`tree_density` on a PropSet if needed. No export presets are included yet.

## Testing

Command-line options (after `--`): `--seed=N`, `--autoplay` (ride hands-off with no menu),
`--fast=K` (K times speed), `--quit-on-finish`, `--tour=0.1,0.5,0.9` with `--shots=DIR`
(save stills at those points of the run and quit), `--wide` (start with the wide camera),
`--offroad=0.3` (autoplay steers off onto the grass at 30% of the run, to test stepping off
and hopping back on), `--mountain=towering|long|steep`. A tour point can be written
`0.5@120` to look round from there as if stepped off (degrees). A run prints where its
hairpins and tunnels fall.

```sh
# A whole ride, headless, at 30x speed: prints the ride time and how often the town moved.
godot --headless --path . -- --autoplay --fast=30 --quit-on-finish --seed=7

# Top-down map of a seed's layout.
godot --headless --path . -s tools/map.gd -- --seed=7 --out=/tmp/map.png
```

## Not done yet

- Placeholder art only: the rider is made of capsules and boxes, and has no animation
  beyond lean, crouch, arm sway and hair.
- The coast is a fairly straight line away from the town's bay.
- Hands-off rides on the Steep mountain run wide in some hairpins and step off.
- The town is often small and hazy in the distance; its houses mostly show near the end.
- No export presets, no settings menu, no music beyond the chimes.
