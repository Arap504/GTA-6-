class_name VMesh
extends RefCounted
## Geometry accumulator for vehicles. UV2.x carries the material slot (see Slot), UV2.y a baked
## occlusion factor. Front faces follow Godot's convention: (c - a) x (b - a) points outward.

enum Slot { PAINT, PAINT2, TRIM, CHROME, RUBBER, RIM, INTERIOR, SEAT, HEADLINER, HEADLIGHT, TAILLIGHT,
	INDICATOR, REVERSE, PLATE, GRILLE, SIREN, UNDER, DECAL, GAUGES, MIRROR, DISC, SIGN, CARBON, WOOD, LAMP,
	WIPER_D, WIPER_P, HULL, GELCOAT, WINDOW }

var v := PackedVector3Array()
var n := PackedVector3Array()
var uv := PackedVector2Array()
var uv2 := PackedVector2Array()
var idx := PackedInt32Array()


func is_empty() -> bool:
	return idx.is_empty()


func vert(p: Vector3, nr: Vector3, slot: int, t := Vector2.ZERO, ao := 1.0) -> int:
	v.append(p)
	n.append(nr)
	uv.append(t)
	uv2.append(Vector2(slot, ao))
	return v.size() - 1


func tri(a: int, b: int, c: int, nr: Vector3) -> void:
	var f := (v[c] - v[a]).cross(v[b] - v[a])
	if f.dot(nr) >= 0.0:
		idx.append(a)
		idx.append(b)
		idx.append(c)
	else:
		idx.append(a)
		idx.append(c)
		idx.append(b)


## Flat quad (perimeter order, any orientation) facing nr.
func quad(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, nr: Vector3, slot: int, ao := 1.0,
		t0 := Vector2(0, 1), t1 := Vector2(1, 1), t2 := Vector2(1, 0), t3 := Vector2(0, 0)) -> void:
	var a := vert(p0, nr, slot, t0, ao)
	var b := vert(p1, nr, slot, t1, ao)
	var c := vert(p2, nr, slot, t2, ao)
	var d := vert(p3, nr, slot, t3, ao)
	tri(a, b, c, nr)
	tri(a, c, d, nr)


## Quad with per-corner normals (smooth patches); outward = average normal.
func quad_n(p: Array, nr: Array, slot: int, t: Array, ao := 1.0) -> void:
	var i0 := vert(p[0], nr[0], slot, t[0], ao)
	var i1 := vert(p[1], nr[1], slot, t[1], ao)
	var i2 := vert(p[2], nr[2], slot, t[2], ao)
	var i3 := vert(p[3], nr[3], slot, t[3], ao)
	var avg: Vector3 = nr[0] + nr[1] + nr[2] + nr[3]
	tri(i0, i1, i2, avg)
	tri(i0, i2, i3, avg)


## Axis-aligned (in basis) box. uv_rect maps every face onto that atlas rectangle.
func box(c: Vector3, size: Vector3, slot: int, b := Basis(), ao := 1.0, uv_rect := Rect2(0, 0, 0, 0), skip_bottom := false) -> void:
	var h := size * 0.5
	var ax := [b.x, b.y, b.z]
	var hs := [h.x, h.y, h.z]
	for f in 6:
		var a: int = f >> 1
		var sg := 1.0 if (f & 1) == 0 else -1.0
		if skip_bottom and a == 1 and sg < 0.0:
			continue
		var nr: Vector3 = ax[a] * sg
		var u: Vector3 = ax[(a + 1) % 3] * hs[(a + 1) % 3]
		var w: Vector3 = ax[(a + 2) % 3] * hs[(a + 2) % 3]
		var o: Vector3 = c + nr * hs[a]
		quad(o - u - w, o + u - w, o + u + w, o - u + w, nr, slot, ao,
			uv_rect.position + Vector2(0, uv_rect.size.y), uv_rect.position + uv_rect.size,
			uv_rect.position + Vector2(uv_rect.size.x, 0), uv_rect.position)


## Superquadric "soft box": e < 1 rounds the edges (0.25 = nearly box, 1 = ellipsoid).
func sbox(c: Vector3, half: Vector3, slot: int, b := Basis(), e := 0.3, seg_u := 12, seg_v := 8, ao := 1.0, uv_rect := Rect2(0, 0, 0, 0)) -> void:
	var base := v.size()
	for j in seg_v + 1:
		var phi := -PI * 0.5 + PI * j / seg_v
		var cp := cos(phi)
		var sp := sin(phi)
		for i in seg_u + 1:
			var th := TAU * i / seg_u
			var ct := cos(th)
			var st := sin(th)
			var fx := _sq(cp, e) * _sq(ct, e)
			var fy := _sq(sp, e)
			var fz := _sq(cp, e) * _sq(st, e)
			var lp := Vector3(fx * half.x, fy * half.y, fz * half.z)
			# superquadric normal
			var nx := _sq(cp, 2.0 - e) * _sq(ct, 2.0 - e) / maxf(half.x, 0.001)
			var ny := _sq(sp, 2.0 - e) / maxf(half.y, 0.001)
			var nz := _sq(cp, 2.0 - e) * _sq(st, 2.0 - e) / maxf(half.z, 0.001)
			var nl := Vector3(nx, ny, nz)
			if nl.length_squared() < 1e-12:
				nl = Vector3(0, signf(sp), 0)
			var t := uv_rect.position + Vector2(float(i) / seg_u, float(j) / seg_v) * uv_rect.size
			vert(c + b * lp, (b * nl).normalized(), slot, t, ao)
	for j in seg_v:
		for i in seg_u:
			var a := base + j * (seg_u + 1) + i
			var bb := a + 1
			var cc := a + seg_u + 1
			var d := cc + 1
			var nr := n[a] + n[bb] + n[cc] + n[d]
			tri(a, bb, d, nr)
			tri(a, d, cc, nr)


static func _sq(x: float, e: float) -> float:
	return signf(x) * pow(absf(x), e)


## Cylinder / cone between a and b.
func cylinder(a: Vector3, b: Vector3, r0: float, slot: int, seg := 10, r1 := -1.0, caps := true, ao := 1.0) -> void:
	if r1 < 0.0:
		r1 = r0
	var ax := b - a
	var len := ax.length()
	if len < 1e-5:
		return
	var dir := ax / len
	var u := dir.cross(Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT).normalized()
	var w := dir.cross(u)
	var base := v.size()
	var slope := (r0 - r1) / len
	for i in seg + 1:
		var t := TAU * i / seg
		var rd := u * cos(t) + w * sin(t)
		var nr := (rd + dir * slope).normalized()
		vert(a + rd * r0, nr, slot, Vector2(float(i) / seg, 1), ao)
		vert(b + rd * r1, nr, slot, Vector2(float(i) / seg, 0), ao)
	for i in seg:
		var p := base + i * 2
		var nr := n[p] + n[p + 2]
		tri(p, p + 2, p + 3, nr)
		tri(p, p + 3, p + 1, nr)
	if caps:
		for e in 2:
			var cc := a if e == 0 else b
			var rr := r0 if e == 0 else r1
			var nr := -dir if e == 0 else dir
			var ci := vert(cc, nr, slot, Vector2(0.5, 0.5), ao)
			var first := v.size()
			for i in seg + 1:
				var t := TAU * i / seg
				vert(cc + (u * cos(t) + w * sin(t)) * rr, nr, slot, Vector2(0.5, 0.5), ao)
			for i in seg:
				tri(ci, first + i, first + i + 1, nr)


## Torus around `axis` through c.
func torus(c: Vector3, axis: Vector3, big_r: float, small_r: float, slot: int, seg := 18, seg2 := 6, ao := 1.0) -> void:
	axis = axis.normalized()
	var u := axis.cross(Vector3.UP if absf(axis.y) < 0.95 else Vector3.RIGHT).normalized()
	var w := axis.cross(u)
	var base := v.size()
	for i in seg + 1:
		var t := TAU * i / seg
		var rd := u * cos(t) + w * sin(t)
		for j in seg2 + 1:
			var s := TAU * j / seg2
			var nr := rd * cos(s) + axis * sin(s)
			vert(c + rd * big_r + nr * small_r, nr, slot, Vector2.ZERO, ao)
	for i in seg:
		for j in seg2:
			var a := base + i * (seg2 + 1) + j
			var b := a + seg2 + 1
			var nr := n[a] + n[b] + n[a + 1] + n[b + 1]
			tri(a, b, b + 1, nr)
			tri(a, b + 1, a + 1, nr)


## Surface of revolution around `axis` (through c). profile: Vector2(radius, axial offset).
## slots: one per profile segment. uv_v: optional v coordinate per profile point.
func lathe(c: Vector3, axis: Vector3, profile: PackedVector2Array, slots: PackedInt32Array, seg := 24, uv_rects: Array = [], ao := 1.0) -> void:
	axis = axis.normalized()
	var u := axis.cross(Vector3.UP if absf(axis.y) < 0.95 else Vector3.FORWARD).normalized()
	var w := axis.cross(u)
	var m := profile.size()
	for k in m - 1:
		var p0 := profile[k]
		var p1 := profile[k + 1]
		var d := p1 - p0
		if d.length_squared() < 1e-10:
			continue
		# outward normal of the profile segment in (radial, axial) space
		var n2 := Vector2(d.y, -d.x).normalized()
		var rect: Rect2 = uv_rects[k] if k < uv_rects.size() else Rect2(0, 0, 0, 0)
		var base := v.size()
		for i in seg + 1:
			var t := TAU * i / seg
			var rd := u * cos(t) + w * sin(t)
			var nr := (rd * n2.x + axis * n2.y).normalized()
			var t0 := Vector2(rect.position.x + rect.size.x * float(i % 4) / 4.0, rect.position.y)
			var t1 := Vector2(t0.x, rect.position.y + rect.size.y)
			vert(c + rd * p0.x + axis * p0.y, nr, slots[k], t0, ao)
			vert(c + rd * p1.x + axis * p1.y, nr, slots[k], t1, ao)
		for i in seg:
			var a := base + i * 2
			var nr := n[a] + n[a + 2]
			tri(a, a + 2, a + 3, nr)
			tri(a, a + 3, a + 1, nr)


## Planar polygon (convex or concave, no holes) facing nr.
func polygon(pts: PackedVector3Array, nr: Vector3, slot: int, ao := 1.0) -> void:
	if pts.size() < 3:
		return
	var u := nr.cross(Vector3.UP if absf(nr.y) < 0.9 else Vector3.RIGHT).normalized()
	var w := nr.cross(u)
	var p2 := PackedVector2Array()
	for p in pts:
		p2.append(Vector2(p.dot(u), p.dot(w)))
	var tris := Geometry2D.triangulate_polygon(p2)
	if tris.is_empty():
		return
	var base := v.size()
	for p in pts:
		vert(p, nr, slot, Vector2.ZERO, ao)
	for i in range(0, tris.size(), 3):
		tri(base + tris[i], base + tris[i + 1], base + tris[i + 2], nr)


## Copy of every triangle with flipped normals, moved inward by `inset` (interior skins).
func append_inner(src: VMesh, from_idx: int, slot: int, inset: float, ao := 0.6) -> void:
	var remap := {}
	for k in range(from_idx, src.idx.size()):
		var i := src.idx[k]
		if not remap.has(i):
			remap[i] = vert(src.v[i] - src.n[i] * inset, -src.n[i], slot, src.uv[i], ao)
	for k in range(from_idx, src.idx.size(), 3):
		var a: int = remap[src.idx[k]]
		var b: int = remap[src.idx[k + 1]]
		var c: int = remap[src.idx[k + 2]]
		idx.append(a)
		idx.append(c)
		idx.append(b)


func append(o: VMesh, xf := Transform3D()) -> void:
	var base := v.size()
	var bn := xf.basis.inverse().transposed()
	for i in o.v.size():
		v.append(xf * o.v[i])
		n.append((bn * o.n[i]).normalized())
		uv.append(o.uv[i])
		uv2.append(o.uv2[i])
	for i in o.idx:
		idx.append(base + i)


func commit(mesh: ArrayMesh, mat: Material = null, name := "") -> void:
	if v.is_empty() or idx.is_empty():
		return
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = n
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_TEX_UV2] = uv2
	arr[Mesh.ARRAY_INDEX] = idx
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var s := mesh.get_surface_count() - 1
	# CPU copy for merging (reading arrays back from the RenderingServer blocks worker threads)
	mesh.set_meta("arr%d" % s, arr)
	if mat:
		mesh.surface_set_material(s, mat)
	if name != "":
		mesh.surface_set_name(s, name)
