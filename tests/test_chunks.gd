extends SceneTree
## Headless: builds sample LOD0 chunks and far super-chunks, prints timings and sizes.
## Pass "all" after "--" to sweep every chunk at LOD0 (catches runtime errors).

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	Mats.init()
	var t0 := Time.get_ticks_msec()
	var city := CityData.new()
	city.generate(1977)
	var t1 := Time.get_ticks_msec()
	var cb := ChunkBuilder.new(city)
	var t2 := Time.get_ticks_msec()
	printerr("city gen ms ", t1 - t0, "  builder prep ms ", t2 - t1, "  mast ", cb.mast)
	var samples := {
		"downtown": Vector2i(16, 15), "midtown": Vector2i(18, 17), "residential": Vector2i(10, 18),
		"tunnel S": Vector2i(18, 7), "tunnel N": Vector2i(18, 6), "bridge W": Vector2i(25, 21),
		"bridge E": Vector2i(27, 21), "harbor": Vector2i(25, 16), "ship": Vector2i(26, 13),
		"airport": Vector2i(29, 22), "pier": Vector2i(14, 22), "marina": Vector2i(22, 23),
		"forest": Vector2i(9, 4), "hills": Vector2i(20, 4), "ocean": Vector2i(2, 30),
	}
	if "all" in args:
		samples.clear()
		for z in CityData.CHUNKS:
			for x in CityData.CHUNKS:
				samples["%d,%d" % [x, z]] = Vector2i(x, z)
	var total := 0
	var worst := 0
	var worst_name := ""
	var vtot := 0
	for name in samples:
		var c: Vector2i = samples[name]
		var ts := Time.get_ticks_usec()
		var o := cb.build(c, 0)
		var ms := (Time.get_ticks_usec() - ts) / 1000
		total += ms
		if ms > worst:
			worst = ms
			worst_name = name
		var parts := []
		var vc := 0
		for k in o.mb:
			var n: int = (o.mb[k] as MeshBuilder).vcount()
			vc += n
			if n > 0:
				parts.append("%s %d" % [k, n])
		vtot += vc
		if not "all" in args:
			printerr("%-12s %s  %4d ms  verts %6d  boxes %3d cyl %3d bulbs %3d lamps %3d  [%s]" % [name, c, ms, vc, o.boxes.size(), o.cyls.size(), o.bulbs.size(), o.lamps.size(), ", ".join(parts)])
	printerr("LOD0 chunks %d total %d ms, worst %s %d ms, avg verts %d" % [samples.size(), total, worst_name, worst, vtot / maxi(1, samples.size())])
	if "far" in args or not "all" in args:
		var tf := Time.get_ticks_msec()
		var fv := 0
		var fmax := 0
		for sz in 8:
			for sx in 8:
				var m := cb.build_far(Vector2i(sx, sz))
				if m:
					var n := 0
					for s in m.get_surface_count():
						n += m.surface_get_array_len(s)
					fv += n
					fmax = maxi(fmax, n)
		printerr("far: 64 super-chunks %d ms, verts total %d, max %d" % [Time.get_ticks_msec() - tf, fv, fmax])
	quit()
