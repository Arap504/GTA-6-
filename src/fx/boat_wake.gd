class_name BoatWake
extends MeshInstance3D
## Foam a boat under way leaves on the sea: the churned white propwash straight behind the
## transom, and the two arms of the bow wave that spread out in a V at 19.5 degrees to the track
## (a Kelvin wake). A ribbon mesh rebuilt every frame from a short history of hull positions;
## wake.gdshader lays it on the same swell as the water. Only the boat the player drives leaves
## one; once the helm is left the foam fades out and the node frees itself.

const LIFE := 12.0          # propwash foam lifetime (s)
const ARM_LIFE := 5.5       # bow-wave arms (s)
const MAX_N := 48           # samples kept
const TAN_K := 0.3536       # tan(19.47 deg): the Kelvin wedge
const COLS := 4             # vertices across the propwash (it is wide: it must bend with the waves)
const ROW := COLS + 4       # + 2 per bow-wave arm
# the bow wave hugging the hull: stations from amidships forward to the stem (fraction of the
# length, +z aft), how far out from the hull side, strength
const HULL_Z := [0.3, 0.08, -0.12, -0.26, -0.36, -0.42]
const HULL_K := [0.0, 0.45, 0.85, 1.0, 0.75, 0.0]

static var _mat: ShaderMaterial
static var _idx: PackedInt32Array

var boat: Vehicle
var _stern_z := 5.0         # transom (model space, +z is aft)
var _bow_z := -2.0          # where the bow wave leaves the hull
var _hw := 1.6              # hull half-width at the waterline
# samples, oldest first: world xz of the transom and of the bow-wave point, the heading's right,
# boat speed and thrust when taken, time taken, shallow-water damping of the swell, metres the
# transom had travelled (streaks in the foam stay put on the water)
var _st := PackedVector3Array()
var _bw := PackedVector3Array()
var _rt := PackedVector3Array()
var _sp := PackedFloat32Array()
var _th := PackedFloat32Array()
var _t := PackedFloat32Array()
var _dk := PackedFloat32Array()
var _od := PackedFloat32Array()
var _clock := 0.0
var _xf := Transform3D()     # the boat now (interpolated)
var _arr := []
var _v := PackedVector3Array()
var _c := PackedColorArray()
var _uv := PackedVector2Array()


static func material() -> ShaderMaterial:
	if _mat == null:
		_mat = ShaderMaterial.new()
		_mat.shader = load("res://src/shaders/wake.gdshader")
		_mat.set_shader_parameter("noise_tex", Mats.tex_noise)
	return _mat


static func _indices() -> PackedInt32Array:
	if _idx.is_empty():
		# rows of ROW vertices: COLS across the propwash, then 2 + 2 for the arms; every strip is
		# quads between consecutive rows. Rows come in order, so the first n rows' triangles are a
		# prefix of this array.
		for r in MAX_N:
			var a := r * ROW
			var b := a + ROW
			for c in COLS - 1:
				_idx.append_array([a + c, b + c, b + c + 1, a + c, b + c + 1, a + c + 1])
			for s in 2:
				var o := COLS + s * 2
				_idx.append_array([a + o, b + o, b + o + 1, a + o, b + o + 1, a + o + 1])
	return _idx


func setup(v: Vehicle) -> void:
	boat = v
	var m := v.model
	_stern_z = m.half_ext.z - 0.1
	_bow_z = -m.length * 0.2
	_hw = m.half_ext.x * 0.86
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mesh = ArrayMesh.new()
	material_override = material()
	_arr.resize(Mesh.ARRAY_MAX)


func _process(dt: float) -> void:
	_clock += dt
	var live := is_instance_valid(boat) and boat.driver != null and boat.is_player and not boat.wrecked
	var spd := 0.0
	var thr := 0.0
	var head := [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
	if live:
		var xf := boat.get_global_transform_interpolated()
		var f := -xf.basis.z
		f.y = 0.0
		if f.length_squared() < 1e-4:
			f = Vector3.FORWARD
		f = f.normalized()
		var rt := Vector3(-f.z, 0.0, f.x)
		var st := xf * Vector3(0.0, 0.0, _stern_z)
		var bw := xf * Vector3(0.0, 0.0, _bow_z)
		st.y = 0.0
		bw.y = 0.0
		spd = maxf(boat.fwd_speed, 0.0)
		thr = clampf(absf(boat.drive_force) / maxf(boat.mass * 1.5, 1.0), 0.0, 1.0) if boat.engine_on else 0.0
		head = [st, bw, rt]
		_xf = xf
		var n := _st.size()
		var step := clampf(spd * 0.3, 1.3, 4.5)
		if n == 0 or st.distance_squared_to(_st[n - 1]) > step * step or _clock - _t[n - 1] > 0.6:
			_add(st, bw, rt, spd, thr)
	# age out
	while not _t.is_empty() and (_clock - _t[0] > LIFE or _t.size() > MAX_N):
		_st.remove_at(0)
		_bw.remove_at(0)
		_rt.remove_at(0)
		_sp.remove_at(0)
		_th.remove_at(0)
		_t.remove_at(0)
		_dk.remove_at(0)
		_od.remove_at(0)
	if _t.is_empty() and not live:
		queue_free()
		return
	_build(live, head, spd, thr)


func _add(st: Vector3, bw: Vector3, rt: Vector3, spd: float, thr: float) -> void:
	var n := _od.size()
	_od.append(_od[n - 1] + st.distance_to(_st[n - 1]) if n > 0 else 0.0)
	_st.append(st)
	_bw.append(bw)
	_rt.append(rt)
	_sp.append(spd)
	_th.append(thr)
	_t.append(_clock)
	var dk := 1.0
	if Game.city:
		dk = Sea.depth_k(-Game.city.height_at(st.x, st.z))
	_dk.append(dk)


func _build(live: bool, head: Array, spd_now: float, thr_now: float) -> void:
	var am := mesh as ArrayMesh
	am.clear_surfaces()
	var n := _t.size()
	var rows := n + (1 if live else 0)
	if rows < 2:
		return
	var nh := HULL_Z.size() * 4 if live else 0
	if _v.size() != rows * ROW + nh:
		_v.resize(rows * ROW + nh)
		_c.resize(rows * ROW + nh)
		_uv.resize(rows * ROW + nh)
	var dk_now := _dk[n - 1] if n > 0 else 1.0
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for r in rows:
		var st: Vector3
		var bw: Vector3
		var rt: Vector3
		var spd: float
		var thr: float
		var age: float
		var dk: float
		var od: float
		if r < n:
			st = _st[r]
			bw = _bw[r]
			rt = _rt[r]
			spd = _sp[r]
			thr = _th[r]
			age = _clock - _t[r]
			dk = _dk[r]
			od = _od[r]
		else:
			st = head[0]
			bw = head[1]
			rt = head[2]
			spd = spd_now
			thr = thr_now
			age = 0.0
			dk = dk_now
			od = _od[n - 1] + st.distance_to(_st[n - 1]) if n > 0 else 0.0
		var tail := clampf(float(r) / 4.0, 0.0, 1.0)      # the oldest rows thin out: no pop when dropped
		var o := r * ROW
		# propwash: as wide as the stern, slowly spreading; thick with thrust and speed
		var k := clampf(age / LIFE, 0.0, 1.0)
		var foam := maxf(clampf(spd / 7.0, 0.0, 1.0), thr * 0.75) * pow(1.0 - k, 1.6) * tail
		var hw := _hw * 0.62 + age * (0.22 + spd * 0.025)
		for c in COLS:
			var u := float(c) / float(COLS - 1)
			_v[o + c] = st + rt * (hw * (u * 2.0 - 1.0))
			_c[o + c] = Color(foam, k, 0.0, dk)
			_uv[o + c] = Vector2(u, od)
		# bow-wave arms: the wedge opens with the speed the boat had when it passed here
		var ka := clampf(age / ARM_LIFE, 0.0, 1.0)
		var arm := clampf((spd - 1.5) / 6.0, 0.0, 1.0) * pow(1.0 - ka, 1.4) * 0.75 * tail
		var off := _hw + TAN_K * spd * age
		var aw := 0.3 + age * 0.12 + spd * 0.02
		for s in 2:
			var ctr := bw + rt * (off if s == 0 else -off)
			var i := o + COLS + s * 2
			# both arms wound the same way round as the propwash: their faces point up
			_v[i] = ctr - rt * aw
			_v[i + 1] = ctr + rt * aw
			_c[i] = Color(arm, ka, 1.0, dk)
			_c[i + 1] = Color(arm, ka, 1.0, dk)
			_uv[i] = Vector2(0.0, od)
			_uv[i + 1] = Vector2(1.0, od)
		var ext := maxf(hw, off + aw)
		lo = Vector2(minf(lo.x, minf(st.x, bw.x) - ext), minf(lo.y, minf(st.z, bw.z) - ext))
		hi = Vector2(maxf(hi.x, maxf(st.x, bw.x) + ext), maxf(hi.y, maxf(st.z, bw.z) + ext))
	var idx := _indices().slice(0, (rows - 1) * ((COLS - 1) + 2) * 6)
	if live:
		_hull_foam(rows * ROW, head, spd_now, dk_now, idx)
	_arr[Mesh.ARRAY_VERTEX] = _v
	_arr[Mesh.ARRAY_COLOR] = _c
	_arr[Mesh.ARRAY_TEX_UV] = _uv
	_arr[Mesh.ARRAY_INDEX] = idx
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _arr)
	# world-space vertices: the box holds the whole trail plus the swell
	am.custom_aabb = AABB(Vector3(lo.x - 10.0, -4.0, lo.y - 10.0), Vector3(hi.x - lo.x + 20.0, 8.0, hi.y - lo.y + 20.0))


## White water pushed up along both sides of the hull from the stem back past amidships, wider
## and thicker the faster the boat goes. Vertices from `base` on; its quads go into `idx`.
func _hull_foam(base: int, head: Array, spd: float, dk: float, idx: PackedInt32Array) -> void:
	var rt: Vector3 = head[2]
	var L := boat.model.length
	var k := clampf((spd - 1.0) / 7.0, 0.0, 1.0)
	var od: float = _od[_od.size() - 1] if not _od.is_empty() else 0.0
	var ns := HULL_Z.size()
	for side in 2:
		var sd := 1.0 if side == 0 else -1.0
		for j in ns:
			var zf: float = HULL_Z[j]
			# hull half-width at the waterline: full abaft the shoulder, narrowing into the stem
			var t := clampf((zf + 0.42) / 0.3, 0.0, 1.0)
			var hw := _hw * pow(sin(t * PI * 0.5), 0.7) * 0.97
			var w := (0.25 + spd * 0.05) * (0.6 + 0.4 * t)
			var c := _xf * Vector3(sd * (hw + w * 0.35), 0.0, zf * L)
			c.y = 0.0
			var i := base + (side * ns + j) * 2
			_v[i] = c - rt * w
			_v[i + 1] = c + rt * w
			var col := Color(k * float(HULL_K[j]), 0.12, 0.5, dk)
			_c[i] = col
			_c[i + 1] = col
			# streaks slide aft along the hull as the water rushes past
			var v := od - zf * L
			_uv[i] = Vector2(0.0, v)
			_uv[i + 1] = Vector2(1.0, v)
			if j > 0:
				var a := i - 2
				# stations run aft to forward like the trail rows: same winding, faces up
				idx.append_array([a, i, i + 1, a, i + 1, a + 1])
