class_name BlockGen
extends RefCounted
## City block contents: lot surfaces (parks, plazas, parking, yards) and sidewalk furniture.

const GL := CityStyle.GL
const D := CityStyle.D


static func lot(o: ChunkBuilder.Out, cb: ChunkBuilder, b: CityData.Block, r: Rect2) -> void:
	var cr := o.crect
	var mb := o.g("ground")
	var y := CityData.BASE_H + CityData.CURB
	match b.kind:
		1:
			# park: grass quadrants separated by a cross of paved paths
			var cx := r.get_center().x
			var cz := r.get_center().y
			var w := 2.6
			var grass := [Rect2(r.position.x, r.position.y, cx - w - r.position.x, cz - w - r.position.y),
				Rect2(cx + w, r.position.y, r.end.x - cx - w, cz - w - r.position.y),
				Rect2(r.position.x, cz + w, cx - w - r.position.x, r.end.y - cz - w),
				Rect2(cx + w, cz + w, r.end.x - cx - w, r.end.y - cz - w)]
			var paths := [Rect2(r.position.x, cz - w, r.size.x, w * 2.0), Rect2(cx - w, r.position.y, w * 2.0, cz - w - r.position.y),
				Rect2(cx - w, cz + w, w * 2.0, r.end.y - cz - w)]
			for g in grass:
				var a: Rect2 = (g as Rect2).intersection(cr)
				if a.has_area():
					cb._flat_layer(mb, a, y, GL.GRASS)
			for p in paths:
				var a: Rect2 = (p as Rect2).intersection(cr)
				if a.has_area():
					cb._flat_layer(mb, a, y, GL.PAVERS, Color(0.95, 0.9, 0.85))
		2:
			var a := r.intersection(cr)
			if a.has_area():
				cb._flat_layer(mb, a, y, GL.PAVERS, Color(1.0, 0.95, 0.9))
		3:
			var a := r.intersection(cr)
			if a.has_area():
				var rb := o.g("road")
				rb.cur_uv2 = Vector2(1, 3)
				rb.cur_col = Color(0, 0, 1, 0.92)
				rb.flat(a.position.x, a.position.y, a.end.x, a.end.y, y)
		_:
			var a := r.intersection(cr)
			if a.has_area():
				var tint := Color(0.95, 0.95, 0.92) if b.ground != GL.GRASS else Color(1, 1, 1)
				cb._flat_layer(mb, a, y, b.ground, tint)


static func items(o: ChunkBuilder.Out, cb: ChunkBuilder, b: CityData.Block) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = b.seed ^ 0x5bd1e995
	var y := CityData.BASE_H + CityData.CURB
	var palms := b.district == D.BEACH or b.district == D.MIDTOWN
	var street_trees := b.district != D.HARBOR and b.kind != 3
	# --- sidewalks: lamps every 32 m, trees in between, bins and hydrants
	var sides := [[Vector2(b.ox0, b.oz0), Vector2(b.ox1, b.oz0), Vector2(0, -1), b.z0 - b.oz0],
		[Vector2(b.ox0, b.oz1), Vector2(b.ox1, b.oz1), Vector2(0, 1), b.oz1 - b.z1],
		[Vector2(b.ox0, b.oz0), Vector2(b.ox0, b.oz1), Vector2(-1, 0), b.x0 - b.ox0],
		[Vector2(b.ox1, b.oz0), Vector2(b.ox1, b.oz1), Vector2(1, 0), b.ox1 - b.x1]]
	for sd in sides:
		var a: Vector2 = sd[0]
		var e: Vector2 = sd[1]
		var out: Vector2 = sd[2]
		var sw: float = sd[3]
		var length := a.distance_to(e)
		var dir := (e - a) / length
		var s := 12.0
		while s < length - 9.0:
			var p := a + dir * s - out * 0.55
			if o.has_p(p):
				PropGen.street_lamp(o, Vector3(p.x, y, p.y), out)
			s += 32.0
		if street_trees and sw >= 2.9:
			s = 28.0
			while s < length - 10.0:
				var p := a + dir * s - out * minf(1.35, sw * 0.42)
				var roll := rng.randf()
				if o.has_p(p) and roll < 0.85:
					if o.lod == 0:
						_tree_pit(o, Vector3(p.x, y, p.y))
					NatureGen.tree(o, Vector3(p.x, y, p.y), NatureGen.T.PALM if palms else NatureGen.T.BROAD, 0.75 + roll * 0.35, b.seed + int(s))
				s += 32.0
		if o.lod == 0:
			var pb := a + dir * (length * rng.randf_range(0.3, 0.7)) - out * 0.6
			if o.has_p(pb) and rng.randf() < 0.6:
				PropGen.bin(o, Vector3(pb.x, y, pb.y))
			var ph := a + dir * 6.0 - out * 0.5
			if o.has_p(ph) and rng.randf() < 0.5:
				PropGen.hydrant(o, Vector3(ph.x, y, ph.y))
	# --- block interior
	var cx := (b.x0 + b.x1) * 0.5
	var cz := (b.z0 + b.z1) * 0.5
	var w := b.x1 - b.x0
	var d := b.z1 - b.z0
	match b.kind:
		1:
			var c2 := Vector2(cx, cz)
			if o.has_p(c2):
				PropGen.fountain(o, Vector3(cx, y, cz), 4.0)
			var n := int(w * d / 260.0)
			for k in n:
				var p := Vector2(rng.randf_range(b.x0 + 4.0, b.x1 - 4.0), rng.randf_range(b.z0 + 4.0, b.z1 - 4.0))
				var roll := rng.randf()
				var sc := rng.randf_range(0.8, 1.3)
				if absf(p.x - cx) < 5.5 or absf(p.y - cz) < 5.5 or p.distance_to(c2) < 12.0:
					continue
				if not o.has_p(p):
					continue
				var t := NatureGen.T.BROAD if roll < 0.62 else (NatureGen.T.PALM if roll < 0.8 else NatureGen.T.BUSH)
				NatureGen.tree(o, Vector3(p.x, y, p.y), t, sc, b.seed + k * 31)
			# path lamps
			for k in 4:
				var off := [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)][k] as Vector2
				for dist in [14.0, 30.0]:
					var p: Vector2 = c2 + off * float(dist) + Vector2(off.y, off.x) * 3.2
					if o.has_p(p) and absf(p.x - cx) < w * 0.5 - 2.0 and absf(p.y - cz) < d * 0.5 - 2.0:
						PropGen.street_lamp(o, Vector3(p.x, y, p.y), Vector2(-off.y, -off.x), 4.2, 0.2, y)
		2:
			var c2 := Vector2(cx, cz)
			if o.has_p(c2):
				PropGen.fountain(o, Vector3(cx, y, cz), 5.5)
			for k in 8:
				var a := TAU * k / 8.0
				var p := c2 + Vector2(cos(a), sin(a)) * minf(w, d) * 0.32
				if o.has_p(p):
					PropGen.planter(o, cb, Vector3(p.x, y, p.y), k % 2 == 0)
		3:
			var nx := int(w / 30.0)
			for k in nx:
				var p := Vector2(b.x0 + (k + 0.5) * w / nx, cz)
				if o.has_p(p):
					PropGen.street_lamp(o, Vector3(p.x, y, p.y), Vector2(0, 1), 8.0, 0.3, y)


static func _tree_pit(o: ChunkBuilder.Out, p: Vector3) -> void:
	var mb := o.g("props")
	PropGen.mat(mb, Color(0.24, 0.2, 0.16), 0.95)
	mb.box(p + Vector3(0, 0.01, 0), Vector3(1.3, 0.03, 1.3))
