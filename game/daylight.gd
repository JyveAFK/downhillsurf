class_name Daylight
extends RefCounted
## Time of day: the sun (or the moon), the sky, the clouds, the sea, the fog and the ambient
## light, from a few presets. Sunset ride drifts from Afternoon to Magic hour as you ride down.
##
## At magic hour and at night `lights` rises, which turns on the street lamps and the
## windows (the global shader parameter `night_lights`).

var sun: DirectionalLight3D
var env: Environment
var sky: ShaderMaterial
var clouds: ShaderMaterial
var water: ShaderMaterial
## Afternoon's sun position comes from Main's sun_elevation / sun_azimuth.
var afternoon_elevation := 36.0
var afternoon_azimuth := -38.0

var time: int = GameSettings.TimeOfDay.AFTERNOON
var lights := 0.0 ## 0 by day, 1 at night.
## 0 clear, 1 frosty, 2 icy (GameSettings.Weather): a paler, hazier sky in the cold.
var weather := 0
var is_night := false

var _last_mix := -1.0


func preset(t: int, elev: float, azim: float) -> Dictionary:
	match t:
		GameSettings.TimeOfDay.MORNING:
			return {
				"elev": 17.0, "azim": 62.0, "sun": Color(1.0, 0.9, 0.78), "energy": 1.15,
				"ambient": Color(0.64, 0.72, 0.9), "ambient_energy": 0.72,
				"zenith": Color(0.22, 0.47, 0.86), "horizon": Color(0.86, 0.9, 0.95), "below": Color(0.62, 0.74, 0.86), "tint": Color(1.0, 0.9, 0.78),
				"fog": Color(0.8, 0.86, 0.95), "fog_density": 0.00016,
				"lit": Color(1.0, 0.97, 0.93), "mid": Color(0.88, 0.9, 0.96), "shade": Color(0.66, 0.7, 0.84), "haze": Color(0.8, 0.86, 0.95),
				"deep": Color(0.04, 0.3, 0.62), "shallow": Color(0.12, 0.5, 0.8), "sea_horizon": Color(0.75, 0.85, 0.95), "turquoise": Color(0.2, 0.72, 0.78), "foam": Color(0.97, 0.98, 1.0),
				"lights": 0.0, "stars": 0.0, "moon": 0.0, "glow": 0.35, "exposure": 1.0,
			}
		GameSettings.TimeOfDay.MAGIC_HOUR:
			return {
				"elev": 6.5, "azim": -24.0, "sun": Color(1.0, 0.66, 0.36), "energy": 1.55,
				"ambient": Color(0.58, 0.5, 0.68), "ambient_energy": 0.62,
				"zenith": Color(0.24, 0.32, 0.66), "horizon": Color(1.0, 0.68, 0.44), "below": Color(0.72, 0.55, 0.5), "tint": Color(1.0, 0.58, 0.28),
				"fog": Color(0.96, 0.72, 0.56), "fog_density": 0.00013,
				"lit": Color(1.0, 0.8, 0.58), "mid": Color(0.92, 0.64, 0.6), "shade": Color(0.52, 0.45, 0.66), "haze": Color(0.96, 0.7, 0.55),
				"deep": Color(0.08, 0.16, 0.42), "shallow": Color(0.2, 0.3, 0.58), "sea_horizon": Color(1.0, 0.72, 0.52), "turquoise": Color(0.3, 0.48, 0.64), "foam": Color(1.0, 0.92, 0.85),
				"lights": 0.75, "stars": 0.0, "moon": 0.0, "glow": 0.45, "exposure": 1.0,
			}
		GameSettings.TimeOfDay.NIGHT:
			return {
				"elev": 17.0, "azim": -12.0, "sun": Color(0.6, 0.7, 1.0), "energy": 0.34,
				"ambient": Color(0.16, 0.22, 0.42), "ambient_energy": 0.32,
				"zenith": Color(0.015, 0.03, 0.1), "horizon": Color(0.07, 0.12, 0.25), "below": Color(0.03, 0.05, 0.11), "tint": Color(0.6, 0.7, 0.92),
				"fog": Color(0.07, 0.11, 0.21), "fog_density": 0.00012,
				"lit": Color(0.42, 0.46, 0.6), "mid": Color(0.21, 0.25, 0.37), "shade": Color(0.1, 0.12, 0.2), "haze": Color(0.06, 0.09, 0.2),
				"deep": Color(0.01, 0.035, 0.11), "shallow": Color(0.02, 0.07, 0.17), "sea_horizon": Color(0.11, 0.16, 0.28), "turquoise": Color(0.04, 0.13, 0.21), "foam": Color(0.6, 0.66, 0.8),
				"lights": 1.0, "stars": 1.0, "moon": 1.0, "glow": 0.6, "exposure": 1.0,
			}
		_:
			return {
				"elev": elev, "azim": azim, "sun": Color(1.0, 0.95, 0.86), "energy": 1.35,
				"ambient": Color(0.6, 0.68, 0.88), "ambient_energy": 0.75,
				"zenith": Color(0.12, 0.38, 0.85), "horizon": Color(0.68, 0.84, 0.97), "below": Color(0.55, 0.7, 0.85), "tint": Color(1.0, 0.92, 0.75),
				"fog": Color(0.7, 0.83, 0.96), "fog_density": 0.00011,
				"lit": Color(1.0, 0.99, 0.95), "mid": Color(0.86, 0.89, 0.96), "shade": Color(0.62, 0.68, 0.84), "haze": Color(0.7, 0.84, 0.97),
				"deep": Color(0.02, 0.26, 0.64), "shallow": Color(0.08, 0.45, 0.8), "sea_horizon": Color(0.6, 0.8, 0.96), "turquoise": Color(0.16, 0.72, 0.8), "foam": Color(0.97, 0.98, 1.0),
				"lights": 0.0, "stars": 0.0, "moon": 0.0, "glow": 0.35, "exposure": 1.0,
			}


## The time of day shown on the clock at the end, in hours (14.5 = half past two):
## each preset has its own hour, and the clock runs on with the ride's own `seconds`.
## Sunset ride moves from mid afternoon to magic hour as you come down.
func clock_hours(progress: float, seconds: float) -> float:
	var h := 14.5
	match time:
		GameSettings.TimeOfDay.MORNING:
			h = 9.0
		GameSettings.TimeOfDay.MAGIC_HOUR:
			h = 19.6
		GameSettings.TimeOfDay.NIGHT:
			h = 22.25
		GameSettings.TimeOfDay.SUNSET_RIDE:
			return lerpf(16.75, 19.6, smoothstep(0.1, 0.97, progress))
	return h + seconds / 3600.0


## Apply the chosen time; `progress` (0..1 down the road) drives the Sunset ride.
func update(progress: float) -> void:
	var mix := 0.0
	if time == GameSettings.TimeOfDay.SUNSET_RIDE:
		mix = smoothstep(0.1, 0.97, progress)
	if absf(mix - _last_mix) < 0.002:
		return
	_last_mix = mix
	var a: Dictionary
	if time == GameSettings.TimeOfDay.SUNSET_RIDE:
		var p0 := preset(GameSettings.TimeOfDay.AFTERNOON, afternoon_elevation, afternoon_azimuth)
		var p1 := preset(GameSettings.TimeOfDay.MAGIC_HOUR, 0.0, 0.0)
		a = {}
		for k: String in p0:
			if p0[k] is Color:
				a[k] = (p0[k] as Color).lerp(p1[k], mix)
			else:
				a[k] = lerpf(p0[k], p1[k], mix)
	else:
		a = preset(time, afternoon_elevation, afternoon_azimuth)
	_apply(a)


func _apply(a: Dictionary) -> void:
	var elev := deg_to_rad(float(a.elev))
	var to_sun := Vector3(0, 0, -1).rotated(Vector3.UP, deg_to_rad(-float(a.azim))) * cos(elev)
	to_sun.y = sin(elev)
	to_sun = to_sun.normalized()
	sun.global_transform = Transform3D(Basis.looking_at(-to_sun, Vector3.UP if absf(to_sun.y) < 0.99 else Vector3.FORWARD), Vector3.ZERO)
	sun.light_color = a.sun
	sun.light_energy = a.energy
	RenderingServer.global_shader_parameter_set("sun_direction", to_sun)
	lights = a.lights
	is_night = float(a.moon) > 0.5
	RenderingServer.global_shader_parameter_set("night_lights", lights)
	env.ambient_light_color = a.ambient
	env.ambient_light_energy = a.ambient_energy
	var cold: float = [0.0, 0.35, 0.7][clampi(weather, 0, 2)]
	var fog_c: Color = a.fog
	env.fog_light_color = fog_c.lerp(Color(0.86, 0.89, 0.94) * maxf(fog_c.get_luminance() * 1.1, 0.15), cold * 0.6)
	env.fog_density = float(a.fog_density) * (1.0 + 2.2 * cold)
	env.glow_intensity = a.glow
	env.tonemap_exposure = a.exposure
	if sky != null:
		var grey := func(c: Color) -> Color: return c.lerp(Color(c.get_luminance(), c.get_luminance(), c.get_luminance() * 1.05), cold * 0.55)
		sky.set_shader_parameter("zenith", grey.call(a.zenith))
		sky.set_shader_parameter("horizon", grey.call(a.horizon))
		sky.set_shader_parameter("below", a.below)
		sky.set_shader_parameter("sun_tint", a.tint)
		sky.set_shader_parameter("stars", a.stars)
		sky.set_shader_parameter("moon", a.moon)
	if clouds != null:
		clouds.set_shader_parameter("lit_color", a.lit)
		clouds.set_shader_parameter("mid_color", a.mid)
		clouds.set_shader_parameter("shade_color", a.shade)
		clouds.set_shader_parameter("haze_color", a.haze)
	if water != null:
		water.set_shader_parameter("deep", a.deep)
		water.set_shader_parameter("shallow", a.shallow)
		water.set_shader_parameter("horizon", a.sea_horizon)
		water.set_shader_parameter("turquoise", a.turquoise)
		water.set_shader_parameter("foam_color", a.foam)
