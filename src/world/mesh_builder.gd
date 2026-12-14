class_name MeshBuilder
extends RefCounted
## Lightweight, thread-safe geometry accumulator (one per material surface).
## Helpers take an explicit outward normal and fix the winding (Godot: clockwise = front face).

var v := PackedVector3Array()
var n := PackedVector3Array()
var uv := PackedVector2Array()
var uv2 := PackedVector2Array()
var col := PackedColorArray()
var c0 := PackedByteArray()
var idx := PackedInt32Array()
var use_custom0 := false
var uv_lock := false        # props: UV carries the shading mode, not texture coordinates
var cur_uv := Vector2.ZERO
var cur_uv2 := Vector2.ZERO
var cur_col := Color.WHITE
var cur_c0 := Vector2i.ZERO


func _init(custom0 := false) -> void:
	use_custom0 = custom0


func is_empty() -> bool:
	return v.is_empty()


func vcount() -> int:
	return v.size()


func vert(p: Vector3, nr: Vector3, t: Vector2) -> int:
	v.append(p)
	n.append(nr)
	uv.append(cur_uv if uv_lock else t)
	uv2.append(cur_uv2)
	col.append(cur_col)
	if use_custom0:
		c0.append(cur_c0.x)
		c0.append(cur_c0.y)
		c0.append(0)
		c0.append(0)
	return v.size() - 1


func tri_idx(a: int, b: int, c: int, nr: Vector3) -> void:
	var pa := v[a]
	var face := (v[c] - pa).cross(v[b] - pa)
	if face.dot(nr) >= 0.0:
		idx.append(a)
		idx.append(b)
		idx.append(c)
	else:
		idx.append(a)
		idx.append(c)
		idx.append(b)


func tri(p0: Vector3, p1: Vector3, p2: Vector3, nr: Vector3, t0: Vector2, t1: Vector2, t2: Vector2) -> void:
	var a := vert(p0, nr, t0)
	var b := vert(p1, nr, t1)
	var c := vert(p2, nr, t2)
	tri_idx(a, b, c, nr)


## Quad p0..p3 (around the perimeter, either orientation) facing normal nr.
func quad(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, nr: Vector3, t0: Vector2, t1: Vector2, t2: Vector2, t3: Vector2) -> void:
	var a := vert(p0, nr, t0)
	var b := vert(p1, nr, t1)
	var c := vert(p2, nr, t2)
	var d := vert(p3, nr, t3)
	tri_idx(a, b, c, nr)
	tri_idx(a, c, d, nr)


## Quad with a colour per edge: bottom pair (p0,p1) gets c_lo, top pair (p2,p3) gets c_hi.
func quad_grad(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, nr: Vector3, t0: Vector2, t1: Vector2, t2: Vector2, t3: Vector2, c_lo: Color, c_hi: Color) -> void:
	var keep := cur_col
	cur_col = c_lo
	var a := vert(p0, nr, t0)
	var b := vert(p1, nr, t1)
	cur_col = c_hi
	var c := vert(p2, nr, t2)
	var d := vert(p3, nr, t3)
	cur_col = keep
	tri_idx(a, b, c, nr)
	tri_idx(a, c, d, nr)


## Horizontal rectangle facing up with world-space UVs (1 / uv_scale tiles per metre).
func flat(x0: float, z0: float, x1: float, z1: float, y: float, uv_scale := 1.0) -> void:
	quad(Vector3(x0, y, z0), Vector3(x1, y, z0), Vector3(x1, y, z1), Vector3(x0, y, z1), Vector3.UP,
		Vector2(x0, z0) / uv_scale, Vector2(x1, z0) / uv_scale, Vector2(x1, z1) / uv_scale, Vector2(x0, z1) / uv_scale)


## Vertical wall between two ground points a, b (y0..y1) facing nr, UV in metres / uv_scale.
func wall(a: Vector2, b: Vector2, y0: float, y1: float, nr: Vector3, uv_scale := 1.0) -> void:
	var l := a.distance_to(b) / uv_scale
	var h := (y1 - y0) / uv_scale
	quad(Vector3(a.x, y0, a.y), Vector3(b.x, y0, b.y), Vector3(b.x, y1, b.y), Vector3(a.x, y1, a.y), nr,
		Vector2(0, h), Vector2(l, h), Vector2(l, 0), Vector2(0, 0))


## Box. center = middle of the box, size = full size, basis = rotation (orthonormal).
func box(center: Vector3, size: Vector3, basis := Basis.IDENTITY, uv_scale := 1.0, bottom := false) -> void:
	var hx := basis.x * size.x * 0.5
	var hy := basis.y * size.y * 0.5
	var hz := basis.z * size.z * 0.5
	var sx := size.x / uv_scale
	var sy := size.y / uv_scale
	var sz := size.z / uv_scale
	_bface(center + hx, hz, hy, basis.x, sz, sy)
	_bface(center - hx, -hz, hy, -basis.x, sz, sy)
	_bface(center + hz, -hx, hy, basis.z, sx, sy)
	_bface(center - hz, hx, hy, -basis.z, sx, sy)
	_bface(center + hy, hx, hz, basis.y, sx, sz)
	if bottom:
		_bface(center - hy, hx, -hz, -basis.y, sx, sz)


func _bface(c: Vector3, side: Vector3, up: Vector3, nr: Vector3, w: float, h: float) -> void:
	quad(c - side - up, c + side - up, c + side + up, c - side + up, nr,
		Vector2(0, h), Vector2(w, h), Vector2(w, 0), Vector2(0, 0))


## Beam (box) between two points with a cross-section of thick x thick2.
func beam(a: Vector3, b: Vector3, thick: float, thick2 := -1.0) -> void:
	var d := b - a
	var l := d.length()
	if l < 0.001:
		return
	var fwd := d / l
	var up := Vector3.UP if absf(fwd.y) < 0.95 else Vector3.RIGHT
	var x := up.cross(fwd).normalized()
	var y := fwd.cross(x).normalized()
	var t2 := thick if thick2 < 0.0 else thick2
	box((a + b) * 0.5, Vector3(thick, t2, l), Basis(x, y, fwd), 1.0, true)


## Vertical (optionally tapered) cylinder from base upwards.
func cylinder(base: Vector3, r: float, h: float, seg := 8, r_top := -1.0, cap := true) -> void:
	var rt := r if r_top < 0.0 else r_top
	var top := base + Vector3(0, h, 0)
	for i in seg:
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		var nr := (d0 + d1).normalized()
		quad(base + d0 * r, base + d1 * r, top + d1 * rt, top + d0 * rt, nr,
			Vector2(float(i) / seg, 1), Vector2(float(i + 1) / seg, 1), Vector2(float(i + 1) / seg, 0), Vector2(float(i) / seg, 0))
	if cap and rt > 0.0:
		for i in range(1, seg - 1):
			var a1 := TAU * i / seg
			var a2 := TAU * (i + 1) / seg
			tri(top + Vector3(rt, 0, 0), top + Vector3(cos(a1), 0, sin(a1)) * rt, top + Vector3(cos(a2), 0, sin(a2)) * rt,
				Vector3.UP, Vector2(0.5, 0.5), Vector2(0.5, 0.5), Vector2(0.5, 0.5))


## Tube segment between two points (trunks, leaning poles, pipes).
func tube(a: Vector3, b: Vector3, r0: float, r1: float, seg := 6, v0 := 0.0, v1 := 1.0) -> void:
	var d := b - a
	var l := d.length()
	if l < 0.001:
		return
	var fwd := d / l
	var up := Vector3.UP if absf(fwd.y) < 0.95 else Vector3.RIGHT
	var x := up.cross(fwd).normalized()
	var y := fwd.cross(x).normalized()
	for i in seg:
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		var d0 := x * cos(a0) + y * sin(a0)
		var d1 := x * cos(a1) + y * sin(a1)
		var nr := (d0 + d1).normalized()
		quad(a + d0 * r0, a + d1 * r0, b + d1 * r1, b + d0 * r1, nr,
			Vector2(float(i) / seg, v0), Vector2(float(i + 1) / seg, v0), Vector2(float(i + 1) / seg, v1), Vector2(float(i) / seg, v1))


## Flat quad lying on the ground (decals, light pools) with an atlas rect.
func ground_quad(center: Vector3, half: Vector2, uv_rect: Rect2, yaw := 0.0) -> void:
	var ax := Vector3(cos(yaw), 0, -sin(yaw)) * half.x
	var az := Vector3(sin(yaw), 0, cos(yaw)) * half.y
	quad(center - ax - az, center + ax - az, center + ax + az, center - ax + az, Vector3.UP,
		uv_rect.position, uv_rect.position + Vector2(uv_rect.size.x, 0), uv_rect.end, uv_rect.position + Vector2(0, uv_rect.size.y))


## Vertical card (foliage, signs) with bottom centre at base, spanning +-right, height h.
func card(base: Vector3, right: Vector3, h: float, uv_rect: Rect2, nr: Vector3, top_shift := Vector3.ZERO) -> void:
	var up := Vector3(0, h, 0) + top_shift
	quad(base - right, base + right, base + right + up, base - right + up, nr,
		Vector2(uv_rect.position.x, uv_rect.end.y), uv_rect.end, Vector2(uv_rect.end.x, uv_rect.position.y), uv_rect.position)


## Convex polygon fan (points in order), facing nr; UV = world xz / uv_scale.
func poly(pts: PackedVector3Array, nr: Vector3, uv_scale := 1.0) -> void:
	if pts.size() < 3:
		return
	var base := v.size()
	for p in pts:
		vert(p, nr, Vector2(p.x, p.z) / uv_scale)
	for i in range(1, pts.size() - 1):
		tri_idx(base, base + i, base + i + 1, nr)


func commit(mesh: ArrayMesh, mat: Material) -> void:
	if v.is_empty() or idx.is_empty():
		return
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = n
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_TEX_UV2] = uv2
	arr[Mesh.ARRAY_COLOR] = col
	arr[Mesh.ARRAY_INDEX] = idx
	var flags := 0
	if use_custom0:
		arr[Mesh.ARRAY_CUSTOM0] = c0
		flags = Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, flags)
	mesh.surface_set_material(mesh.get_surface_count() - 1, mat)


func to_faces() -> PackedVector3Array:
	var out := PackedVector3Array()
	out.resize(idx.size())
	for i in idx.size():
		out[i] = v[idx[i]]
	return out
