"""Separa a suspensao dianteira de malhas FBX e gera variantes esterçadas.

Uso: blender -b --factory-startup --python steer_extract.py -- config.json
Config: {
  "src_dir", "out_dir", "prefix", "sources": [...nomes sem .fbx],
  "wheel": [x, y, z]  (centro roda FL em unidades Blender, y = frente, z = cima),
  "box": {"x": [min,max], "y": [min,max], "z": [min,max]}  (lado FL; FR espelhado em x),
  "x_in": float, "x_hub": float,   (peso 0 em x_in, peso 1 a partir de x_hub)
  "steps": int, "max_angle": float, "preview": bool
}
Angulo positivo = roda aponta para o lado +x do modelo (esquerda no PZ).
"""
import bpy, bmesh, sys, os, json, math
from mathutils import Vector, Matrix

cfg = json.load(open(sys.argv[sys.argv.index('--') + 1]))
SRC, OUT, PREFIX = cfg["src_dir"], cfg["out_dir"], cfg["prefix"]
os.makedirs(OUT, exist_ok=True)
WX, WY, WZ = cfg["wheel"]
BOX = cfg["box"]
X_IN, X_HUB = cfg["x_in"], cfg["x_hub"]
STEPS, MAXA = cfg["steps"], cfg["max_angle"]


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.unit_settings.scale_length = 0.001


def load(name):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.fbx(filepath=os.path.join(SRC, name + ".fbx"))
    objs = [o for o in bpy.data.objects if o not in before and o.type == 'MESH']
    assert len(objs) == 1, (name, objs)
    o = objs[0]
    o.scale = (1, 1, 1)
    bpy.context.view_layer.update()
    return o


def export(objs, name):
    bpy.ops.object.select_all(action='DESELECT')
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.export_scene.fbx(filepath=os.path.join(OUT, name + ".fbx"), use_selection=True,
                             object_types={'MESH'}, add_leaf_bones=False, bake_anim=False,
                             apply_scale_options='FBX_SCALE_UNITS', apply_unit_scale=True)


def in_region(c):
    ax = abs(c.x)
    return (BOX["x"][0] <= ax <= BOX["x"][1] and BOX["y"][0] <= c.y <= BOX["y"][1]
            and BOX["z"][0] <= c.z <= BOX["z"][1])


def weight(x):
    t = (abs(x) - X_IN) / (X_HUB - X_IN)
    t = max(0.0, min(1.0, t))
    return t * t * (3 - 2 * t)  # smoothstep: sai tangente do chassi


def split_object(o, keep_region):
    """Duplica o objeto mantendo so as faces dentro (ou fora) da regiao."""
    d = o.copy(); d.data = o.data.copy(); bpy.context.collection.objects.link(d)
    mw = d.matrix_world
    bm = bmesh.new(); bm.from_mesh(d.data)
    kill = [f for f in bm.faces if in_region(mw @ f.calc_center_median()) != keep_region]
    bmesh.ops.delete(bm, geom=kill, context='FACES')
    loose = [v for v in bm.verts if not v.link_faces]
    bmesh.ops.delete(bm, geom=loose, context='VERTS')
    bm.to_mesh(d.data); bm.free()
    return d


def deform(o, angle):
    """Gira cada vertice em torno do eixo vertical da roda do seu lado, ponderado por x."""
    me = o.data
    mw = o.matrix_world; inv = mw.inverted()
    rot3 = mw.to_3x3().normalized(); rot3i = rot3.inverted()
    had_custom = me.has_custom_normals
    loop_normals = [Vector(n.vector) for n in me.corner_normals]
    vw = []
    for v in me.vertices:
        p = mw @ v.co
        side = 1.0 if p.x >= 0 else -1.0
        w = weight(p.x)
        a = -angle * w  # +angle = frente da roda vai para +x  => rotacao negativa em z
        piv = Vector((WX * side, WY, WZ))
        R = Matrix.Rotation(a, 3, 'Z')
        v.co = inv @ (piv + R @ (p - piv))
        vw.append(a)
    if had_custom or True:
        new = []
        for li, loop in enumerate(me.loops):
            R = Matrix.Rotation(vw[loop.vertex_index], 3, 'Z')
            n = rot3i @ (R @ (rot3 @ loop_normals[li]))
            new.append(n.normalized())
        me.normals_split_custom_set(new)
    me.update()


reset()
sources = [load(n) for n in cfg["sources"]]
stats = {}
region_parts, trimmed = [], []
for o in sources:
    r = split_object(o, True)
    t = split_object(o, False)
    stats[o.name] = (len(o.data.polygons), len(r.data.polygons), len(t.data.polygons))
    region_parts.append(r); trimmed.append(t)
print("STATS (total, regiao, resto):", stats)

# Junta regioes num objeto so (mesma textura/shader em todas as fontes).
region_parts = [r for r in region_parts if len(r.data.polygons)]
bpy.ops.object.select_all(action='DESELECT')
for r in region_parts:
    r.select_set(True)
bpy.context.view_layer.objects.active = region_parts[0]
bpy.ops.object.join()
region = bpy.context.view_layer.objects.active
region.name = region.data.name = PREFIX + "_Steer"
print("REGION faces", len(region.data.polygons))

if cfg.get("preview"):
    # exporta so a regiao reta e o maximo para conferencia visual
    for k, a in (("P0", 0.0), ("Pmax", MAXA), ("Pmin", -MAXA)):
        c = region.copy(); c.data = region.data.copy(); bpy.context.collection.objects.link(c)
        deform(c, a); c.name = c.data.name = PREFIX + "_Steer"
        export([c], PREFIX + "_Steer_" + k)
        bpy.data.objects.remove(c)
    for t, n in zip(trimmed, cfg["sources"]):
        t.name = t.data.name = n
        export([t], n + "_trimmed")
    sys.exit(0)

for i, t in enumerate(trimmed):
    n = cfg["sources"][i]
    for o in sources:
        if o.name == n:
            o.name = n + "_orig"; o.data.name = n + "_orig"
    t.name = t.data.name = n
    export([t], n)

for k in range(STEPS):
    a = -MAXA + k * (2 * MAXA / (STEPS - 1))
    c = region.copy(); c.data = region.data.copy(); bpy.context.collection.objects.link(c)
    deform(c, a)
    nm = "%s_Steer%02d" % (PREFIX, k)
    c.name = c.data.name = nm
    export([c], nm)
    bpy.data.objects.remove(c)
    print("STEP", k, round(a, 4), nm)
