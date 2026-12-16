class_name WorldStreamer
extends Node3D
## Streams Solmare Bay around a focus point.
## * Far LOD: every chunk is always present inside one of FAR_N^2 super-chunk meshes (4x4 chunks)
##   built once in worker threads. Individual chunks are hidden on the GPU via the global
##   `near_mask` texture when their detailed version is on screen.
## * Near LOD0: chunks within `near_radius` are generated in worker threads and instanced on the
##   main thread under a small per-frame budget (RenderingServer instances, no nodes).
## * Physics: static Jolt bodies (heightfield + boxes + cylinders) only within `phys_radius`.
## Nothing outside the near radius keeps detailed geometry or collision in memory.

signal chunk_ready(c: Vector2i)
signal chunk_unloaded(c: Vector2i)
signal far_progress(done: int, total: int)

const L_WORLD := 1

var city: CityData
var cb: ChunkBuilder
var focus := Vector3.ZERO
var focus_vel := Vector3.ZERO
var near_radius := 260.0
var phys_radius := 170.0
const FAR_N := CityData.CHUNKS / 4
var far_range := 2600.0
var max_jobs := 2
var cast_shadows := true
var paused_streaming := false

class Chunk:
	extends RefCounted
	var c := Vector2i.ZERO
	var out: ChunkBuilder.Out
	var meshes: Array = []
	var inst: Array[RID] = []
	var body := RID()
	var shapes: Array[RID] = []
	var bulb_mm := RID()
	var bulb_inst := RID()
	var bulb_lit := PackedByteArray()

var chunks := {}            # Vector2i -> Chunk
var jobs := {}              # Vector2i -> WorkerThreadPool task id
var _done := {}             # Vector2i -> ChunkBuilder.Out (written by workers)
var _mutex := Mutex.new()
var far_meshes: Array = []
var far_inst: Array[RID] = []
var _far_task := -1
var _far_done := 0
var far_ready := false
var mask_img: Image
var mask_tex: ImageTexture
var _mask_dirty := false
var _scan_t := 0.0
var _sig_t := 0.0
var _bulb_mesh: ArrayMesh
var _space := RID()
var _scenario := RID()


func setup(p_city: CityData, p_cb: ChunkBuilder) -> void:
	city = p_city
	cb = p_cb
	mask_img = Image.create(CityData.CHUNKS, CityData.CHUNKS, false, Image.FORMAT_R8)
	mask_img.fill(Color(1, 1, 1))
	mask_tex = ImageTexture.create_from_image(mask_img)
	RenderingServer.global_shader_parameter_set("near_mask", mask_tex)
	_bulb_mesh = _make_bulb_mesh()


func _ready() -> void:
	_space = get_world_3d().space
	_scenario = get_world_3d().scenario


func _make_bulb_mesh() -> ArrayMesh:
	var mb := MeshBuilder.new()
	var r := 0.12
	var seg := 10
	var c := mb.vert(Vector3(0, 0, 0.02), Vector3(0, 0, 1), Vector2.ZERO)
	for k in seg:
		var a := TAU * k / seg
		mb.vert(Vector3(cos(a) * r, sin(a) * r, 0.0), Vector3(0, 0, 1), Vector2.ZERO)
	for k in seg:
		mb.tri_idx(c, c + 1 + k, c + 1 + (k + 1) % seg, Vector3(0, 0, 1))
	var m := ArrayMesh.new()
	mb.commit(m, Mats.bulbs)
	return m


# ----------------------------------------------------------------- far LOD
func build_far_async() -> void:
	far_meshes.resize(FAR_N * FAR_N)
	_far_done = 0
	_far_task = WorkerThreadPool.add_group_task(_far_job, FAR_N * FAR_N, -1, true, "far lod")


func _far_job(i: int) -> void:
	var m := cb.build_far(Vector2i(i % FAR_N, i / FAR_N))
	_mutex.lock()
	far_meshes[i] = m
	_far_done += 1
	_mutex.unlock()


func far_progress_ratio() -> float:
	_mutex.lock()
	var d := _far_done
	_mutex.unlock()
	return d / float(FAR_N * FAR_N)


func _finish_far() -> void:
	WorkerThreadPool.wait_for_group_task_completion(_far_task)
	_far_task = -1
	for m in far_meshes:
		if m == null:
			continue
		var inst := RenderingServer.instance_create2((m as ArrayMesh).get_rid(), _scenario)
		RenderingServer.instance_geometry_set_cast_shadows_setting(inst, RenderingServer.SHADOW_CASTING_SETTING_OFF)
		RenderingServer.instance_geometry_set_visibility_range(inst, 0.0, far_range + 360.0, 0.0, 0.0, RenderingServer.VISIBILITY_RANGE_FADE_DISABLED)
		far_inst.append(inst)
	far_ready = true


func set_far_range(r: float) -> void:
	far_range = r
	for inst in far_inst:
		RenderingServer.instance_geometry_set_visibility_range(inst, 0.0, far_range + 360.0, 0.0, 0.0, RenderingServer.VISIBILITY_RANGE_FADE_DISABLED)


# ----------------------------------------------------------------- near LOD
func _job(c: Vector2i) -> void:
	var o := cb.build(c, 0)
	_mutex.lock()
	_done[c] = o
	_mutex.unlock()


static func rect_dist(c: Vector2i, p: Vector3) -> float:
	var r := ChunkBuilder.chunk_rect(c)
	var dx := maxf(maxf(r.position.x - p.x, p.x - r.end.x), 0.0)
	var dz := maxf(maxf(r.position.y - p.z, p.z - r.end.y), 0.0)
	return sqrt(dx * dx + dz * dz)


func _wanted() -> Array:
	var p := focus + focus_vel * 1.5
	var cc := CityData.chunk_of(p.x, p.z)
	var rr := int(ceil(near_radius / CityData.CHUNK)) + 1
	var list := []
	for dz in range(-rr, rr + 1):
		for dx in range(-rr, rr + 1):
			var c := cc + Vector2i(dx, dz)
			if c.x < 0 or c.y < 0 or c.x >= CityData.CHUNKS or c.y >= CityData.CHUNKS:
				continue
			var d := minf(rect_dist(c, p), rect_dist(c, focus))
			if d <= near_radius:
				list.append([d, c])
	list.sort_custom(func(a, b): return a[0] < b[0])
	return list


func _process(delta: float) -> void:
	if _far_task >= 0 and WorkerThreadPool.is_group_task_completed(_far_task):
		_finish_far()
	if cb == null:
		return
	# collect finished jobs
	var finished: Array[Vector2i] = []
	for c in jobs:
		if WorkerThreadPool.is_task_completed(jobs[c]):
			finished.append(c)
	for c in finished:
		WorkerThreadPool.wait_for_task_completion(jobs[c])
		jobs.erase(c)
	# instance at most one finished chunk per frame (keeps frame times flat)
	_mutex.lock()
	var ready_keys := _done.keys()
	_mutex.unlock()
	var best := Vector2i(-1, -1)
	var best_d := 1e9
	for c in ready_keys:
		var d := rect_dist(c, focus)
		if d < best_d:
			best_d = d
			best = c
	if best.x >= 0:
		_mutex.lock()
		var o: ChunkBuilder.Out = _done[best]
		_done.erase(best)
		_mutex.unlock()
		if best_d <= near_radius + 64.0 and not chunks.has(best):
			_instance(o)
	_scan_t -= delta
	if _scan_t <= 0.0 and not paused_streaming:
		_scan_t = 0.2
		_scan()
	_sig_t -= delta
	if _sig_t <= 0.0:
		_sig_t = 0.25
		_update_bulbs()
	if _mask_dirty:
		_mask_dirty = false
		mask_tex.update(mask_img)


func _scan() -> void:
	var wanted := _wanted()
	var want_set := {}
	for w in wanted:
		want_set[w[1]] = true
	for w in wanted:
		var c: Vector2i = w[1]
		if chunks.has(c) or jobs.has(c):
			continue
		_mutex.lock()
		var pending := _done.has(c)
		_mutex.unlock()
		if pending:
			continue
		if jobs.size() >= max_jobs:
			break
		jobs[c] = WorkerThreadPool.add_task(_job.bind(c), false, "chunk")
	# unload far chunks, manage physics bodies
	var made_body := false
	for c in chunks.keys():
		var ch: Chunk = chunks[c]
		var d := rect_dist(c, focus)
		if d > near_radius + 64.0:
			_unload(c)
			continue
		if not ch.body.is_valid() and d <= phys_radius and not made_body:
			_make_body(ch)
			made_body = true
		elif ch.body.is_valid() and d > phys_radius + 48.0:
			_free_body(ch)
	# drop finished results nobody wants any more
	_mutex.lock()
	for c in _done.keys():
		if not want_set.has(c):
			_done.erase(c)
	_mutex.unlock()


func _instance(o: ChunkBuilder.Out) -> void:
	var ch := Chunk.new()
	ch.c = o.c
	ch.out = o
	if o.mesh_flat:
		var i := RenderingServer.instance_create2(o.mesh_flat.get_rid(), _scenario)
		RenderingServer.instance_geometry_set_cast_shadows_setting(i, RenderingServer.SHADOW_CASTING_SETTING_OFF)
		ch.inst.append(i)
		ch.meshes.append(o.mesh_flat)
	if o.mesh_solid:
		var i := RenderingServer.instance_create2(o.mesh_solid.get_rid(), _scenario)
		RenderingServer.instance_geometry_set_cast_shadows_setting(i, RenderingServer.SHADOW_CASTING_SETTING_ON if cast_shadows else RenderingServer.SHADOW_CASTING_SETTING_OFF)
		ch.inst.append(i)
		ch.meshes.append(o.mesh_solid)
	o.mb = {}
	var nb := o.bulbs.size()
	if nb > 0:
		var mm := RenderingServer.multimesh_create()
		RenderingServer.multimesh_allocate_data(mm, nb, RenderingServer.MULTIMESH_TRANSFORM_3D, true)
		RenderingServer.multimesh_set_mesh(mm, _bulb_mesh.get_rid())
		ch.bulb_lit.resize(nb)
		ch.bulb_lit.fill(2)
		for i in nb:
			var b: Array = o.bulbs[i]
			var f: Vector3 = b[1]
			var bs := Basis(Vector3(f.z, 0, -f.x), Vector3.UP, f)
			RenderingServer.multimesh_instance_set_transform(mm, i, Transform3D(bs, b[0]))
		ch.bulb_mm = mm
		ch.bulb_inst = RenderingServer.instance_create2(mm, _scenario)
		RenderingServer.instance_geometry_set_cast_shadows_setting(ch.bulb_inst, RenderingServer.SHADOW_CASTING_SETTING_OFF)
		_update_chunk_bulbs(ch)
	chunks[o.c] = ch
	mask_img.set_pixel(o.c.x, o.c.y, Color(0, 0, 0))
	_mask_dirty = true
	if rect_dist(o.c, focus) <= phys_radius:
		_make_body(ch)
	chunk_ready.emit(o.c)


func _unload(c: Vector2i) -> void:
	var ch: Chunk = chunks[c]
	mask_img.set_pixel(c.x, c.y, Color(1, 1, 1))
	_mask_dirty = true
	for i in ch.inst:
		RenderingServer.free_rid(i)
	if ch.bulb_inst.is_valid():
		RenderingServer.free_rid(ch.bulb_inst)
		RenderingServer.free_rid(ch.bulb_mm)
	_free_body(ch)
	chunks.erase(c)
	chunk_unloaded.emit(c)


func _make_body(ch: Chunk) -> void:
	var o := ch.out
	var body := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_set_collision_layer(body, L_WORLD)
	PhysicsServer3D.body_set_collision_mask(body, 0)
	if o.heights.size() == 17 * 17:
		var mn := 1e9
		var mx := -1e9
		for h in o.heights:
			mn = minf(mn, h)
			mx = maxf(mx, h)
		var hs := PhysicsServer3D.heightmap_shape_create()
		PhysicsServer3D.shape_set_data(hs, {"width": 17, "depth": 17, "heights": o.heights, "min_height": mn, "max_height": mx})
		var ctr := o.crect.get_center()
		PhysicsServer3D.body_add_shape(body, hs, Transform3D(Basis.from_scale(Vector3(CityData.CELL, 1.0, CityData.CELL)), Vector3(ctr.x, 0.0, ctr.y)))
		ch.shapes.append(hs)
	if o.tri_faces.size() > 0:
		var cs := PhysicsServer3D.concave_polygon_shape_create()
		PhysicsServer3D.shape_set_data(cs, {"faces": o.tri_faces, "backface_collision": true})
		PhysicsServer3D.body_add_shape(body, cs)
		ch.shapes.append(cs)
	for b in o.boxes:
		var s := PhysicsServer3D.box_shape_create()
		PhysicsServer3D.shape_set_data(s, b[1])
		PhysicsServer3D.body_add_shape(body, s, b[0])
		ch.shapes.append(s)
	for cy in o.cyls:
		var s := PhysicsServer3D.cylinder_shape_create()
		PhysicsServer3D.shape_set_data(s, {"radius": cy[1], "height": cy[2]})
		PhysicsServer3D.body_add_shape(body, s, Transform3D(Basis.IDENTITY, cy[0] + Vector3(0, cy[2] * 0.5, 0)))
		ch.shapes.append(s)
	PhysicsServer3D.body_set_space(body, _space)
	ch.body = body


func _free_body(ch: Chunk) -> void:
	if ch.body.is_valid():
		PhysicsServer3D.free_rid(ch.body)
		ch.body = RID()
	for s in ch.shapes:
		PhysicsServer3D.free_rid(s)
	ch.shapes.clear()


func _update_bulbs() -> void:
	for c in chunks:
		var ch: Chunk = chunks[c]
		if ch.bulb_mm.is_valid():
			_update_chunk_bulbs(ch)


func _update_chunk_bulbs(ch: Chunk) -> void:
	var bulbs := ch.out.bulbs
	for i in bulbs.size():
		var b: Array = bulbs[i]
		var k: int = b[4]
		var on := 1 if TrafficSignals.lamp_on(b[2], b[3], k) else 0
		if ch.bulb_lit[i] != on:
			ch.bulb_lit[i] = on
			var col: Color = TrafficSignals.COLORS[k]
			RenderingServer.multimesh_instance_set_color(ch.bulb_mm, i, col if on == 1 else col * Color(0.07, 0.07, 0.07, 1.0))


# ----------------------------------------------------------------- queries
## True when the chunk under `p` has its collision in place (safe to spawn/drive there).
func physics_ready_at(p: Vector3) -> bool:
	var c := CityData.chunk_of(p.x, p.z)
	return chunks.has(c) and (chunks[c] as Chunk).body.is_valid()


## Load everything around `p` synchronously-ish (call repeatedly from a loading screen).
## Returns progress 0..1.
func preload_progress(p: Vector3) -> float:
	focus = p
	var wanted := _wanted()
	var have := 0
	for w in wanted:
		if chunks.has(w[1]):
			have += 1
	if physics_ready_at(p) and have == wanted.size():
		return 1.0
	return minf(0.99, float(have) / maxf(1.0, wanted.size()))


func set_streaming_quality(p_near: float, p_phys: float, p_jobs: int, p_far: float, p_shadows: bool) -> void:
	near_radius = p_near
	phys_radius = p_phys
	max_jobs = p_jobs
	cast_shadows = p_shadows
	set_far_range(p_far)
	for c in chunks:
		var ch: Chunk = chunks[c]
		if ch.inst.size() > 0 and ch.out.mesh_solid:
			RenderingServer.instance_geometry_set_cast_shadows_setting(ch.inst[ch.inst.size() - 1], RenderingServer.SHADOW_CASTING_SETTING_ON if cast_shadows else RenderingServer.SHADOW_CASTING_SETTING_OFF)


func loaded_chunk_count() -> int:
	return chunks.size()


func _exit_tree() -> void:
	for c in jobs:
		WorkerThreadPool.wait_for_task_completion(jobs[c])
	jobs.clear()
	if _far_task >= 0:
		WorkerThreadPool.wait_for_group_task_completion(_far_task)
	for c in chunks.keys():
		_unload(c)
	for i in far_inst:
		RenderingServer.free_rid(i)
	far_inst.clear()
