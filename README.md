# Downhill Surf (prototype)

A slow, dreamy longboard ride down twisting mountain roads to a seaside town, in a bright
anime style. Built in Godot 4.8 with GDScript and shaders only; there are no imported
assets (every model, the clouds, the wind, the surf and the music are made at start-up).

Open the project in Godot 4.8 and press Play. The boot splash (`LuvDGodot.png`) shows while
the title screen (`game/title.tscn`) loads; there you pick the seed, the mountain, the path
and the time of day, and Ride. Behind the menu the rider rolls very slowly along a looping
ridge road at the top of a mountain while the camera circles round them
(`game/title_world.gd`, a small world of its own so the title loads fast). It follows the
time of day and path you pick, live. Its roll speed, orbit time and distance are exports
on the `TitleWorld` node. Options sets the volumes (master, music, wind, surf), the
controls (keys and pad), the camera, speed blur, detail and fullscreen; they are saved to
`user://settings.cfg`. Running `game/main.tscn` on its own (F6) rides the last choices, or
the ones on the Main node with `override_choices` ticked. New players start with the Tight
camera, speed blur off and the medium road; settings saved by an older version take those
once (`SETTINGS_VERSION` in `game/game_settings.gd`), then keep your changes.

Nothing on screen during a ride is written in words, so there is nothing to translate
there: the controls are listed on the title screen, the speed is a dial, the finish card is
icons and numbers, and the touch buttons are arrows. Running off the road is felt rather
than read: the board and view judder, grass and dust spray from the back wheels
(`game/offroad_spray.gd`, drawn out of sight on the title screen first so its shader is
compiled before the ride), the rolling sound turns to a crunch, and the dial's needle
jitters (`rough` on `Rider`). Stepping off and back on is left for you to find.

**Demo loop.** Left alone for a minute on the title screen, a ride starts that rides itself
(`GameSettings.demo`); touch any control and it is yours. Left alone for a minute stopped at
the end of a ride, the next one starts the same way, with the seed one higher and the next
time of day (Morning, Afternoon, Sunset ride, Magic hour, Night, round again;
`GameSettings.TIME_CYCLE`, `IDLE_SECONDS`). So the game loops on its own, like a demo.

![Six points along seed 2026: rock pass, tunnel, hillside with guardrail, inlet with cottages, tunnel portal, rolling into town](docs/screenshots.jpg)

| Control | Keyboard / pad | Touch |
| --- | --- | --- |
| Lean | A / D, arrow keys, left stick (how far you push it) | hold the left or right half of the screen: further out leans harder (or tilt the phone) |
| Brake | S, Down, Space, pad A / right trigger | down arrow, bottom left |
| Push off (slow) / tuck (fast) | W, Up, pad X | up arrow, bottom right |
| Camera: tight / close / wide in hairpins / very close | C, pad Y | camera button, top middle |
| Menu | Esc, pad Start | pause button, top middle |
| Restart / new seed | R / N | |
| Mute / speed blur / info / tree imposters | M / B / F3 / F4 | |
| Menu (resume, restart, new seed, options, title) | Esc, pad Start | II |

Every control except R, N, M, B, F3 and F4 can be changed in Options.

The touch controls are drawn only when they are wanted: Options, Touch controls is *Auto*
(shown on a touch screen, including a phone's web browser), *Always on* or *Off*, so the
desktop game never sees them. *Tilt the phone to steer* (off to start with) adds the
phone's tilt to the lean. Leaning by touch is graded: a finger just off the middle of the
screen leans a little (`TOUCH_LEAN_MIN` on `Hud`), one out towards the edge leans fully
(`TOUCH_LEAN_FULL`), and you can slide it sideways as you go; three chevrons on each side
light up as far as you lean. A pad's stick is graded too, on a soft curve so small pushes
make small corrections (`stick_response` on Main); keys still lean fully. They are plain multi-touch input drawn by `game/hud.gd`, so they
work the same in a web build.

Letting go of the controls still rides the road: the rider leans into bends by themselves
(`assist` on `Rider`), and eases off a little before hairpins. A hands-off run takes about
five minutes on the Towering and Steep mountains, and about sixteen on the Long one.

Speed has a soft top (`top_speed_kmh` on the Main node, 70 to start with): the air drags
much harder as you near it, so you ease into it rather than hit a wall. Tucking runs a
little past it. Flowing roads raise it to 90 km/h and Long runs to 120 (see Bends; the drag
eases off to match, `GameSettings.BENDS_TOP_KMH`). The speed shows as a dial in the top left: no
numbers, just ticks from 0 to 100 km/h and a needle, which runs on past the end of the
scale on the fast roads (`SpeedDial3D.OVERRUN`). It is a small 3D object
(`game/speed_dial_3d.tscn`), lit by the same sun and sky light as the world, and it turns
with your view so the light moves across it as you ride round bends.

Braking also lets you turn tighter: the board digs its edges in, leans further and grips
better the harder you brake (`brake_carve_lean`, `brake_carve_steer` on `Rider`), so you can
scrub speed and carve round a sharp hairpin without running wide.

**Drifting.** Hold Ctrl (pad LB or RB, or the round skid button above the brake arrow on a
touch screen) and the board breaks loose: it turns into the bend as it slides, grips less,
and lets you lean a little deeper, so a careful lean holds a gentle slide round the corner.
On a dry road it is only a little slide that scrubs some speed; on ice it slides much
further and keeps its speed. Let go and it grips again. A white spray flies from the wheels
and a soft hiss rises with it. The feel is set on `Rider`: `drift_slip_dry` / `_ice` (how far
the board turns), `drift_grip_dry` / `_ice` (grip kept), `drift_scrub_dry` / `_ice`.

## Weather and ice

Weather on the title screen: **Clear** (to start with) has ice only high up, in patches
above the snow line (1,400 m, so on the Alpine mountain); **Frosty** brings the snow line
down to 800 m and lays icy patches anywhere along the road; **Icy** brings snow down to 420 m
and ices most of the road. Ice shows as a glassy blue-grey sheen with frost streaks on the
road (`ice_tex` in `shaders/road.gdshader`, from `Course.plan_ice`), the hills turn white
above the snow line (`snow_line` in `shaders/terrain.gdshader`), and in frosty and icy weather
snow drifts down round you and the sky goes paler and hazier. Ice only changes how the board
handles when you drift: without the drift key it grips as normal. None in the tunnels or on
the last straight into the village. Snow lines are `snow_lines` on Main. Whatever the
weather, the falling snow thins out as the road comes down to the last 200 m or so above the
sea and stops by the shore.

## The mountain

`mountain` on the Main node (or Mountain on the menu) picks how the run is made taller,
by `mountain_scale` (3):

- **Towering**: the usual length of road, starting a bit higher, on the shoulder of a big
  peak (3x the old start height) that rises beside the first part of the ride.
- **Long**: starts 3x higher, with a road 3x longer at about the same steepness.
- **Steep**: starts 3x higher on the usual length of road. Hairpins on this one need real
  braking.
- **Alpine**: a massive mountain, twice as high as Long (about 2,600 m) on a road twice as
  long (21.6 km), snowy up top with icy patches on the high road. It takes longer to build
  (about 11 s on a desktop) and a long while to ride.

## Bends

Bends on the title screen (`bends` on Main, `Course.bends`): **Twisty** is the classic road
(the same seeds give the same roads as before); **Flowing** has fewer, wider bends and at
most one hairpin; **Long runs** has long, gently curving stretches with no hairpins, for
fast rides. The town has fewer places to hide on long runs, so it shows more often.

Trees thin out to open meadows high up, and cottages on steep ground stand on stone bases.

## The end

The ride is done as you pass through the finish arch at the start of the last straight
(`Course.finish_s()`). The straight keeps a gentle 3.5% slope (`Course.FINAL_GRADE`), so you
roll on into the village at 20 to 30 km/h. A card fades in with the ride's stats as icons and numbers
(time, top speed, distance, drop, how often you stepped off, seed; `game/glyph.gd` draws
the icons) and three icon buttons (ride again, new seed, title screen), then after a few
seconds tucks itself into the top right corner at about three quarters size
(`finish_card_tucked` on the HUD), still big enough to tap. From the arch on, the path steers for you: W still pushes and S still brakes (no
tuck), and you roll down the straight and along the seafront road (`Course.along`, built
from the town's promenade), braking gently (`stop_decel` on `Rider`) to a stop in the middle
of the end square. The camera comes in close and slowly circles the rider's head
(`end_orbit_seconds` on `ChaseCamera`; how close is the *End camera* slider in Options, all
the way in to head and shoulders, with the background softly blurred unless *Depth blur at
the end* is off), so
the seaside, the town and the mountains you came down all swing past; drag (or A / D) to
turn it, and drag up to rise for a wider view, then let go and it settles back into the slow
circle. When you stop, the rider steps off and waves, and that's the end: no hopping back on,
just look around (or use the card: *Ride again*, *New seed*, *Title screen*). The music
settles home on its key's own chord.

The end square (`Town.SQUARE_Z`, `SQUARE_HALF`, `SQUARE_DEPTH`) is an open, paved space on
the land side of the seafront with benches facing the sea and a lamp at each corner. Nothing
tall stands on the sea side, and the village's buildings keep well back from it and from the
whole seafront road (`setback` on `Town`, measured from each building's whole footprint).
The ending landmark frames the back corner of the square: PropSet `ending_landmark`, or a
clock tower whose faces glow at night. Its clocks keep two times. The faces towards the sea
and onward along the road show the time of day (about 9:00 for Morning, 2:30 for Afternoon,
from a quarter to five to twenty to eight across a Sunset ride, 7:35 at Magic hour, quarter
past ten at Night, running on through the ride; `Daylight.clock_hours`). The faces towards
where you stop and inland are a stopwatch in pale blue, with a red sweep hand: how long your
ride took, minutes and seconds. Both stop when you reach the finish. In a landmark scene of
your own, name the hands `HourHand`, `MinuteHand` (time of day) and `RideMinuteHand`,
`RideSecondHand` (the ride), with any suffix for more faces (`HourHand2`...): each is
turned about its own Z axis, clockwise as seen from its +Z side, from pointing up (+Y,
twelve o'clock) as it stands in the scene.

Not every seed has a village. About one in three (`Town.seed_has_village`, its own draw so the
rest of the seed's road is unchanged) just comes down to the sea: the hills and the shore
are there, but no houses, pier or lighthouse, and the town trick has nothing to do. The road
runs a short way along the shore to a small paved stop with two benches facing the sea, two
lamps, the clock, the boat and the island, and ends just past it at a kerb and a row of
bollards. The ending plays out the same way. `--village=yes|no` on the command line
overrides the seed for testing. Out on the water in front of it a boat bobs at its
mooring: PropSet `ending_boat`, or `game/ending_boat.tscn` (put your model and particles
under its `Float` node, which bobs and rocks). Further out, a big green island sits in the
bay (`game/bay_island.gd`): it stays in its true place the whole ride, so you glimpse it
from the mountain, and the end camera frames it across the water. PropSet `bay_island`
replaces it, and `island_scene` stands on it (a lighthouse of your own, say). The sea there is bright blue with a sun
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

## Birds

Every minute or two (from the seed) a small flock crosses the sky over the road ahead: dark
birds high up in the mountains, white gulls near the coast (`game/birds.gd`,
`shaders/bird.gdshader`). Down by the sea a gull calls now and then.

## The path

Path on the title screen picks the width; the same seed gives the same route.

- **Wide road**: two lanes, a dashed centre line and edge lines, metal guardrails.
- **Medium road**: a single lane with edge lines only.
- **Thin path**: a pale gravel path about 2.5 m wide with wheel ruts and no lines, and
  wooden rails. Tunnels are smaller to match.

The hands-off assist leans more fully into bends on the narrower paths.

## Time of day

Morning, Afternoon (the original look), Magic hour, Moonlit night (moon, stars, lamps and
lit windows), and Sunset ride, which drifts from afternoon to magic hour as you ride down
(`game/daylight.gd` holds the colours of each). Street lamps stand now and then along the
road, more often by the cottages and on the way into the village, and all along the
seafront (on low stone plinths on the sea side, where the beach drops away); they glow at magic hour and at night, and the six nearest you cast real light.

## Music

`game/music.gd`: calm and quiet. Mostly soft sustained chords that move smoothly from one to
the next, a low note at the start of each, and now and then a short phrase of three to
five notes walking along the scale and coming to rest on a note of the chord. Phrases come
in pairs, question and answer (the answer repeats the question's shape and lands lower),
with a few bars' breath between. A single soft bell rings when the bay first opens up.

The seed picks the key, the mode (major or minor pentatonic, major, dorian or aeolian), the
tempo (50 to 62 bpm) and the chord progression, so each seed has its own tune; the pause
menu and F3 show which. Phrases come a little more often with speed and with the view; it
goes hushed and muffled in tunnels, and resolves when you reach the village. The levels are
`lead_db`, `bass_db`, `pad_db` and `bell_db`, and `phrase_chance` sets how often a phrase
starts.

The seed also picks the style: the lead instrument (felt piano, electric piano, soft
marimba, breathy flute or music box, all synthesised in code), whether the chords change
every two bars or every three, how often phrases come and how high they sit. Options,
*Instrument*, is *By seed* to start with; pick one there to keep it for every seed. To hear one away from the game,
`tools/music_clip.tscn` plays a seed's tune with it (see the top of `tools/music_clip.gd`
for recording it to a .wav).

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

Each launch starts on a fresh seed, the date and time as MMDDHHmm (`GameSettings.launch_seed`;
11271751 is 17:51 on 27 November), and every time you come back to the title screen it moves
on by one, as do *New seed* and the demo loop, so it is always changing. To ride the same
seed again, take one off it on the title screen.

## The town that never gets closer

The town and its hills are one piece (`game/town.gd`). Its true place is where the road
ends, but for most of the ride it is pushed further out along the coast, held at about the
distance it had at the start (`hold_distance`; up to `hold_most` on the longer roads, as
further off the haze would hide it). It only moves while you cannot see it:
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
| `game/road.gd` | Road surface and markings for each path width, tunnels (tube, lamps, portals), railings wherever the ground drops away beside the road, and the finish arch. |
| `game/street_lights.gd` | Street lamps along the road and the seafront, switched on at magic hour and at night. |
| `game/daylight.gd` | Time of day: sun or moon, sky, clouds, sea, fog and ambient light. |
| `game/scenery.gd` | Trees, bushes, grass, flowers, rocks (in cuttings, at rock passes, on the hills) and cottages, all upright. |
| `game/town.gd` | The seaside town, its hills, pier, boats and lighthouse, and the moving trick. |
| `game/rider.gd`, `game/chase_camera.gd` | The ride (gravity, drag, brake, lean) and the chase camera (three styles; it moves with the rider before smoothing, so it never falls behind at speed). |
| `game/rider_model.gd`, `game/board.gd` | The rider and the board, each in its own scene (`rider_model.tscn`, `board.tscn`). |
| `game/rigged_rider.gd` | Poses a rigged character of yours that has no animations. |
| `game/title.gd`, `game/options_menu.gd`, `game/game_settings.gd` | Title screen, options, and the saved settings (the `GameSettings` autoload). |
| `game/clouds.gd`, `shaders/cloud.gdshader` | Fluffy cumulus: clusters of puffs with a flat base, painted in soft bands. |
| `game/audio.gd`, `game/music.gd` | Wind rush that rises with speed, surf near the sea, and the seeded music. |
| `shaders/` | Toon lighting shared by everything (`toon_light.gdshaderinc`), ground, road, water, foliage, sky, speed blur. |

### Tree imposters

Options, *Distant trees as imposters* (or F4 while riding; off to start with) draws the hill trees
beyond 150 m as flat cards of four triangles instead of full models (`game/tree_field.gd`). Each card
shows the tree from the nearest of 64 baked views, with its normals, so the anime light, dusk and
moonlight fall on it as on the model. F3 shows the triangles drawn, to compare. *Forest* in Options
doubles the number of trees from the next ride.

- The cards are baked from the tree models as the ride loads, which takes a few seconds the first
  time. Your own tree models work too, and keep their own materials' look (with standard light).
- Trees nearer than 150 m are always models, as are bushes and the trees in the town and on the
  island. Imposters cast no shadows: the sun's shadows end before they start.
- The baker (`addons/noise_terrain/impostor/`) is NoisyTerrain's, with a later fix of its own added: smaller copies of
  the pictures average light (`impostor_mips.gdshader`), so far trees have no dark rims. The shader that
  draws the cards is the game's own, `shaders/tree_imposter.gdshaderinc`.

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

Make a `PropSet` resource (in the FileSystem dock: New Resource, PropSet), fill in what you
like, and set it as `props` on the Main node. Anything left empty keeps the built-in
placeholder. `game/prop_set.gd` documents every slot; in short:

- **Planted in thousands (meshes only)**: conifers, broadleaf trees, bushes, grass, flowers,
  rocks, about 1 unit tall with their base at the origin (they are scaled when placed; each
  rock is kept clear of the road by how far its mesh reaches out, so none overhang it), plus
  tree and grass density sliders.
- **Buildings (meshes or scenes)**: cottages and town houses, at real size, front facing
  +Z. A scene can carry its own particles, animation and scripts (chimney smoke, a turning
  windmill). Vertex alpha of about 0.5 marks a window that lights up at night.
  `cottage_plinths` (on to start with) stands your cottages on a stone plinth where the
  ground slopes; turn it off if your models carry their own, and each stands at the lowest
  corner of the ground under it and digs into the slope.
- **Tunnel gateways (scenes)**: `tunnel_portal_small` / `_medium` / `_large`, see below.
- **Along the road**: `end_structure` (the finish: origin on the middle of the road, road
  along -Z), `street_light` (origin at its foot, road on its +X side; a node named `Glow`
  is shown when the lamps are on, and its lights are switched on near you), `rail_section`
  (a mesh about 2 m long from z = 0 to z = -2, +X towards the drop, bent to follow each
  curve) and `rail_post` (placed every `rail_post_spacing` metres).
- **The ending**: `ending_landmark`, a one-off building at the back of the end square
  (origin at its base, front facing +Z towards the road and the sea), and `ending_boat`, a
  boat out on the water in front of it (origin at sea level; duplicate
  `game/ending_boat.tscn` and put your model and any particles under `Float`, which bobs and
  rocks). `bay_island` replaces the island in the bay (origin at sea level in its middle),
  and `island_scene` stands on it (origin at its base, front +Z turned towards the town; on
  the built-in island it goes on the seaward shoulder).
- **Extras**: `special_scenes`, of which `special_count` (30) are dotted beside the road
  each run, picked from the seed.
- **Screen**: `speed_dial`, the speedometer (see *The speed dial* below).
- **Rider and board**: scenes of your own, or edit `game/rider_model.tscn` and
  `game/board.tscn` directly.

### ModelOverride (the Models dock)

The [ModelOverride](https://github.com/JyveAFK/ModelOverride) addon is installed and switched
on (Project Settings, Plugins). It swaps placeholders by id for models kept in `user_models/`,
which git ignores, so your models never go to GitHub. Every model and material slot of
`PropSet` has an id, listed in the Models dock. A model of yours is used first, then the
PropSet's entry, then the built-in placeholder. Drop a file in under its id
(`user_models/scenes/ride/board.glb`), or pick any file for the id in the dock, which can also
scale, move and turn it.

| Ids | Notes |
| --- | --- |
| `ride/rider`, `ride/board`, `ride/speed_dial` | a plain `.glb` is fine: a `Deck`, `Wheel...` or `Needle` node inside still moves, and the rider's animations still play |
| `road/end_structure`, `road/street_light`, `road/rail_section`, `road/rail_post`, `road/tunnel_portal_small` / `_medium` / `_large` | the rails are used as meshes |
| `ending/landmark`, `ending/boat`, `ending/island`, `ending/island_top` | a plain boat bobs by itself |
| `nature/conifer_1` to `_4`, and the same for `broadleaf`, `bush`, `grass`, `flower`, `rock` | planted in thousands, so each model is flattened into one mesh (no animation or particles) |
| `buildings/cottage_1` to `_4`, `buildings/town_house_1` to `_4`, `extras/special_1` to `_4` | fill in as many as you like; one is picked at random for each spot |
| `materials/road`, `concrete`, `tube`, `rail`, `terrain`, `water` | only the dock's Material field is used; the list still says "placeholder" |

Once one model of a numbered set is yours, only yours are used for that set. Sizes and which
way to face are as for the PropSet slots above, not the addon's own README (buildings face +Z).
A scene whose root has the game's own script (`RiderModel`, `Board`, `EndingBoat`,
`SpeedDial3D`) is used exactly as it is, without the dock's extras. The numbers and settings on a
PropSet (densities, `cottage_plinths`, `rail_post_spacing`, `special_count`) stay on the PropSet.
`game/prop_models.gd` does the matching; `model_placeholders.cfg` is the list the dock shows,
and the paths in it only say what makes each placeholder.

**Exporting with your models:** add `user_models/*.cfg` to the export preset's *Filters to
export non-resource files* (Resources tab), or the choices made in the dock are left out of the
build. Models found by file name alone don't need it.

`addons/model_override/` is an unchanged copy, so fix things in that repo. To update it, from
this project's folder (this replaces anything changed in the addon's folder):

```sh
git fetch https://github.com/JyveAFK/ModelOverride main
git restore --source=FETCH_HEAD --staged --worktree addons/model_override
```

### The rider

`game/rider_model.tscn`: add your character under the RiderModel node (the blocky figure
only shows while it has no children of its own). Its origin is at the feet, standing on the
deck, facing -Z.

**A rigged character needs no animations.** With a humanoid skeleton (the bone names of Mixamo,
Unreal, Blender or Godot's own humanoid) it is posed from code by `game/rigged_rider.gd`: it
stands sideways on the deck with the left foot in front, leans, tucks, brakes, pushes, steps off,
sits, and waves at the end. It is measured from its own bones, so it may face any way and be any
size, and the feet stay on the tilting deck. Each pose is a small function there. Look at them
all side by side by running `tools/rider_poses.tscn`.

To keep your character off GitHub, make `user_models/scenes/ride/rider.tscn`: a Node3D with
`rider_model.gd` on it and your model (`.fbx` or `.glb`) as its child. The game finds it by
that name. Put your material in the RiderModel's `material`: it goes on every mesh, so you can
swap the model for another and keep it. (Changing the model's own nodes with Editable Children
works too, but the scene then holds on to the old model's names and bones.) With one mesh and
one material, a ShaderMaterial with `shaders/hair_ripple.gdshader` suits the whole character:
your texture goes in `albedo_texture`. Turn `flip_weight` on until the mesh has the hair
weights painted (see Hair), or all of it sways in the wind.

If most of the character is missing, with thin slivers stretched to the ground between the feet,
its bone weights are lost or not read properly. One FBX did this in Godot 4.8 on a real graphics
card although its weights were fine, and the same model as a `.glb` worked: metres, no more than
4 bones for each vertex (*Limit Total* in Blender's Weights menu) and no animations. So prefer
`.glb`.

**Animations of your own** are used instead as soon as the character has one or more with these
names. They are blended for you (any missing one is skipped):

| Animation | Kind | What it is |
| --- | --- | --- |
| `ride_idle` | loop | standing on the board, knees soft, arms relaxed |
| `lean_left`, `lean_right` | loop | full lean into a bend (blended with `ride_idle` by how far the rider leans) |
| `tuck` | loop | crouched low for speed |
| `brake` | loop | weight back, braking |
| `push` | loop | one push with the back foot, about 0.85 s |
| `stand_idle`, `sit_idle` | loop | stood, then sat, on the grass beside the board |
| `step_off`, `sit_down`, `hop_on` | one-shot | stepping off, sitting down, stepping back on |
| `celebrate` | one-shot | the ride is over and you've stepped off at the seaside: wave, smile, jump for joy (played instead of `step_off` at the end) |

Off the board, the rider node is moved to the spot beside the board and turned to face back
up the road, so animate stand and sit in place. Or drive it all from code: extend
`RiderModel` and override `_pose(delta)` (lean, speed, tuck, brake, push, push_phase, off and
off_time are set every frame).

### The board

`game/board.tscn`: add your meshes under the Board node (origin on the ground under the
middle, nose along -Z, deck top about 0.13 m up). Nodes named `Wheel...` are spun round
their local X axis as you roll (put each wheel's pivot at its centre). Particles, lights and
decals are welcome.

Put the top of the board under a node named `Deck`: only the deck tilts into a lean, up to
`max_deck_tilt` (14°, on the Board node), while the trucks and wheels stay level on the road
and the rider leans fully. The `FootFront` / `FootBack` markers go under `Deck` so the feet
ride with it. A board with no `Deck` node tilts as a whole, as before.

### The speed dial

Duplicate `game/speed_dial_3d.tscn` and add your meshes under its root (the built-in dial
only shows while the root has no children of its own), then set it as `speed_dial` on your
PropSet. The dial is about 1 unit across, centred on the origin, facing +Z (towards you).
Put the needle under a node named `Needle`, with its origin at the pivot and pointing
straight up (+Y): it turns about `needle_axis` from `zero_angle` (130°, bottom left, at
0 km/h) to `full_angle` (-130°, bottom right, at `max_kmh`, 100). The dial's value is
exposed as `value` (0 to 1) and `kmh`, set every frame; `shown` is the smoothed value the
needle is at, and a script extending `SpeedDial3D` can override `_show(v)` to move more
than the needle. It is drawn on render layer 20 by its own little camera (the main camera
leaves that layer out), and `dial_tilt` on the HUD turns it slightly so it catches the
light. A 2D Control scene works too (`game/speed_dial_2d.tscn` is the old flat dial).

### Hair

`shaders/hair_ripple.gdshader` is a toon-lit material for your own hair or ponytail: as you
ride, the strands stream back and ripple gently, and hang loose when you stop. Make a
ShaderMaterial with it and put your hair texture in `albedo_texture`. It needs a root-to-tip
weight: paint vertex colour red from 0 at the root to 1 at the tip (`weight_source` can read
vertex alpha, UV2.y or UV.y instead, and `flip_weight` turns it round). `stream_amount`,
`ripple_amount`, `ripple_speed`, `ripple_length` and `idle_amount` set how much it moves.

The wind comes from the rider: the global shader parameter `rider_wind` (xyz = the way the
wind blows past the rider, w = 0 when stopped to 1 at about 65 km/h), set every frame in
`game/rider.gd`, so anything else can use it too.

### Materials

The `Materials` group on a PropSet replaces the built-in look of the `road_material`
(the road surface), `concrete_material` (tunnel portals and the built-in finish arch), `tube_material`
(tunnel lining), `rail_material` (guardrails), `terrain_material` and `water_material`.
Any Material works (a StandardMaterial3D or your own ShaderMaterial); an empty slot keeps
the built-in one. The built-in materials are set up in `_make_materials()` in
`game/main.gd`. Time-of-day colours are only sent to the built-in road and sea shaders.

Tunnel portals are placeholder concrete for now. The tube runs `Road.PORTAL_OUT` metres
out past each end of the hill, and the portal stands there: a face with short wing walls out
in front, and a solid block running back into the hill above the tube. The hill behind the
face is kept just below the block's top (`WorldField.PORTAL_BLOCK`), and the ground is only
opened right round the face, so no gap shows above or beside the portal.

Your own tunnel gateways go in the PropSet's `tunnel_portal_small`, `tunnel_portal_medium`
and `tunnel_portal_large` (for the Thin path, Medium road and Wide road). Origin at the base
in the middle of the road at the opening, front (+Z) facing out of the tunnel; the same model
stands at both ends. Leave openings of 5.2 x 4.1, 7.4 x 5.3 and 9.8 x 6.6 m (width x height,
top corners cut off at 45 degrees). A size left empty uses the nearest one you gave, scaled
to fit. The game measures your model's bounding box before shaping the land: the hidden
block behind the face takes its width and height, and the hill is kept under its top, so no
ground or gap shows above or beside it. A low kerb covers the opened ground just in front of
each side of the opening.

## Look and feel settings

- Sky, ambient light, fog, glow and colour: the `WorldEnvironment` node in `game/main.tscn`.
- Afternoon sun height and direction: `sun_elevation`, `sun_azimuth` on Main. Every time
  of day's colours: `game/daylight.gd`. Shadows: the `Sun` node.
- Ground, road, water and cloud colours: shader parameters (see `_make_materials()` in
  `game/main.gd`, or the uniforms at the top of each shader).
- Ride feel: `Rider` (assist, speeds, drag, brake, lean). Camera: `ChaseCamera`.
- Town trick: `hold_distance`, `hold_most`, `release_start`, `release_end`, `hidden_delay`, `creep` on `Town`.
- Length of the ride: `length` in `game/course.gd`.

## Riding with friends

Up to eight people ride the same road at the same moment, through a
[NoisyServer](https://github.com/JyveAFK/NoisyServer), on the desktop and in a browser together.

**Setting it up.** The server needs `downhillsurf` in its `Games` setting, and nothing else of
the game. Put its address in `server_settings.tres` (open it in the editor and fill in *Address*)
before exporting; a player can type another one on the card. A game in a browser needs an
`https` address, and the page it is on must be in the server's `AllowedOrigins` (itch.io is there
from the start).

**Riding.** *Friends* on the title screen opens a ride and shows a share code; the others type it
in. The one who opened it (the host) picks the ride, and the others follow by themselves to the
same seed, mountain, bends, path, weather and time of day.

- Everyone waits at the top until all have loaded. A coloured dot for each rider fills in as they
  get there; then the host pushes off and a countdown sets everybody going together.
- Whoever comes later starts just behind the host.
- Riders have their name above them and a shirt in their own colour. They ride through each other.
- When the host picks the next ride, the others follow. A guest who picks the title screen leaves
  the ride; if the host leaves, the others ride on.
- Pausing stops only your own rider, and the others see you stopped. The next ride does not start
  by itself while friends are there.

**How friends are placed.** Each game sends a small note about its rider four times a second: how
far along the road, how far to the side, speed, lean and the controls held. In between, a friend
rides on by the very rules your own rider follows (`FriendRider` is a `Rider`), so they lean into
the bends with the road. When the next note comes, the difference is eased away. The town that
never gets closer is somewhere else for each rider, so a friend already in the village is drawn
in your village.

Raise `Friends.VERSION` whenever the notes or the riding rules in `rider.gd` change: a friend with
another version is told so instead of being shown in the wrong place. A game that runs below about
8 frames a second falls behind the clock, and its rider is then misplaced for the others.

`tools/friends_check.tscn` rides with friends on a real server and prints how far off the guesses
were (see the top of `tools/friends_check.gd`).

## Desktop, web and phones

Made on Forward+ (desktop). Everything also runs on the Compatibility renderer used for
web and many phones (`godot --rendering-method gl_compatibility --path .`), with no
features removed but the sun's real shadows: no compute shaders, compositor effects or 3D textures. When a web build
has no threads, the world is built on the main thread a few milliseconds per frame instead
(a slower loading bar, same world). Detail has a *Phone* preset (fewer trees and
grass, short shadows, no MSAA, glow or speed and depth blur, a nearer far plane); a phone or
mobile browser starts on it the first time, a computer's browser on *Low*. For more, lower `grass_density` and
`tree_density` on a PropSet. No export presets are included yet.

**Automatic quality** (`game/quality.gd`, on unless switched off in Options) holds
`target_fps` (60, on Main) on the desktop and the web alike, speed before looks. When a second
of riding is too slow it steps down, several steps at once when far off: a less sharp 3D
picture (never below `lowest_sharpness`), no smoothed edges, shorter and then no sun shadows,
trees and plants drawn less far, fewer clouds. After 8 seconds of steady frames it tries a
better step, and waits longer each time that turns out too much. If drawing less doesn't help
at all (a browser saving power at 30 fps), it puts the looks back. Sharpness and Smooth edges in
Options stay as the player sets them. F3 shows the step it is on.

**The Web Build group on Main** has what a browser starts with: `web_build` (Auto = only in a
browser, On = here too, to try it in the editor, Off), `web_detail`, `web_start_sharpness`,
`web_smooth_edges` and `web_imposters`. Players from before these settings get them once.

**Colours.** The web's renderer does its sums on screen colours and adds a sun with shadows on
top of the finished picture, which washed everything out. So there the sun casts no real
shadows, a soft one lies under the rider instead (`game/blob_shadow.gd`), and the shaders turn
colours into light and back (`source_light()`, `scene_colour()`). Do the same in shaders of
your own; standard materials need nothing.

**No freezes.** That renderer also makes each shader the first time it is drawn, so every
material is drawn once behind the loading bar (`game/warm_up.gd`). How long each part of the
loading took is printed in the browser's console.

## Testing

Command-line options (after `--`): `--mountain=alpine`, `--bends=twisty|flowing|long`,
`--weather=clear|frosty|icy`, `--imposters=yes|no`, `--forest=normal|thick`, `--web=yes|no` (the web build's settings),
`--quality=auto|N` (stay on step N of the automatic quality), `--drift=F` (autoplay holds the drift key), `--seed=N`, `--props=res://my_props.tres` (ride with that
PropSet), `--autoplay` (ride hands-off with no menu),
`--fast=K` (K times speed), `--quit-on-finish`, `--tour=0.1,0.5,0.9` with `--shots=DIR`
(save stills at those points of the run and quit), `--wide` / `--very-close` (start with
that camera), `--offroad=0.3` (autoplay steers off onto the grass at 30% of the run, to
test stepping off and hopping back on), `--mountain=towering|long|steep`,
`--path=thin|medium|wide`, `--time=morning|afternoon|magic|night|sunset`, `--tight`, `--demo` (ride as a demo: hands-off, looping on at the end),
`--endcam=M` (end orbit distance), and on the title screen `--title-yaw=DEG` (start the
orbit there). With any of
`--autoplay`, `--tour` or `--shots` the title screen is skipped. A tour point can be written
`0.5@120` to look round from there as if stepped off (degrees). A run prints where its
hairpins and tunnels fall.

```sh
# A whole ride, headless, at 30x speed: prints the ride time and how often the town moved.
godot --headless --path . -- --autoplay --fast=30 --quit-on-finish --seed=7

# Top-down map of a seed's layout.
godot --headless --path . -s tools/map.gd -- --seed=7 --out=/tmp/map.png
```

## Not done yet

- Placeholder art only: the rider is made of capsules and boxes, posed in code until a
  model with animations is dropped into `rider_model.tscn`.
- The coast is a fairly straight line away from the town's bay.
- Hands-off rides on the Steep mountain run wide in some hairpins and step off.
- The town is often small and hazy in the distance; its houses mostly show near the end.
- No export presets.
