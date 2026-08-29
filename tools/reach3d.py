#!/usr/bin/env python3
"""Report every script the micro build's load path can reach that names a 3D engine class.

Roots = the project.godot [autoload] list + the Icons TCG boot scene controller + the TCG plugin
entry. Edges = preload("res://....gd") and any bare reference to a registered class_name, with
comments and string literals stripped first (a class name in a doc comment is not a load edge).
This mirrors what GDScript resolves at PARSE time, which is what a disable_3d template punishes.
"""
import re, os, sys, collections

ROOT = sys.argv[1] if len(sys.argv) > 1 else '.'
os.chdir(ROOT)

THREE_D = re.compile(r'\b(Node3D|MeshInstance3D|Camera3D|DirectionalLight3D|OmniLight3D|SpotLight3D'
    r'|WorldEnvironment|CollisionShape3D|CollisionObject3D|Area3D|StaticBody3D|RigidBody3D'
    r'|CharacterBody3D|PhysicsBody3D|RayCast3D|ShapeCast3D|Skeleton3D|BoneAttachment3D'
    r'|GPUParticles3D|CPUParticles3D|MultiMeshInstance3D|MultiMesh|GeometryInstance3D'
    r'|VisualInstance3D|Sprite3D|Label3D|Path3D|PathFollow3D|NavigationRegion3D|NavigationAgent3D'
    r'|GridMap|Marker3D|BoxMesh|SphereMesh|CylinderMesh|CapsuleMesh|PlaneMesh|QuadMesh|PrismMesh'
    r'|TorusMesh|ArrayMesh|ImmediateMesh|PrimitiveMesh|SurfaceTool|MeshDataTool|StandardMaterial3D'
    r'|ORMMaterial3D|BaseMaterial3D|Shape3D|BoxShape3D|SphereShape3D|CapsuleShape3D|CameraAttributes'
    r'|CameraAttributesPractical|CameraAttributesPhysical|Decal|VoxelGI|LightmapGI|ReflectionProbe'
    r'|FogVolume|OccluderInstance3D|SpringArm3D|Joint3D|VehicleBody3D|SoftBody3D|CSGShape3D'
    r'|CSGBox3D|CSGCombiner3D|CSGPolygon3D|Skin|SkinReference|ImporterMesh|MeshLibrary'
    r'|PhysicsServer3D|NavigationServer3D|RenderingServer3D|XRNode3D|XROrigin3D)\b')


def strip(txt):
    out = []
    for line in txt.split('\n'):
        line = re.sub(r'"(?:[^"\\]|\\.)*"', '""', line)
        line = re.sub(r"'(?:[^'\\]|\\.)*'", "''", line)
        out.append(line.split('#')[0])
    return '\n'.join(out)


raw, code, class_of = {}, {}, {}
for dirpath, dirs, files in os.walk('.'):
    if any(s in dirpath for s in ('/.git', '/.godot', './tools', './build')):
        continue
    for fn in files:
        if not fn.endswith('.gd'):
            continue
        p = os.path.join(dirpath, fn)[2:]
        try:
            t = open(p, encoding='utf-8').read()
        except Exception:
            continue
        raw[p], code[p] = t, strip(t)
        m = re.search(r'^class_name\s+(\w+)', t, re.M)
        if m:
            class_of[m.group(1)] = p

threed = {p for p in code if THREE_D.search(code[p])}

roots = [l.split('="*res://')[1].rstrip('"\n') for l in open('project.godot') if '="*res://' in l]
roots += ['icons_tcg/scripts/tcg_main_controller.gd',
          'addons/icons_and_minions/icons_and_minions_entry.gd',
          # Icons Mini 2D branch boot path: its title screen plus the second 2D game's entry
          # (Icons TD). The 3D-game entries are load()ed only when is_game_available says so.
          'icons_mini/scripts/mini_main_controller.gd',
          'addons/icons_td/icons_td_entry.gd']

seen, parent, queue = set(), {}, list(roots)
while queue:
    f = queue.pop(0)
    if f in seen or f not in code:
        continue
    seen.add(f)
    nxt = {x[6:] for x in re.findall(r'preload\("(res://[^"]+\.gd)"\)', raw[f])}
    for tok in set(re.findall(r'\b([A-Z]\w+)\b', code[f])):
        if tok in class_of:
            nxt.add(class_of[tok])
    for n in nxt:
        if n not in seen and n in code:
            parent.setdefault(n, f)
            queue.append(n)

bad = sorted(seen & threed)
print(f"reachable: {len(seen)}   3D-tainted: {len(bad)}")
groups = collections.defaultdict(list)
for b in bad:
    chain, c = [b], b
    while c in parent and len(chain) < 16:
        c = parent[c]
        chain.append(c)
    groups[chain[-1]].append(chain)
for r in sorted(groups, key=lambda k: -len(groups[k])):
    print(f"\nROOT {r}  -> {len(groups[r])}")
    print("   " + " <- ".join(min(groups[r], key=len)))
sys.exit(1 if bad else 0)
