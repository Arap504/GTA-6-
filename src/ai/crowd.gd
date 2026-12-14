class_name Crowd
extends RefCounted
## GPU-skinned crowds. Every frame of the clips pedestrians use is baked once into a small texture
## of bone matrices (3 texels per bone, one row per frame). A pedestrian is then one MultiMesh
## instance whose custom data names two frame rows and a blend factor, so a whole street of people
## costs a few draw calls and no per-character skeleton, animation player or CPU skinning.
## Instance colour carries palette indices (skin, hair, clothes, shoes, face, carried props).

enum C { IDLE, WALK, WALK_PHONE, JOG, RUN, SIT, PHONE_TALK, PHONE_TEXT, TALK, WAVE, COWER, HANDS_UP, KNOCKED, LEAN, FALL, PUNCH }
const CLIP_NAMES := ["idle", "walk", "walk_phone", "jog", "run", "sit", "phone_talk", "phone_text", "talk", "wave",
	"cower", "hands_up", "knocked", "lean", "fall", "punch"]
const CLIP_FRAMES := [24, 20, 20, 16, 14, 12, 18, 12, 32, 16, 10, 8, 2, 16, 12, 8]
const PROP_PHONE := 1
const PROP_BAG := 2
const MESH_AABB := AABB(Vector3(-1.1, -0.2, -1.3), Vector3(2.2, 2.3, 2.6))

static var row0 := PackedInt32Array()
static var frames := PackedInt32Array()
static var length := PackedFloat32Array()
static var looped := PackedByteArray()
static var _img: Image
static var _tex: ImageTexture
static var _mat: ShaderMaterial
static var _meshes := {}
static var _mutex := Mutex.new()


## Bakes the bone-matrix texture (CPU side; safe to call from a worker thread).
static func build_anim() -> void:
	_mutex.lock()
	if _img != null:
		_mutex.unlock()
		return
	var lib := AnimLib.get_library()
	var nb := CharModel.BONES.size()
	var w := nb * 3
	var total := 0
	var r0 := PackedInt32Array()
	var fr := PackedInt32Array()
	var ln := PackedFloat32Array()
	var lp := PackedByteArray()
	for c in CLIP_NAMES.size():
		r0.append(total)
		fr.append(CLIP_FRAMES[c])
		total += CLIP_FRAMES[c]
	var data := PackedFloat32Array()
	data.resize(w * total * 4)
	for c in CLIP_NAMES.size():
		var anim := lib.get_animation(CLIP_NAMES[c])
		var n: int = CLIP_FRAMES[c]
		var is_loop := anim.loop_mode != Animation.LOOP_NONE
		ln.append(anim.length)
		lp.append(1 if is_loop else 0)
		for f in n:
			var t := anim.length * (float(f) / n if is_loop else float(f) / (n - 1))
			var mats := CharModel.skin_matrices(anim, t)
			var base := (r0[c] + f) * w * 4
			for b in nb:
				var xf := mats[b]
				var bs := xf.basis
				var o := base + b * 12
				# rows of the 3x4 matrix
				data[o + 0] = bs.x.x
				data[o + 1] = bs.y.x
				data[o + 2] = bs.z.x
				data[o + 3] = xf.origin.x
				data[o + 4] = bs.x.y
				data[o + 5] = bs.y.y
				data[o + 6] = bs.z.y
				data[o + 7] = xf.origin.y
				data[o + 8] = bs.x.z
				data[o + 9] = bs.y.z
				data[o + 10] = bs.z.z
				data[o + 11] = xf.origin.z
	var img := Image.create_from_data(w, total, false, Image.FORMAT_RGBAF, data.to_byte_array())
	img.convert(Image.FORMAT_RGBAH)
	row0 = r0
	frames = fr
	length = ln
	looped = lp
	_img = img
	_mutex.unlock()


## Frame rows and blend for a clip at time t: Vector3(row_a, row_b, blend).
static func sample(clip: int, t: float) -> Vector3:
	var n := frames[clip]
	if looped[clip] == 1:
		var f := fposmod(t / length[clip], 1.0) * n
		var a := mini(int(f), n - 1)
		return Vector3(row0[clip] + a, row0[clip] + (a + 1) % n, f - a)
	var g := clampf(t / length[clip], 0.0, 1.0) * (n - 1)
	var b := mini(int(g), n - 2)
	return Vector3(row0[clip] + b, row0[clip] + b + 1, g - b)


## Nearest single frame row of a clip at time t (used while cross-fading between clips).
static func row_at(clip: int, t: float) -> int:
	var v := sample(clip, t)
	return int(v.x) if v.z < 0.5 else int(v.y)


## Shared material (main thread: creates the GPU texture).
static func material() -> ShaderMaterial:
	if _mat != null:
		return _mat
	build_anim()
	_tex = ImageTexture.create_from_image(_img)
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://src/shaders/crowd.gdshader")
	_mat.set_shader_parameter("bone_tex", _tex)
	_mat.set_shader_parameter("faces", Mats.tex_faces)
	_mat.set_shader_parameter("noise_tex", Mats.tex_noise)
	var pal := CharModel.palette()
	var lin := PackedColorArray()
	for c in pal:
		lin.append(c.srgb_to_linear())
	_mat.set_shader_parameter("pal", lin)
	return _mat


## Instance colour for a look: palette indices packed so that every channel stays an exact
## integer below 2048 (instance data can be stored as half floats).
static func pack(lk: Dictionary, props: int) -> Color:
	return Color(float(int(lk.get("skin_i", 2)) + 40 * int(lk.get("hair_i", 7))),
		float(int(lk.get("top_i", 15)) + 40 * int(lk.get("bottom_i", 27))),
		float(int(lk.get("shoe_i", 32)) + 40 * int(lk.get("accent_i", 16))),
		float(int(lk.get("face", 0)) + 16 * props))


static func mesh_key(lk: Dictionary) -> String:
	return "%d|%d|%d|%d|%d" % [lk.get("build", 1), int(float(lk.get("shape", 0.0)) * 4.0 + 0.5), lk.get("top", 0), lk.get("bottom", 0), lk.get("hair", 2)]


## Crowd version of a look's mesh: bone indices / weight / material slot in CUSTOM0 instead of a
## skin, plus a phone (right hand) and a shopping bag (left hand) that instances switch on.
static func mesh_for(lk: Dictionary) -> ArrayMesh:
	var key := mesh_key(lk)
	_mutex.lock()
	var m: ArrayMesh = _meshes.get(key)
	_mutex.unlock()
	if m != null:
		return m
	var src := CharModel.mesh_for(lk)
	var arr: Array = src.get_meta("arr0")
	var sv: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var sn: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var suv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var scol: PackedColorArray = arr[Mesh.ARRAY_COLOR]
	var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
	var wts: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
	var v := sv.duplicate()
	var n := sn.duplicate()
	var uv := suv.duplicate()
	var idx: PackedInt32Array = (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).duplicate()
	var cu := PackedFloat32Array()
	cu.resize(sv.size() * 4)
	for k in sv.size():
		# two strongest influences
		var b0 := 0
		var w0 := -1.0
		var b1 := 0
		var w1 := 0.0
		for j in 4:
			var ww := wts[k * 4 + j]
			if ww > w0:
				b1 = b0
				w1 = maxf(w0, 0.0)
				b0 = bones[k * 4 + j]
				w0 = ww
			elif ww > w1:
				b1 = bones[k * 4 + j]
				w1 = ww
		var tot := w0 + w1
		cu[k * 4] = b0
		cu[k * 4 + 1] = b1 if w1 > 0.0 else b0
		cu[k * 4 + 2] = w0 / tot if tot > 0.0 else 1.0
		cu[k * 4 + 3] = roundf(scol[k].r * 255.0)
	# phone in front of the right palm (screen faces forward in the bind pose -> up when texting)
	var hr: Vector3 = CharModel.BONES[CharModel.B.HAND_R][2]
	_box(v, n, uv, cu, idx, hr + Vector3(-0.012, -0.1, -0.036), Vector3(0.034, 0.07, 0.0055), CharModel.B.HAND_R, 8, PROP_PHONE, true)
	# shopping bag hanging from the left hand
	var hl: Vector3 = CharModel.BONES[CharModel.B.HAND_L][2]
	_box(v, n, uv, cu, idx, hl + Vector3(-0.03, -0.34, 0.0), Vector3(0.055, 0.16, 0.15), CharModel.B.HAND_L, 6, PROP_BAG, false)
	_box(v, n, uv, cu, idx, hl + Vector3(-0.025, -0.15, 0.0), Vector3(0.006, 0.035, 0.07), CharModel.B.HAND_L, 6, PROP_BAG, false)
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = v
	out[Mesh.ARRAY_NORMAL] = n
	out[Mesh.ARRAY_TEX_UV] = uv
	out[Mesh.ARRAY_CUSTOM0] = cu
	out[Mesh.ARRAY_INDEX] = idx
	m = ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	m.custom_aabb = MESH_AABB
	_mutex.lock()
	if _meshes.has(key):
		m = _meshes[key]
	else:
		_meshes[key] = m
	_mutex.unlock()
	return m


## Axis-aligned box (bind pose) rigidly attached to one bone. `screen`: the -Z face gets slot 9.
static func _box(v: PackedVector3Array, n: PackedVector3Array, uv: PackedVector2Array, cu: PackedFloat32Array,
		idx: PackedInt32Array, c: Vector3, h: Vector3, bone: int, slot: int, prop: int, screen: bool) -> void:
	var axes := [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD]
	for ax: Vector3 in axes:
		var t1 := Vector3(ax.y, ax.z, ax.x)
		var t2 := ax.cross(t1)
		var base := v.size()
		var sl := 9 if screen and ax == Vector3.FORWARD else slot
		for q: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			var p := ax + t1 * q.x + t2 * q.y
			v.append(c + p * h)
			n.append(ax)
			uv.append(q * 0.5 + Vector2(0.5, 0.5))
			cu.append_array(PackedFloat32Array([bone, bone, 1.0, sl + 16 * prop]))
		# outward winding
		var f := (v[base + 2] - v[base]).cross(v[base + 1] - v[base])
		if f.dot(ax) >= 0.0:
			idx.append_array(PackedInt32Array([base, base + 1, base + 2, base, base + 2, base + 3]))
		else:
			idx.append_array(PackedInt32Array([base, base + 2, base + 1, base, base + 3, base + 2]))
