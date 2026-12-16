extends SceneTree
## Converts the JSON meshes written by rig_npcs.py into skinned ArrayMesh resources.
## godot --headless -s tools/npc/build_npc_meshes.gd -- <json dir>

func _init() -> void:
	var dir: String = OS.get_cmdline_user_args()[0]
	var heights := PackedFloat32Array()
	for k in 20:
		var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("%s/npc_%02d.json" % [dir, k]))
		var fv := PackedFloat32Array(d["v"])
		var fn := PackedFloat32Array(d["n"])
		var fu := PackedFloat32Array(d["uv"])
		var v := PackedVector3Array()
		var n := PackedVector3Array()
		var uv := PackedVector2Array()
		var col := PackedColorArray()
		var cnt := fv.size() / 3
		v.resize(cnt)
		n.resize(cnt)
		uv.resize(cnt)
		col.resize(cnt)
		for i in cnt:
			v[i] = Vector3(fv[i * 3], fv[i * 3 + 1], fv[i * 3 + 2])
			n[i] = Vector3(fn[i * 3], fn[i * 3 + 1], fn[i * 3 + 2])
			uv[i] = Vector2(fu[i * 2], fu[i * 2 + 1])
			col[i] = Color(12.0 / 255.0, 0, 0)
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_NORMAL] = n
		arr[Mesh.ARRAY_TEX_UV] = uv
		arr[Mesh.ARRAY_COLOR] = col
		arr[Mesh.ARRAY_BONES] = PackedInt32Array(d["b"])
		arr[Mesh.ARRAY_WEIGHTS] = PackedFloat32Array(d["w"])
		arr[Mesh.ARRAY_INDEX] = PackedInt32Array(d["i"])
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		m.custom_aabb = AABB(Vector3(-0.8, -0.3, -0.8), Vector3(1.6, 2.4, 1.6))
		m.set_meta("arr0", arr)
		m.set_meta("height", float(d["h"]))
		var err := ResourceSaver.save(m, "res://assets/characters/npc_%02d.res" % k, ResourceSaver.FLAG_COMPRESS)
		print(k, " verts ", cnt, " err ", err)
	quit()
