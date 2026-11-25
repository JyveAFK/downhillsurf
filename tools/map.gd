extends SceneTree
## Saves a top-down height map of a run (road in red, the town's true place in white) for
## checking the layout. Usage: godot --headless -s tools/map.gd -- --seed=N --out=path.png

func _init() -> void:
	var map_seed := 2026
	var out := "user://map.png"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="):
			map_seed = int(arg.get_slice("=", 1))
		elif arg.begins_with("--out="):
			out = arg.get_slice("=", 1)
	var course := Course.new()
	course.generate(map_seed)
	var land := Land.new(course)
	var field := WorldField.new(course, land, 320.0)
	await field.build(self, func(_l, _d, _t): pass)
	var res := 16.0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--res="):
			res = float(arg.get_slice("=", 1))
	var w := 640
	var h := 640
	var cx := course.points[course.last_index()].x * 0.5
	var cz := course.end_z() * 0.5
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	for j in h:
		for i in w:
			var x := cx + (float(i) - w * 0.5) * res
			var z := cz + (float(j) - h * 0.5) * res
			var y := field.height_at(x, z)
			var c: Color
			if y < 0.0:
				c = Color(0.1, 0.3, 0.6).lightened(clampf(1.0 + y / 30.0, 0.0, 1.0) * 0.3)
			else:
				var t := clampf(y / 450.0, 0.0, 1.0)
				c = Color(0.3, 0.6, 0.25).lerp(Color(0.85, 0.8, 0.7), t)
				# contour lines every 25 m
				if fmod(y, 25.0) < 2.0:
					c = c.darkened(0.25)
			img.set_pixel(i, j, c)
	for p in course.points:
		var i := int((p.x - cx) / res + w * 0.5)
		var j := int((p.z - cz) / res + h * 0.5)
		if i >= 0 and j >= 0 and i < w and j < h:
			img.set_pixel(i, j, Color.RED)
	for t in course.tunnels:
		for s in range(int(t.x), int(t.y), 4):
			var p := course.position(s)
			img.set_pixel(int((p.x - cx) / res + w * 0.5), int((p.z - cz) / res + h * 0.5), Color.BLACK)
	img.save_png(out)
	print("map saved: ", out, "  road ends at ", course.points[course.last_index()])
	quit()
