# Import the NPC glb, decimate each character, dump world-space triangles, uv and its texture.
import bpy, sys, os, json, numpy as np
src, out = sys.argv[-2], sys.argv[-1]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
objs = sorted([o for o in bpy.context.scene.objects if o.type == 'MESH'], key=lambda o: o.name)
meta = []
for k, o in enumerate(objs):
    bpy.ops.object.select_all(action='DESELECT')
    bpy.context.view_layer.objects.active = o
    o.select_set(True)
    bpy.ops.object.mode_set(mode='EDIT')
    bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.mesh.remove_doubles(threshold=0.0005)
    bpy.ops.object.mode_set(mode='OBJECT')
    me = o.data
    tris0 = sum(len(p.vertices) - 2 for p in me.polygons)
    target = 3400
    if tris0 > target:
        m = o.modifiers.new("dec", 'DECIMATE')
        m.ratio = target / tris0
        m.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier="dec")
    t = o.modifiers.new("tri", 'TRIANGULATE')
    bpy.ops.object.modifier_apply(modifier="tri")
    me = o.data
    mw = np.array(o.matrix_world)
    co = np.array([v.co[:] for v in me.vertices])
    co = (co @ mw[:3, :3].T) + mw[:3, 3]
    uvl = me.uv_layers.active.data
    P, UV = [], []
    for p in me.polygons:
        for li in p.loop_indices:
            P.append(co[me.loops[li].vertex_index])
            UV.append(uvl[li].uv[:])
    img = None
    for s in o.material_slots:
        if s.material and s.material.use_nodes:
            for n in s.material.node_tree.nodes:
                if n.type == 'TEX_IMAGE' and n.image:
                    img = n.image
    tex = os.path.join(out, "tex_%02d.png" % k)
    if img:
        img.filepath_raw = tex
        img.file_format = 'PNG'
        img.save()
    np.savez(os.path.join(out, "npc_%02d.npz" % k), p=np.array(P, np.float32), uv=np.array(UV, np.float32))
    meta.append({"i": k, "name": o.name, "tris0": tris0, "tris": len(P) // 3, "img": img.size[:] if img else None, "mats": len(o.material_slots)})
    print(meta[-1])
json.dump(meta, open(os.path.join(out, "meta.json"), "w"), indent=1)
