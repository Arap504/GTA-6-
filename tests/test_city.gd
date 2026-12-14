extends SceneTree
func _init():
	var t0 := Time.get_ticks_msec()
	var c := CityData.new()
	c.generate(1977)
	var t1 := Time.get_ticks_msec()
	print("city gen ms: ", t1 - t0)
	print("nodes ", c.node_pos.size(), " edges ", c.edge_a.size(), " blocks ", c.blocks.size(), " buildings ", c.buildings.size(), " pois ", c.pois.size(), " spots ", c.spots.size())
	print("avenues ", c.avenues, "\nstreets ", c.streets)
	var kinds := {}
	for b in c.buildings:
		kinds[b.kind] = kinds.get(b.kind, 0) + 1
	for k in kinds: print("  ", CityStyle.KIND_NAMES[k], ": ", kinds[k])
	print("specials ", c.specials.keys())
	for e in c.edge_a.size():
		if c.edge_cls[e] >= CityStyle.RC.HILL:
			var pts := c.edge_pts[e]
			print("edge ", c.edge_name[e], " pts ", pts.size(), " y0 ", pts[0].y, " y1 ", pts[pts.size()-1].y)
	print("h at tunnel portal S trench/hill: ", c.height_at(296, -1068), " / ", c.height_at(296, -1084))
	var mx := -1e9
	for h in c.hm: mx = maxf(mx, h)
	print("max height ", mx, " holes ", c.hm_hole.count(1))
	quit()
