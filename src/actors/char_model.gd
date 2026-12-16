class_name CharModel
extends Node3D
## Procedural, skinned human. Mesh variants (build x clothing cut x hair style) are generated once
## and shared; colours, face and height vary per instance. Faces -Z. Uses the shared AnimLib.

enum Slot { SKIN, TOP, BOTTOM, SHOES, HAIR, FACE, ACCENT }
enum Top { TEE, LONG, TANK, JACKET }
enum Bottom { PANTS, SHORTS, SKIRT }
enum Hair { BALD, BUZZ, SHORT, LONG, BUN, CAP }

const BONES := [
	["hips", -1, Vector3(0, 0.98, 0)],
	["spine", 0, Vector3(0, 1.1, 0)],
	["chest", 1, Vector3(0, 1.27, 0)],
	["neck", 2, Vector3(0, 1.49, 0)],
	["head", 3, Vector3(0, 1.575, 0)],
	["upper_arm.R", 2, Vector3(0.185, 1.445, 0)],
	["lower_arm.R", 5, Vector3(0.195, 1.16, 0)],
	["hand.R", 6, Vector3(0.2, 0.915, 0)],
	["upper_arm.L", 2, Vector3(-0.185, 1.445, 0)],
	["lower_arm.L", 8, Vector3(-0.195, 1.16, 0)],
	["hand.L", 9, Vector3(-0.2, 0.915, 0)],
	["upper_leg.R", 0, Vector3(0.095, 0.945, 0)],
	["lower_leg.R", 11, Vector3(0.095, 0.52, 0)],
	["foot.R", 12, Vector3(0.095, 0.088, 0)],
	["upper_leg.L", 0, Vector3(-0.095, 0.945, 0)],
	["lower_leg.L", 14, Vector3(-0.095, 0.52, 0)],
	["foot.L", 15, Vector3(-0.095, 0.088, 0)],
]
enum B { HIPS, SPINE, CHEST, NECK, HEAD, UARM_R, LARM_R, HAND_R, UARM_L, LARM_L, HAND_L, ULEG_R, LLEG_R, FOOT_R, ULEG_L, LLEG_L, FOOT_L }

const SKIN_TONES := [Color(0.96, 0.8, 0.69), Color(0.9, 0.7, 0.56), Color(0.78, 0.57, 0.42), Color(0.64, 0.45, 0.32),
	Color(0.47, 0.32, 0.22), Color(0.33, 0.22, 0.15)]
const HAIR_COLS := [Color(0.05, 0.04, 0.035), Color(0.16, 0.1, 0.06), Color(0.3, 0.19, 0.1), Color(0.55, 0.4, 0.22),
	Color(0.75, 0.62, 0.4), Color(0.5, 0.5, 0.5), Color(0.42, 0.14, 0.07)]
const CLOTH_COLS := [Color(0.08, 0.08, 0.09), Color(0.92, 0.92, 0.9), Color(0.16, 0.22, 0.38), Color(0.5, 0.08, 0.1),
	Color(0.25, 0.35, 0.22), Color(0.55, 0.52, 0.45), Color(0.75, 0.6, 0.35), Color(0.2, 0.45, 0.65), Color(0.85, 0.45, 0.2),
	Color(0.6, 0.62, 0.66), Color(0.35, 0.18, 0.4), Color(0.95, 0.8, 0.3), Color(0.82, 0.42, 0.5), Color(0.12, 0.3, 0.3)]
const DENIM := [Color(0.18, 0.24, 0.38), Color(0.1, 0.13, 0.2), Color(0.3, 0.38, 0.52), Color(0.08, 0.08, 0.1), Color(0.55, 0.5, 0.42)]
const SHOE_COLS := [Color(0.06, 0.06, 0.06), Color(0.9, 0.9, 0.9), Color(0.35, 0.22, 0.12), Color(0.15, 0.2, 0.35)]
# offsets of each colour group in palette()
const PAL_SKIN := 0
const PAL_HAIR := 6
const PAL_CLOTH := 13
const PAL_SHOE := 32

## Textured, rigged characters (assets/characters, built by tools/npc). All share one atlas.
const NPC_COUNT := 20
const NPC_CIVILIANS := 17           # 17..19 wear police uniforms
const NPC_POLICE := [17, 18, 19]
const NPC_PLAYER := 12
const NPC_ATLAS := "res://assets/characters/npc_atlas.png"

static var _meshes := {}
static var _skin: Skin
static var _mat: ShaderMaterial
static var _mutex := Mutex.new()

var skeleton: Skeleton3D
var body: MeshInstance3D
var anim: AnimationPlayer
var look := {}


## Random appearance (deterministic for a seed). Keys: build, shape, top, bottom, hair, colours, face, height.
static func random_look(seed: int) -> Dictionary:
	var r := RandomNumberGenerator.new()
	r.seed = seed
	var fem := r.randf() < 0.5
	var lk := {}
	lk["shape"] = r.randf_range(0.65, 1.0) if fem else r.randf_range(0.0, 0.35)
	lk["build"] = [0, 1, 1, 1, 2][r.randi() % 5]
	lk["height"] = r.randf_range(0.94, 1.02) if fem else r.randf_range(0.98, 1.08)
	lk["top"] = [Top.TEE, Top.TEE, Top.LONG, Top.TANK, Top.JACKET][r.randi() % 5]
	lk["bottom"] = (Bottom.SKIRT if r.randf() < 0.35 else [Bottom.PANTS, Bottom.SHORTS][r.randi() % 2]) if fem else ([Bottom.PANTS, Bottom.PANTS, Bottom.SHORTS][r.randi() % 3])
	lk["hair"] = ([Hair.LONG, Hair.LONG, Hair.BUN, Hair.SHORT, Hair.CAP][r.randi() % 5]) if fem else ([Hair.SHORT, Hair.SHORT, Hair.BUZZ, Hair.BALD, Hair.CAP][r.randi() % 5])
	recolor(lk, r)
	lk["face"] = (r.randi() % 8) * 2 + (1 if fem else 0)
	# about half the people are characters from the textured NPC pack
	lk["npc"] = r.randi() % NPC_CIVILIANS if r.randf() < 0.55 else -1
	return lk


## Picks new colours for a look (keeps its cut). Stores both the colours and their indices in the
## shared palette (crowd instances carry palette indices instead of colours).
static func recolor(lk: Dictionary, r: RandomNumberGenerator) -> void:
	var si := r.randi() % SKIN_TONES.size()
	var hi := r.randi() % HAIR_COLS.size()
	var ti := r.randi() % CLOTH_COLS.size()
	var bi := (CLOTH_COLS.size() + r.randi() % DENIM.size()) if r.randf() < 0.6 else r.randi() % CLOTH_COLS.size()
	var shi := r.randi() % SHOE_COLS.size()
	var ai := r.randi() % CLOTH_COLS.size()
	lk["skin_i"] = PAL_SKIN + si
	lk["hair_i"] = PAL_HAIR + hi
	lk["top_i"] = PAL_CLOTH + ti
	lk["bottom_i"] = PAL_CLOTH + bi
	lk["shoe_i"] = PAL_SHOE + shi
	lk["accent_i"] = PAL_CLOTH + ai
	var pal := palette()
	lk["skin"] = pal[lk["skin_i"]]
	lk["hair_col"] = pal[lk["hair_i"]]
	lk["top_col"] = pal[lk["top_i"]]
	lk["bottom_col"] = pal[lk["bottom_i"]]
	lk["shoe_col"] = pal[lk["shoe_i"]]
	lk["accent_col"] = pal[lk["accent_i"]]


## Every colour a generated person can wear, in one list: skin tones, hair, cloth (+ denim), shoes.
static func palette() -> PackedColorArray:
	var pal := PackedColorArray()
	pal.append_array(PackedColorArray(SKIN_TONES))
	pal.append_array(PackedColorArray(HAIR_COLS))
	pal.append_array(PackedColorArray(CLOTH_COLS))
	pal.append_array(PackedColorArray(DENIM))
	pal.append_array(PackedColorArray(SHOE_COLS))
	return pal


## Skin matrices (bone global pose x inverse bind) of an animation clip at time t.
static func skin_matrices(anim: Animation, t: float) -> Array[Transform3D]:
	var nb := BONES.size()
	var skin_m: Array[Transform3D] = []
	var glob: Array[Transform3D] = []
	glob.resize(nb)
	skin_m.resize(nb)
	for i in nb:
		var b: Array = BONES[i]
		var parent: int = b[1]
		var g: Vector3 = b[2]
		var pos := g - ((BONES[parent][2] as Vector3) if parent >= 0 else Vector3.ZERO)
		var rot := Quaternion.IDENTITY
		var tr := anim.find_track(NodePath("Skeleton3D:" + String(b[0])), Animation.TYPE_ROTATION_3D)
		if tr >= 0:
			rot = anim.rotation_track_interpolate(tr, t)
		var tp := anim.find_track(NodePath("Skeleton3D:" + String(b[0])), Animation.TYPE_POSITION_3D)
		if tp >= 0:
			pos = anim.position_track_interpolate(tp, t)
		var local := Transform3D(Basis(rot), pos)
		glob[i] = local if parent < 0 else glob[parent] * local
		skin_m[i] = glob[i] * Transform3D(Basis.IDENTITY, -g)
	return skin_m


func setup(lk: Dictionary) -> void:
	look = lk
	_init_shared()
	skeleton = Skeleton3D.new()
	skeleton.name = "Skeleton3D"
	for i in BONES.size():
		var b: Array = BONES[i]
		skeleton.add_bone(b[0])
		var parent: int = b[1]
		var pos: Vector3 = b[2]
		if parent >= 0:
			skeleton.set_bone_parent(i, parent)
			pos -= (BONES[parent][2] as Vector3)
		skeleton.set_bone_rest(i, Transform3D(Basis.IDENTITY, pos))
	skeleton.reset_bone_poses()
	add_child(skeleton)
	body = MeshInstance3D.new()
	body.name = "Body"
	body.mesh = mesh_for(lk)
	body.skin = _skin
	body.material_override = _mat
	skeleton.add_child(body)
	body.skeleton = NodePath("..")
	apply_colors()
	var hs: float = lk.get("height", 1.0)
	scale = Vector3(hs, hs, hs)
	anim = AnimationPlayer.new()
	anim.name = "Anim"
	add_child(anim)
	anim.root_node = NodePath("..")
	anim.add_animation_library("", AnimLib.get_library())
	anim.play("idle")


func apply_colors() -> void:
	var lk := look
	body.set_instance_shader_parameter("skin_col", lk.get("skin", SKIN_TONES[2]))
	body.set_instance_shader_parameter("top_col", lk.get("top_col", CLOTH_COLS[2]))
	body.set_instance_shader_parameter("bottom_col", lk.get("bottom_col", DENIM[0]))
	body.set_instance_shader_parameter("shoe_col", lk.get("shoe_col", Color(0.1, 0.1, 0.1)))
	body.set_instance_shader_parameter("hair_col", lk.get("hair_col", HAIR_COLS[1]))
	body.set_instance_shader_parameter("accent_col", lk.get("accent_col", CLOTH_COLS[3]))
	body.set_instance_shader_parameter("face_idx", float(lk.get("face", 0)))


## Change clothing/hair (rebuilds the mesh variant if the cut changes).
func restyle(lk: Dictionary) -> void:
	look = lk
	body.mesh = mesh_for(lk)
	apply_colors()
	var hs: float = lk.get("height", 1.0)
	scale = Vector3(hs, hs, hs)


func play(clip: String, blend := 0.2, speed := 1.0) -> void:
	if anim.current_animation != clip:
		anim.play(clip, blend)
	anim.speed_scale = speed


static func _init_shared() -> void:
	_mutex.lock()
	if _skin == null:
		_skin = Skin.new()
		for i in BONES.size():
			var g: Vector3 = BONES[i][2]
			_skin.add_named_bind(BONES[i][0], Transform3D(Basis.IDENTITY, -g))
		_mat = ShaderMaterial.new()
		_mat.shader = load("res://src/shaders/character.gdshader")
		_mat.set_shader_parameter("faces", Mats.tex_faces)
		_mat.set_shader_parameter("noise_tex", Mats.tex_noise)
		_mat.set_shader_parameter("npc_atlas", load(NPC_ATLAS))
	_mutex.unlock()


## Mesh-variant key: the NPC pack index, or the procedural cut.
static func shape_key(lk: Dictionary) -> String:
	var npc := int(lk.get("npc", -1))
	if npc >= 0:
		return "npc%d" % npc
	return "%d|%d|%d|%d|%d" % [lk.get("build", 1), int(float(lk.get("shape", 0.0)) * 4.0 + 0.5), lk.get("top", 0), lk.get("bottom", 0), lk.get("hair", 2)]


static func mesh_for(lk: Dictionary) -> ArrayMesh:
	var key := shape_key(lk)
	_mutex.lock()
	var m: ArrayMesh = _meshes.get(key)
	_mutex.unlock()
	if m:
		return m
	var npc := int(lk.get("npc", -1))
	m = load("res://assets/characters/npc_%02d.res" % npc) if npc >= 0 else _build_mesh(lk)
	_mutex.lock()
	_meshes[key] = m
	_mutex.unlock()
	return m


## Static (unskinned) copy of a look's mesh frozen in one frame of an animation clip. Seated NPC
## drivers and riders use these: no skeleton or animation player, one cheap draw call each.
static var _baked := {}

static func baked(lk: Dictionary, clip: String, t := 0.0) -> ArrayMesh:
	var key := "%s|%s" % [shape_key(lk), clip]
	_mutex.lock()
	var m: ArrayMesh = _baked.get(key)
	_mutex.unlock()
	if m:
		return m
	var src := mesh_for(lk)
	var arr: Array = src.get_meta("arr0") if src.has_meta("arr0") else src.surface_get_arrays(0)
	var skin_m := skin_matrices(AnimLib.get_library().get_animation(clip), t)
	var sv: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var sn: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
	var ov := PackedVector3Array()
	var on := PackedVector3Array()
	ov.resize(sv.size())
	on.resize(sv.size())
	for k in sv.size():
		var p := Vector3.ZERO
		var nr := Vector3.ZERO
		for j in 4:
			var w := weights[k * 4 + j]
			if w <= 0.0:
				continue
			var xf := skin_m[bones[k * 4 + j]]
			p += (xf * sv[k]) * w
			nr += (xf.basis * sn[k]) * w
		ov[k] = p
		on[k] = nr.normalized()
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = ov
	out[Mesh.ARRAY_NORMAL] = on
	out[Mesh.ARRAY_TEX_UV] = arr[Mesh.ARRAY_TEX_UV]
	out[Mesh.ARRAY_COLOR] = arr[Mesh.ARRAY_COLOR]
	out[Mesh.ARRAY_INDEX] = arr[Mesh.ARRAY_INDEX]
	m = ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
	_mutex.lock()
	if _baked.has(key):
		m = _baked[key]
	else:
		_baked[key] = m
	_mutex.unlock()
	return m


## Material shared by every character (skinned or baked).
static func material() -> ShaderMaterial:
	_init_shared()
	return _mat


## Applies a look's colours to any geometry instance using the character material.
static func paint_instance(gi: GeometryInstance3D, lk: Dictionary) -> void:
	gi.set_instance_shader_parameter("skin_col", lk.get("skin", SKIN_TONES[2]))
	gi.set_instance_shader_parameter("top_col", lk.get("top_col", CLOTH_COLS[2]))
	gi.set_instance_shader_parameter("bottom_col", lk.get("bottom_col", DENIM[0]))
	gi.set_instance_shader_parameter("shoe_col", lk.get("shoe_col", Color(0.1, 0.1, 0.1)))
	gi.set_instance_shader_parameter("hair_col", lk.get("hair_col", HAIR_COLS[1]))
	gi.set_instance_shader_parameter("accent_col", lk.get("accent_col", CLOTH_COLS[3]))
	gi.set_instance_shader_parameter("face_idx", float(lk.get("face", 0)))


# ------------------------------------------------------------------ geometry
class SkinMesh:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var col := PackedColorArray()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var idx := PackedInt32Array()

	func vert(p: Vector3, nr: Vector3, t: Vector2, slot: int, b: Array) -> int:
		v.append(p)
		n.append(nr.normalized())
		uv.append(t)
		col.append(Color(slot / 255.0, 0, 0, 1))
		# b = [bone, weight, bone, weight, ...] up to 4
		var tot := 0.0
		for k in range(1, b.size(), 2):
			tot += float(b[k])
		for k in 4:
			if k * 2 < b.size():
				bones.append(int(b[k * 2]))
				weights.append(float(b[k * 2 + 1]) / tot)
			else:
				bones.append(0)
				weights.append(0.0)
		return v.size() - 1

	func tri(a: int, b: int, c: int) -> void:
		# outward winding check against average normal
		var f := (v[c] - v[a]).cross(v[b] - v[a])
		if f.dot(n[a] + n[b] + n[c]) >= 0.0:
			idx.append_array(PackedInt32Array([a, b, c]))
		else:
			idx.append_array(PackedInt32Array([a, c, b]))

	func commit() -> ArrayMesh:
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_NORMAL] = n
		arr[Mesh.ARRAY_TEX_UV] = uv
		arr[Mesh.ARRAY_COLOR] = col
		arr[Mesh.ARRAY_BONES] = bones
		arr[Mesh.ARRAY_WEIGHTS] = weights
		arr[Mesh.ARRAY_INDEX] = idx
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		m.custom_aabb = AABB(Vector3(-0.8, -0.3, -0.8), Vector3(1.6, 2.4, 1.6))
		m.set_meta("arr0", arr)
		return m


## Tube between two points made of rings; slot and bone weights per ring (no vertex sharing between
## segments so slots can change from one segment to the next).
static func _tube(sm: SkinMesh, a: Vector3, b: Vector3, rings: Array, seg: int, flat_z := 1.0) -> void:
	# rings: [t, radius, slot, weights-array] ascending t
	var axis := (b - a).normalized()
	var ref := Vector3.FORWARD if absf(axis.z) < 0.9 else Vector3.RIGHT
	var x := axis.cross(ref).normalized()
	var z := x.cross(axis).normalized()
	for k in rings.size() - 1:
		var r0: Array = rings[k]
		var r1: Array = rings[k + 1]
		var slot: int = r0[2]
		var base := sm.v.size()
		for rr: Array in [r0, r1]:
			var c := a.lerp(b, rr[0])
			for s in seg + 1:
				var ang := TAU * s / seg
				var d := x * cos(ang) + z * sin(ang) * flat_z
				sm.vert(c + d * float(rr[1]), d, Vector2(float(s) / seg, rr[0]), slot, rr[3])
		for s in seg:
			sm.tri(base + s, base + s + 1, base + seg + 1 + s + 1)
			sm.tri(base + s, base + seg + 1 + s + 1, base + seg + 1 + s)


## Ellipsoid (optionally partial in latitude per azimuth) with per-vertex callback for slot/weights.
static func _ellipsoid(sm: SkinMesh, c: Vector3, r: Vector3, rings: int, seg: int, info: Callable, phi_max := Callable()) -> void:
	var base := sm.v.size()
	for j in rings + 1:
		for s in seg + 1:
			var th := TAU * s / seg
			var pm := PI if not phi_max.is_valid() else float(phi_max.call(th))
			var phi := pm * float(j) / rings
			var d := Vector3(sin(phi) * sin(th), cos(phi), -sin(phi) * cos(th))
			var p := c + d * r
			var nr := Vector3(d.x / r.x, d.y / r.y, d.z / r.z)
			var res: Array = info.call(p, nr, d)
			sm.vert(res[0], res[1], res[2], res[3], res[4])
	for j in rings:
		for s in seg:
			var i0 := base + j * (seg + 1) + s
			var i1 := i0 + seg + 1
			sm.tri(i0, i0 + 1, i1 + 1)
			sm.tri(i0, i1 + 1, i1)


static func _lerp_w(b0: int, b1: int, t: float) -> Array:
	t = clampf(t, 0.0, 1.0)
	return [b0, 1.0 - t, b1, t]


static func _build_mesh(lk: Dictionary) -> ArrayMesh:
	var sm := SkinMesh.new()
	var build: int = lk.get("build", 1)
	var shp: float = round(float(lk.get("shape", 0.0)) * 4.0) / 4.0   # 0 = broad shoulders .. 1 = curvy
	var top: int = lk.get("top", Top.TEE)
	var bottom: int = lk.get("bottom", Bottom.PANTS)
	var hair: int = lk.get("hair", Hair.SHORT)
	var bw: float = [0.9, 1.0, 1.16][build]
	var belly: float = [0.0, 0.006, 0.035][build]

	# ---- torso: loft of ellipses [y, half width, half depth, z offset]
	var secs := [
		[0.84, 0.125, 0.092, 0.0],
		[0.92, 0.158 + 0.016 * shp, 0.108, 0.004],
		[1.0, 0.152 + 0.01 * shp, 0.104, 0.0],
		[1.08, 0.142 - 0.016 * shp, 0.098 + belly, -belly * 0.6],
		[1.18, 0.15 - 0.008 * shp, 0.104 + belly * 0.7, -belly * 0.4],
		[1.28, 0.165 - 0.006 * shp, 0.112 + 0.012 * shp, -0.008 * shp],
		[1.38, 0.178 - 0.016 * shp, 0.104, 0.0],
		[1.45, 0.152 - 0.012 * shp, 0.084, 0.006],
		[1.49, 0.07, 0.056, 0.008],
	]
	var waist_y := 1.02
	var seg := 14
	var jacket := top == Top.JACKET
	for k in secs.size() - 1:
		var s0: Array = secs[k]
		var s1: Array = secs[k + 1]
		var slot := Slot.BOTTOM if float(s1[0]) <= waist_y + 0.001 else Slot.TOP
		if top == Top.TANK and float(s0[0]) >= 1.38:
			slot = Slot.SKIN
		var base := sm.v.size()
		for ss: Array in [s0, s1]:
			var y: float = ss[0]
			var w: float = ss[1] * (bw if y < 1.47 else 1.0)
			var d: float = ss[2] * (bw if y < 1.47 else 1.0)
			if jacket and y > 0.95 and y < 1.47:
				w += 0.012
				d += 0.012
			var wts: Array
			if y < 0.98:
				wts = [B.HIPS, 1.0]
			elif y < 1.13:
				wts = _lerp_w(B.HIPS, B.SPINE, (y - 0.98) / 0.15)
			elif y < 1.27:
				wts = _lerp_w(B.SPINE, B.CHEST, (y - 1.13) / 0.14)
			elif y < 1.46:
				wts = [B.CHEST, 1.0]
			else:
				wts = _lerp_w(B.CHEST, B.NECK, 0.5)
			for s in seg + 1:
				var a := TAU * s / seg
				var dir := Vector3(sin(a), 0.0, -cos(a))
				var p := Vector3(dir.x * w, y, dir.z * d + float(ss[3]))
				# shoulders get weight from the upper arms near the armpits
				var ww := wts
				if y >= 1.36 and absf(dir.x) > 0.8:
					var bone := B.UARM_R if dir.x > 0.0 else B.UARM_L
					ww = [B.CHEST, 0.7, bone, 0.3]
				sm.vert(p, Vector3(dir.x / w, 0.15, dir.z / d), Vector2(float(s) / seg, y), slot, ww)
		for s in seg:
			sm.tri(base + s, base + s + 1, base + seg + 2 + s)
			sm.tri(base + s, base + seg + 2 + s, base + seg + 1 + s)
	# shoulder caps (close the top of the torso)
	_tube(sm, Vector3(0, 1.45, 0.004), Vector3(0, 1.62, 0.01), [[0.0, 0.056, Slot.SKIN, [B.NECK, 1.0]], [0.55, 0.05, Slot.SKIN, [B.NECK, 0.5, B.HEAD, 0.5]], [1.0, 0.045, Slot.SKIN, [B.HEAD, 1.0]]], 10)

	# ---- head
	var head_c := Vector3(0, 1.668, 0.0)
	var head_r := Vector3(0.086, 0.113, 0.1)
	_ellipsoid(sm, head_c, head_r, 12, 16, func(p: Vector3, nr: Vector3, d: Vector3) -> Array:
		var q := p
		# jaw / chin shaping and a nose
		if d.y < 0.0:
			q.x = head_c.x + (q.x - head_c.x) * lerpf(1.0, 0.72, smoothstep(0.0, -0.9, d.y))
			q.z = head_c.z + (q.z - head_c.z) * lerpf(1.0, 0.85, smoothstep(0.2, -0.9, d.y) * smoothstep(0.0, 1.0, d.z + 0.6))
		var nose := exp(-pow(d.x / 0.16, 2.0) - pow((d.y + 0.18) / 0.22, 2.0)) * smoothstep(-0.6, -0.95, d.z)
		q.z -= nose * 0.022
		var uvf := Vector2(0.5 + (q.x - head_c.x) / 0.172, (head_c.y + 0.072 - q.y) / 0.19)
		if d.z > -0.15:
			uvf = Vector2(-1.0, -1.0)
		return [q, nr, uvf, Slot.FACE, [B.HEAD, 1.0]])
	for sd: float in [-1.0, 1.0]:
		_ellipsoid(sm, head_c + Vector3(sd * 0.086, -0.005, 0.008), Vector3(0.014, 0.03, 0.02), 4, 6, func(p: Vector3, nr: Vector3, _d: Vector3) -> Array:
			return [p, nr, Vector2.ZERO, Slot.SKIN, [B.HEAD, 1.0]])

	# ---- hair
	if hair != Hair.BALD:
		var hc := head_c + Vector3(0, 0.006, 0.004)
		var hr := head_r + Vector3(0.008, 0.008, 0.008)
		if hair == Hair.BUZZ:
			hr = head_r + Vector3(0.003, 0.003, 0.003)
		var front_cut := 0.95 if hair != Hair.CAP else 1.25
		var back_cut := 2.05 if hair == Hair.LONG else 1.75
		var phi_fn := func(th: float) -> float:
			var f := cos(th)   # 1 = front (-Z), -1 = back
			return lerpf(back_cut, front_cut, f * 0.5 + 0.5) - 0.18 * pow(sin(th), 2.0) * (1.0 if f > 0.0 else -0.4)
		_ellipsoid(sm, hc, hr, 7, 16, func(p: Vector3, nr: Vector3, _d: Vector3) -> Array:
			return [p, nr, Vector2(atan2(p.x, p.z) * 0.5, p.y * 4.0), Slot.HAIR, [B.HEAD, 1.0]], phi_fn)
		if hair == Hair.LONG:
			# hair falling to the shoulders at the back
			var rings := [[0.0, 0.098, Slot.HAIR, [B.HEAD, 1.0]], [0.5, 0.104, Slot.HAIR, [B.HEAD, 0.5, B.NECK, 0.5]], [1.0, 0.11, Slot.HAIR, [B.NECK, 0.6, B.CHEST, 0.4]]]
			_half_tube(sm, hc + Vector3(0, -0.01, 0.012), hc + Vector3(0, -0.24, 0.045), rings, 10)
		elif hair == Hair.BUN:
			_ellipsoid(sm, hc + Vector3(0, 0.07, 0.085), Vector3(0.042, 0.04, 0.042), 5, 8, func(p: Vector3, nr: Vector3, _d: Vector3) -> Array:
				return [p, nr, Vector2(p.x, p.y) * 8.0, Slot.HAIR, [B.HEAD, 1.0]])
		elif hair == Hair.CAP:
			_ellipsoid(sm, hc + Vector3(0, 0.02, 0.0), hr + Vector3(0.006, -0.02, 0.006), 6, 16, func(p: Vector3, nr: Vector3, _d: Vector3) -> Array:
				return [p, nr, Vector2.ZERO, Slot.ACCENT, [B.HEAD, 1.0]], func(_th: float) -> float: return 1.45)
			# brim
			var bc := hc + Vector3(0, 0.035, -0.12)
			var bi := sm.v.size()
			for q in [Vector3(-0.08, 0, 0.04), Vector3(0.08, 0, 0.04), Vector3(0.07, -0.012, -0.05), Vector3(-0.07, -0.012, -0.05)]:
				sm.vert(bc + q, Vector3.UP, Vector2.ZERO, Slot.ACCENT, [B.HEAD, 1.0])
			sm.tri(bi, bi + 1, bi + 2)
			sm.tri(bi, bi + 2, bi + 3)
			for q in [Vector3(-0.08, -0.004, 0.04), Vector3(0.08, -0.004, 0.04), Vector3(0.07, -0.016, -0.05), Vector3(-0.07, -0.016, -0.05)]:
				sm.vert(bc + q, Vector3.DOWN, Vector2.ZERO, Slot.ACCENT, [B.HEAD, 1.0])
			sm.tri(bi + 4, bi + 5, bi + 6)
			sm.tri(bi + 4, bi + 6, bi + 7)

	# ---- arms
	for sd: float in [1.0, -1.0]:
		var ua := B.UARM_R if sd > 0.0 else B.UARM_L
		var la := B.LARM_R if sd > 0.0 else B.LARM_L
		var hd := B.HAND_R if sd > 0.0 else B.HAND_L
		var sh := Vector3(0.185 * sd * (1.0 if build < 2 else 1.06), 1.445, 0.0)
		var el := Vector3(0.195 * sd * (1.0 if build < 2 else 1.06), 1.16, 0.0)
		var wr := Vector3(0.2 * sd * (1.0 if build < 2 else 1.06), 0.915, 0.0)
		var ar: float = 0.06 * (bw * 0.9 + 0.1)
		var sleeve_slot := Slot.TOP if top != Top.TANK else Slot.SKIN
		var cut := 0.55 if top == Top.TEE else (1.0 if top in [Top.LONG, Top.JACKET] else 0.0)
		var up_rings := [[0.0, ar * 1.05, sleeve_slot if cut > 0.0 else Slot.SKIN, [B.CHEST, 0.4, ua, 0.6]]]
		if cut > 0.0 and cut < 1.0:
			up_rings.append([cut, ar * 0.95 + (0.006 if top == Top.TEE else 0.0), Slot.SKIN, [ua, 1.0]])
		up_rings.append([1.0, ar * 0.8, Slot.SKIN if cut < 1.0 else sleeve_slot, [ua, 0.5, la, 0.5]])
		if top == Top.TEE:
			up_rings[0][2] = Slot.TOP
		_tube(sm, sh, el, up_rings, 9)
		var fs := Slot.TOP if cut >= 1.0 else Slot.SKIN
		_tube(sm, el, wr, [[0.0, ar * 0.8, fs, [ua, 0.5, la, 0.5]], [0.85, ar * 0.62, fs, [la, 1.0]], [1.0, ar * 0.58, Slot.SKIN, [la, 0.5, hd, 0.5]]], 9)
		# deltoid: rounds the shoulder
		var dslot := Slot.SKIN if top == Top.TANK else Slot.TOP
		_ellipsoid(sm, Vector3(0.168 * sd * (1.0 if build < 2 else 1.06), 1.418, 0.0), Vector3(0.068, 0.07, 0.068) * (bw * 0.6 + 0.4), 5, 9, func(p: Vector3, nr: Vector3, _d: Vector3) -> Array:
			return [p, nr, Vector2.ZERO, dslot, [B.CHEST, 0.45, ua, 0.55]])
		# hand
		_ellipsoid(sm, wr + Vector3(0.004 * sd, -0.07, -0.006), Vector3(0.026, 0.07, 0.045), 5, 8, func(p: Vector3, nr: Vector3, _d: Vector3) -> Array:
			return [p, nr, Vector2.ZERO, Slot.SKIN, [hd, 1.0]])

	# ---- legs
	for sd: float in [1.0, -1.0]:
		var ul := B.ULEG_R if sd > 0.0 else B.ULEG_L
		var ll := B.LLEG_R if sd > 0.0 else B.LLEG_L
		var ft := B.FOOT_R if sd > 0.0 else B.FOOT_L
		var hip := Vector3(0.095 * sd, 0.95, 0.0)
		var kn := Vector3(0.095 * sd, 0.52, 0.0)
		var an := Vector3(0.095 * sd, 0.09, 0.0)
		var lr: float = 0.094 * bw
		var leg_slot := Slot.BOTTOM if bottom == Bottom.PANTS else Slot.SKIN
		var up := [[0.0, lr, Slot.BOTTOM, [B.HIPS, 0.5, ul, 0.5]]]
		if bottom == Bottom.SHORTS:
			up.append([0.62, lr * 0.8, Slot.SKIN, [ul, 1.0]])
		elif bottom == Bottom.SKIRT:
			up[0][2] = Slot.SKIN
		up.append([1.0, lr * 0.64, leg_slot, [ul, 0.5, ll, 0.5]])
		if bottom == Bottom.PANTS:
			up[0][2] = Slot.BOTTOM
		_tube(sm, hip, kn, up, 10)
		_tube(sm, kn, an, [[0.0, lr * 0.64, leg_slot, [ul, 0.5, ll, 0.5]], [0.3, lr * 0.62, leg_slot, [ll, 1.0]], [1.0, lr * (0.48 if bottom == Bottom.PANTS else 0.44), Slot.SHOES, [ll, 0.6, ft, 0.4]]], 10)
		# shoe
		var sc := Vector3(0.095 * sd, 0.05, -0.045)
		_ellipsoid(sm, sc, Vector3(0.048, 0.055, 0.125), 6, 10, func(p: Vector3, nr: Vector3, _d: Vector3) -> Array:
			var q := p
			if q.y < 0.012:
				q.y = 0.0
				nr = Vector3.DOWN
			return [q, nr, Vector2.ZERO, Slot.SHOES, [ft, 1.0]])

	# ---- skirt
	if bottom == Bottom.SKIRT:
		var rings := [[0.0, 1.0, Slot.BOTTOM, [B.HIPS, 1.0]], [1.0, 1.35, Slot.BOTTOM, [B.HIPS, 0.4, B.ULEG_R, 0.3, B.ULEG_L, 0.3]]]
		var base := sm.v.size()
		for rr: Array in rings:
			var y := lerpf(1.04, 0.58, rr[0])
			for s in seg + 1:
				var a := TAU * s / seg
				var dir := Vector3(sin(a), 0.0, -cos(a))
				var w: float = 0.155 * bw * float(rr[1])
				var d: float = 0.11 * bw * float(rr[1])
				var wts: Array = rr[3]
				if float(rr[0]) > 0.5:
					wts = [B.HIPS, 0.45, B.ULEG_R if dir.x > 0.0 else B.ULEG_L, 0.55]
				sm.vert(Vector3(dir.x * w, y, dir.z * d), dir + Vector3(0, 0.25, 0), Vector2(float(s) / seg, y), Slot.BOTTOM, wts)
		for s in seg:
			sm.tri(base + s, base + s + 1, base + seg + 2 + s)
			sm.tri(base + s, base + seg + 2 + s, base + seg + 1 + s)
	return sm.commit()


## Back half of a tube (long hair).
static func _half_tube(sm: SkinMesh, a: Vector3, b: Vector3, rings: Array, seg: int) -> void:
	var base := sm.v.size()
	for rr: Array in rings:
		var c := a.lerp(b, rr[0])
		for s in seg + 1:
			var ang := lerpf(-PI * 0.62, PI * 0.62, float(s) / seg)
			var d := Vector3(sin(ang), 0.0, cos(ang))
			sm.vert(c + d * Vector3(float(rr[1]), 1.0, float(rr[1]) * 0.75), d, Vector2(float(s) / seg, rr[0]), rr[2], rr[3])
	for k in rings.size() - 1:
		for s in seg:
			var i0 := base + k * (seg + 1) + s
			var i1 := i0 + seg + 1
			sm.tri(i0, i0 + 1, i1 + 1)
			sm.tri(i0, i1 + 1, i1)
