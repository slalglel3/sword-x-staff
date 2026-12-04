#!/usr/bin/env python3
"""Build all stylized cel-shaded 3D .glb characters, weapons, wings, bosses, and props via Blender 4.5 LTS."""

import math
import os
import sys
import bpy
import bmesh
from mathutils import Euler, Matrix, Vector

OUT_ROOT = "/home/slalglel/game/projects/sword-x-staff/godot_project/assets/models"
TEX_ROOT = "/home/slalglel/game/projects/sword-x-staff/raw_assets/textures"


def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def clamp_uv(v):
    return max(0.01, min(0.99, v))


def make_mat(name, base_rgb, emit_rgb=None, emit_strength=0.0, metallic=0.1, roughness=0.55, tex_path=None):
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (*base_rgb, 1.0)
        bsdf.inputs["Metallic"].default_value = metallic
        bsdf.inputs["Roughness"].default_value = roughness
        if tex_path and os.path.exists(tex_path):
            img = bpy.data.images.load(tex_path, check_existing=True)
            tex_node = nt.nodes.new("ShaderNodeTexImage")
            tex_node.image = img
            nt.links.new(tex_node.outputs["Color"], bsdf.inputs["Base Color"])
        if emit_rgb and "Emission Color" in bsdf.inputs:
            bsdf.inputs["Emission Color"].default_value = (*emit_rgb, 1.0)
            bsdf.inputs["Emission Strength"].default_value = emit_strength
    return mat


def finalize_mesh(obj, smooth=True):
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.object.mode_set(mode="OBJECT")
    if smooth:
        for p in obj.data.polygons:
            p.use_smooth = True


def attach_to_bone(arm_obj, obj, bone_name):
    finalize_mesh(obj)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    inv_arm = arm_obj.matrix_world.inverted()
    for v in obj.data.vertices:
        v.co = inv_arm @ v.co
    obj.data.update()
    obj.parent = arm_obj
    vg = obj.vertex_groups.new(name=bone_name)
    vg.add([v.index for v in obj.data.vertices], 1.0, "REPLACE")
    mod = obj.modifiers.new(name="Armature", type="ARMATURE")
    mod.object = arm_obj


def add_uv_sphere(name, radius, loc, scale=(1, 1, 1), rot_deg=(0, 0, 0), segs=16, rings=12, mat=None):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=segs, ring_count=rings, radius=radius)
    obj = bpy.context.active_object
    obj.name = name
    obj.location = loc
    obj.scale = scale
    obj.rotation_euler = tuple(math.radians(a) for a in rot_deg)
    if mat:
        obj.data.materials.append(mat)
    return obj


def add_cone(name, r1, r2, depth, loc, scale=(1, 1, 1), rot_deg=(0, 0, 0), verts=12, mat=None):
    bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=r1, radius2=r2, depth=depth)
    obj = bpy.context.active_object
    obj.name = name
    obj.location = loc
    obj.scale = scale
    obj.rotation_euler = tuple(math.radians(a) for a in rot_deg)
    if mat:
        obj.data.materials.append(mat)
    return obj


def add_cyl(name, r, depth, loc, scale=(1, 1, 1), rot_deg=(0, 0, 0), verts=12, mat=None):
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=r, depth=depth)
    obj = bpy.context.active_object
    obj.name = name
    obj.location = loc
    obj.scale = scale
    obj.rotation_euler = tuple(math.radians(a) for a in rot_deg)
    if mat:
        obj.data.materials.append(mat)
    return obj


def add_cube(name, size, loc, scale=(1, 1, 1), rot_deg=(0, 0, 0), mat=None):
    bpy.ops.mesh.primitive_cube_add(size=size)
    obj = bpy.context.active_object
    obj.name = name
    obj.location = loc
    obj.scale = scale
    obj.rotation_euler = tuple(math.radians(a) for a in rot_deg)
    if mat:
        obj.data.materials.append(mat)
    return obj


def export_glb(objs, out_path, with_anims=True):
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.ops.export_scene.gltf(
        filepath=out_path,
        export_format="GLB",
        use_selection=True,
        export_animations=with_anims,
        export_animation_mode="NLA_TRACKS" if with_anims else "ACTIONS",
        export_nla_strips=with_anims,
        export_yup=True,
        export_skins=with_anims,
        export_texcoords=True,
        export_normals=True,
    )
    print(f"EXPORTED GLB: {out_path}")


def set_bone_key(arm_obj, bone_name, frame, rot_deg=(0, 0, 0), loc=(0, 0, 0), scale=(1, 1, 1)):
    pb = arm_obj.pose.bones.get(bone_name)
    if not pb:
        return
    pb.rotation_mode = "XYZ"
    pb.rotation_euler = tuple(math.radians(a) for a in rot_deg)
    pb.location = loc
    pb.scale = scale
    pb.keyframe_insert(data_path="rotation_euler", frame=frame)
    pb.keyframe_insert(data_path="location", frame=frame)
    pb.keyframe_insert(data_path="scale", frame=frame)


def build_action(arm_obj, name, frame_end, fn):
    act = bpy.data.actions.new(name=name)
    arm_obj.animation_data_create()
    arm_obj.animation_data.action = act
    for pb in arm_obj.pose.bones:
        pb.rotation_mode = "XYZ"
        pb.rotation_euler = (0, 0, 0)
        pb.location = (0, 0, 0)
        pb.scale = (1, 1, 1)
    fn(arm_obj)
    for fc in act.fcurves:
        for kp in fc.keyframe_points:
            kp.interpolation = "BEZIER"
    track = arm_obj.animation_data.nla_tracks.new()
    track.name = name
    strip = track.strips.new(name, 1, act)
    strip.name = name
    strip.frame_end = frame_end
    arm_obj.animation_data.action = None
    return act


# -----------------------------------------------------------------------------
# 1. CHIBI ANIME HEROINE (HeroArmature + WeaponSocket + WingSocket)
# -----------------------------------------------------------------------------
def build_heroine():
    reset_scene()
    face_tex = os.path.join(TEX_ROOT, "heroine_face.png")

    mat_skin = make_mat("HeroSkin", (0.94, 0.83, 0.77), roughness=0.68)
    mat_face = make_mat("HeroFace", (0.95, 0.95, 0.95), roughness=0.65, tex_path=face_tex)
    mat_hair = make_mat("HeroHairSilver", (0.74, 0.77, 0.84), roughness=0.50)
    mat_hair_dark = make_mat("HeroHairShade", (0.58, 0.61, 0.70), roughness=0.55)
    mat_dress_black = make_mat("HeroDressBlack", (0.12, 0.11, 0.14), roughness=0.5)
    mat_dress_red = make_mat("HeroDressRed", (0.76, 0.08, 0.18), roughness=0.42)
    mat_gold = make_mat("HeroGoldTrim", (0.94, 0.76, 0.28), metallic=0.65, roughness=0.28)
    mat_white = make_mat("HeroCollarWhite", (0.96, 0.94, 0.96), roughness=0.55)
    mat_gem = make_mat("HeroRubyGem", (1.0, 0.18, 0.32), emit_rgb=(1.0, 0.22, 0.35), emit_strength=2.2)

    bpy.ops.object.armature_add(enter_editmode=True, location=(0, 0, 0))
    arm_obj = bpy.context.active_object
    arm_obj.name = "HeroArmature"
    eb = arm_obj.data.edit_bones
    eb.remove(eb[0])

    def add_bone(name, head, tail, parent=None):
        b = eb.new(name)
        b.head = Vector(head)
        b.tail = Vector(tail)
        if parent:
            b.parent = eb[parent]
        return b

    add_bone("Root", (0, 0, 0), (0, 0, 0.25))
    add_bone("Pelvis", (0, 0, 0.50), (0, 0, 0.65), "Root")
    add_bone("Spine", (0, 0, 0.65), (0, 0, 0.82), "Pelvis")
    add_bone("Chest", (0, 0, 0.82), (0, 0, 1.00), "Spine")
    add_bone("Head", (0, 0, 1.00), (0, 0, 1.48), "Chest")

    # Twin-tails
    add_bone("TwinTailL_01", (0.21, 0.04, 1.28), (0.38, 0.12, 1.04), "Head")
    add_bone("TwinTailL_02", (0.38, 0.12, 1.04), (0.46, 0.18, 0.76), "TwinTailL_01")
    add_bone("TwinTailR_01", (-0.21, 0.04, 1.28), (-0.38, 0.12, 1.04), "Head")
    add_bone("TwinTailR_02", (-0.38, 0.12, 1.04), (-0.46, 0.18, 0.76), "TwinTailR_01")

    # Arms & WeaponSocket (+Z tail so Blender weapon Z maps cleanly along Godot BoneAttachment3D +Y)
    add_bone("UpperArmL", (0.16, 0.0, 0.94), (0.28, -0.04, 0.74), "Chest")
    add_bone("ForearmL", (0.28, -0.04, 0.74), (0.32, -0.16, 0.60), "UpperArmL")
    add_bone("UpperArmR", (-0.16, 0.0, 0.94), (-0.29, -0.06, 0.74), "Chest")
    add_bone("ForearmR", (-0.29, -0.06, 0.74), (-0.33, -0.22, 0.62), "UpperArmR")
    add_bone("WeaponSocket", (-0.33, -0.22, 0.62), (-0.33, -0.22, 0.96), "ForearmR")
    add_bone("WingSocket", (0.0, 0.12, 0.90), (0.0, 0.12, 1.18), "Chest")

    # Legs
    add_bone("ThighL", (0.09, 0.0, 0.54), (0.10, 0.0, 0.28), "Pelvis")
    add_bone("ShinL", (0.10, 0.0, 0.28), (0.10, -0.02, 0.04), "ThighL")
    add_bone("ThighR", (-0.09, 0.0, 0.54), (-0.10, 0.0, 0.28), "Pelvis")
    add_bone("ShinR", (-0.10, 0.0, 0.28), (-0.10, -0.02, 0.04), "ThighR")

    bpy.ops.object.mode_set(mode="OBJECT")
    meshes = []

    # Chibi Head with front face UV patch
    head = add_uv_sphere("HeroHead", 0.24, (0, -0.01, 1.24), scale=(1.04, 0.96, 0.98), segs=24, rings=16, mat=mat_skin)
    attach_to_bone(arm_obj, head, "Head")
    meshes.append(head)

    # Spherical front face cap (radial circle grid projected cleanly onto HeroHead sphere, zero corners!)
    bpy.ops.mesh.primitive_grid_add(x_subdivisions=12, y_subdivisions=12, size=0.34)
    face_plate = bpy.context.active_object
    face_plate.name = "HeroFacePlate"
    face_plate.data.materials.append(mat_face)
    mesh = face_plate.data
    uv_layer = mesh.uv_layers.new(name="UVMap")
    for poly in mesh.polygons:
        for loop_idx in poly.loop_indices:
            v = mesh.vertices[mesh.loops[loop_idx].vertex_index]
            u = clamp_uv(0.5 + v.co.x / 0.36)
            vv = clamp_uv(0.5 + v.co.y / 0.36)
            uv_layer.data[loop_idx].uv = (u, vv)
    for v in mesh.vertices:
        gx, gy = v.co.x, v.co.y
        # Warp square grid radially into a smooth disc (max(|gx|, |gy|) -> radial scale)
        linf = max(abs(gx), abs(gy))
        r = math.hypot(gx, gy)
        if r > 1e-5:
            scale_disc = linf / r
            dx, dy = gx * scale_disc, gy * scale_disc
        else:
            dx, dy = 0.0, 0.0
        rr = min(0.215, math.hypot(dx, dy))
        bulge = math.sqrt(max(0.0, 0.242 * 0.242 - rr * rr))
        v.co = Vector((dx * 1.045, -0.012 - bulge * 0.965, 1.24 + dy * 0.985))
    attach_to_bone(arm_obj, face_plate, "Head")
    meshes.append(face_plate)

    # Hair crown + back cap + bangs + ahoge sprout
    hair_cap = add_uv_sphere("HairCap", 0.256, (0, 0.02, 1.27), scale=(1.06, 1.03, 1.02), segs=20, rings=14, mat=mat_hair)
    attach_to_bone(arm_obj, hair_cap, "Head")
    meshes.append(hair_cap)

    for bx, bz, rot_z in ((-0.12, 1.33, 22), (-0.04, 1.36, 8), (0.04, 1.36, -8), (0.12, 1.33, -22)):
        bang = add_cone("HairBang", 0.08, 0.015, 0.22, (bx, -0.20, bz), scale=(1.0, 0.55, 1.0), rot_deg=(158, 0, rot_z), verts=10, mat=mat_hair)
        attach_to_bone(arm_obj, bang, "Head")
        meshes.append(bang)

    for sx in (-1, 1):
        side_lock = add_cone("SideLock", 0.065, 0.018, 0.26, (sx * 0.22, -0.12, 1.18), scale=(0.9, 0.7, 1.0), rot_deg=(170, sx * 12, 0), verts=10, mat=mat_hair)
        attach_to_bone(arm_obj, side_lock, "Head")
        meshes.append(side_lock)

    # Ahoge curl on top
    ahoge = add_cone("Ahoge", 0.032, 0.006, 0.14, (0.02, -0.02, 1.54), rot_deg=(-25, 18, 0), verts=8, mat=mat_hair)
    attach_to_bone(arm_obj, ahoge, "Head")
    meshes.append(ahoge)

    # Crimson Rose Hair Ribbon on Left Head
    ribbon = add_uv_sphere("HairRose", 0.062, (0.19, -0.10, 1.35), scale=(1.1, 0.7, 1.1), mat=mat_dress_red)
    attach_to_bone(arm_obj, ribbon, "Head")
    meshes.append(ribbon)
    ribbon_gem = add_uv_sphere("HairGem", 0.025, (0.20, -0.13, 1.35), mat=mat_gem)
    attach_to_bone(arm_obj, ribbon_gem, "Head")
    meshes.append(ribbon_gem)

    # Sculpted Twin-Tails
    for side, sgn in (("L", 1), ("R", -1)):
        tie = add_uv_sphere(f"TwinTie_{side}", 0.048, (sgn * 0.22, 0.05, 1.28), mat=mat_dress_red)
        attach_to_bone(arm_obj, tie, "Head")
        meshes.append(tie)

        t1 = add_uv_sphere(f"TwinUpper_{side}", 0.095, (sgn * 0.30, 0.08, 1.16), scale=(0.9, 0.85, 1.75), rot_deg=(14, sgn * 26, 0), mat=mat_hair)
        attach_to_bone(arm_obj, t1, f"TwinTail{side}_01")
        meshes.append(t1)

        t2 = add_cone(f"TwinTip_{side}", 0.09, 0.02, 0.32, (sgn * 0.42, 0.15, 0.90), rot_deg=(166, -sgn * 16, 0), verts=12, mat=mat_hair_dark)
        attach_to_bone(arm_obj, t2, f"TwinTail{side}_02")
        meshes.append(t2)

    # Torso, Gothic Bodice, Collar & Waist Belt
    bodice = add_cyl("HeroBodice", 0.135, 0.30, (0, 0, 0.82), scale=(1.08, 0.86, 1.0), verts=14, mat=mat_dress_black)
    attach_to_bone(arm_obj, bodice, "Chest")
    meshes.append(bodice)

    chest_panel = add_cone("HeroChestRed", 0.11, 0.07, 0.24, (0, -0.02, 0.82), scale=(1.0, 0.88, 1.0), verts=12, mat=mat_dress_red)
    attach_to_bone(arm_obj, chest_panel, "Chest")
    meshes.append(chest_panel)

    collar = add_cone("HeroCollar", 0.145, 0.075, 0.08, (0, 0, 0.97), scale=(1.08, 0.92, 1.0), verts=14, mat=mat_white)
    attach_to_bone(arm_obj, collar, "Chest")
    meshes.append(collar)

    belt = add_cyl("HeroBelt", 0.148, 0.055, (0, 0, 0.67), scale=(1.1, 0.9, 1.0), verts=14, mat=mat_gold)
    attach_to_bone(arm_obj, belt, "Spine")
    meshes.append(belt)

    belt_gem = add_uv_sphere("HeroBeltGem", 0.036, (0, -0.14, 0.67), mat=mat_gem)
    attach_to_bone(arm_obj, belt_gem, "Spine")
    meshes.append(belt_gem)

    # Flared Layered Gothic Skirt (outer black + inner crimson glow + gold rim)
    skirt_outer = add_cone("HeroSkirtBlack", 0.34, 0.14, 0.36, (0, 0.01, 0.50), scale=(1.05, 0.96, 1.0), verts=18, mat=mat_dress_black)
    attach_to_bone(arm_obj, skirt_outer, "Pelvis")
    meshes.append(skirt_outer)

    skirt_inner = add_cone("HeroSkirtRed", 0.31, 0.13, 0.34, (0, -0.01, 0.49), scale=(1.04, 0.95, 1.0), verts=16, mat=mat_dress_red)
    attach_to_bone(arm_obj, skirt_inner, "Pelvis")
    meshes.append(skirt_inner)

    # Arms & Gloves
    for side, sgn in (("L", 1), ("R", -1)):
        sleeve = add_uv_sphere(f"Sleeve_{side}", 0.068, (sgn * 0.18, 0, 0.92), scale=(1.0, 0.9, 1.1), mat=mat_dress_red)
        attach_to_bone(arm_obj, sleeve, f"UpperArm{side}")
        meshes.append(sleeve)

        uarm = add_cyl(f"UpperArmMesh_{side}", 0.044, 0.22, (sgn * 0.22, -0.02, 0.84), rot_deg=(12, -sgn * 28, 0), verts=10, mat=mat_skin)
        attach_to_bone(arm_obj, uarm, f"UpperArm{side}")
        meshes.append(uarm)

        glove = add_cyl(f"Glove_{side}", 0.045, 0.18, (sgn * 0.30, -0.12, 0.67), rot_deg=(38, -sgn * 14, 0), verts=10, mat=mat_dress_black)
        attach_to_bone(arm_obj, glove, f"Forearm{side}")
        meshes.append(glove)

        hand = add_uv_sphere(f"Hand_{side}", 0.048, (sgn * 0.32, -0.20, 0.61), mat=mat_dress_black)
        attach_to_bone(arm_obj, hand, f"Forearm{side}")
        meshes.append(hand)

    # Legs & Gothic Boots
    for side, sgn in (("L", 1), ("R", -1)):
        thigh = add_cyl(f"ThighMesh_{side}", 0.058, 0.26, (sgn * 0.095, 0, 0.41), verts=10, mat=mat_skin)
        attach_to_bone(arm_obj, thigh, f"Thigh{side}")
        meshes.append(thigh)

        boot = add_cyl(f"Boot_{side}", 0.062, 0.24, (sgn * 0.10, -0.01, 0.16), verts=12, mat=mat_dress_black)
        attach_to_bone(arm_obj, boot, f"Shin{side}")
        meshes.append(boot)

        boot_cuff = add_cyl(f"BootCuff_{side}", 0.070, 0.05, (sgn * 0.10, -0.01, 0.26), verts=12, mat=mat_dress_red)
        attach_to_bone(arm_obj, boot_cuff, f"Shin{side}")
        meshes.append(boot_cuff)

        shoe = add_uv_sphere(f"Shoe_{side}", 0.068, (sgn * 0.10, -0.045, 0.045), scale=(0.85, 1.35, 0.65), mat=mat_dress_black)
        attach_to_bone(arm_obj, shoe, f"Shin{side}")
        meshes.append(shoe)

    # Animations
    def anim_idle(arm):
        for f, b_z, arm_x, tail_x in ((1, 0.0, 0.0, 0.0), (16, 0.03, 5.0, 7.0), (31, 0.0, 0.0, 0.0)):
            set_bone_key(arm, "Pelvis", f, loc=(0, 0, b_z))
            set_bone_key(arm, "Chest", f, rot_deg=(2.0 + arm_x * 0.4, 0, 0))
            set_bone_key(arm, "UpperArmR", f, rot_deg=(-12.0 - arm_x, 0, -6.0))
            set_bone_key(arm, "ForearmR", f, rot_deg=(-18.0, 0, 0))
            set_bone_key(arm, "UpperArmL", f, rot_deg=(8.0 + arm_x, 0, 8.0))
            set_bone_key(arm, "TwinTailL_01", f, rot_deg=(tail_x, 0, 4.0))
            set_bone_key(arm, "TwinTailR_01", f, rot_deg=(tail_x, 0, -4.0))

    def anim_run(arm):
        keys = [
            (1, 0.0, 26, -24, 24, -20, 14),
            (7, 0.06, 0, 0, 0, 0, 22),
            (13, 0.0, -24, 26, -20, 24, 14),
            (19, 0.06, 0, 0, 0, 0, 22),
            (25, 0.0, 26, -24, 24, -20, 14),
        ]
        for f, pz, tl, tr, al, ar, tail in keys:
            set_bone_key(arm, "Pelvis", f, loc=(0, 0, pz), rot_deg=(8, 0, 0))
            set_bone_key(arm, "Chest", f, rot_deg=(10, 0, 0))
            set_bone_key(arm, "ThighL", f, rot_deg=(tl, 0, 0))
            set_bone_key(arm, "ThighR", f, rot_deg=(tr, 0, 0))
            set_bone_key(arm, "ShinL", f, rot_deg=(max(0, -tl * 0.6), 0, 0))
            set_bone_key(arm, "ShinR", f, rot_deg=(max(0, -tr * 0.6), 0, 0))
            set_bone_key(arm, "UpperArmL", f, rot_deg=(al, 0, 10))
            set_bone_key(arm, "UpperArmR", f, rot_deg=(ar - 12, 0, -10))
            set_bone_key(arm, "TwinTailL_01", f, rot_deg=(tail, 0, 10))
            set_bone_key(arm, "TwinTailR_01", f, rot_deg=(tail, 0, -10))

    def anim_attack(arm):
        set_bone_key(arm, "Chest", 1, rot_deg=(0, 22, 0))
        set_bone_key(arm, "UpperArmR", 1, rot_deg=(-48, 0, -28))
        set_bone_key(arm, "Chest", 6, rot_deg=(14, -36, 0))
        set_bone_key(arm, "UpperArmR", 6, rot_deg=(36, 18, 22))
        set_bone_key(arm, "ForearmR", 6, rot_deg=(-12, 0, 0))
        set_bone_key(arm, "Chest", 15, rot_deg=(0, 0, 0))
        set_bone_key(arm, "UpperArmR", 15, rot_deg=(-12, 0, -6))

    def anim_cast(arm):
        set_bone_key(arm, "Chest", 1, rot_deg=(-6, 0, 0))
        set_bone_key(arm, "UpperArmR", 1, rot_deg=(-36, 0, -8))
        set_bone_key(arm, "Chest", 7, rot_deg=(10, 0, 0))
        set_bone_key(arm, "UpperArmR", 7, rot_deg=(-72, 0, 4))
        set_bone_key(arm, "UpperArmL", 7, rot_deg=(-44, 0, 14))
        set_bone_key(arm, "Chest", 16, rot_deg=(0, 0, 0))
        set_bone_key(arm, "UpperArmR", 16, rot_deg=(-12, 0, -6))
        set_bone_key(arm, "UpperArmL", 16, rot_deg=(8, 0, 8))

    def anim_ultimate(arm):
        set_bone_key(arm, "Root", 1, rot_deg=(0, 0, 0), loc=(0, 0, 0))
        set_bone_key(arm, "Root", 8, rot_deg=(0, 0, 180), loc=(0, 0, 0.35))
        set_bone_key(arm, "UpperArmR", 8, rot_deg=(-85, 0, -24))
        set_bone_key(arm, "UpperArmL", 8, rot_deg=(-85, 0, 24))
        set_bone_key(arm, "Root", 16, rot_deg=(0, 0, 360), loc=(0, 0, 0))
        set_bone_key(arm, "UpperArmR", 16, rot_deg=(-12, 0, -6))
        set_bone_key(arm, "UpperArmL", 16, rot_deg=(8, 0, 8))

    def anim_hit(arm):
        set_bone_key(arm, "Chest", 1, rot_deg=(0, 0, 0))
        set_bone_key(arm, "Chest", 4, rot_deg=(-18, 10, 0))
        set_bone_key(arm, "Head", 4, rot_deg=(-14, 0, 0))
        set_bone_key(arm, "Chest", 11, rot_deg=(0, 0, 0))
        set_bone_key(arm, "Head", 11, rot_deg=(0, 0, 0))

    build_action(arm_obj, "Idle_Loop", 31, anim_idle)
    build_action(arm_obj, "Run_Loop", 25, anim_run)
    build_action(arm_obj, "Attack_Swing", 15, anim_attack)
    build_action(arm_obj, "Cast_Shoot", 16, anim_cast)
    build_action(arm_obj, "Ultimate_Spin", 16, anim_ultimate)
    build_action(arm_obj, "Hit_Chest", 11, anim_hit)

    export_glb([arm_obj] + meshes, os.path.join(OUT_ROOT, "heroine.glb"), with_anims=True)


# -----------------------------------------------------------------------------
# 2. SWAPPABLE 3D WEAPONS & WINGS (Origin at grip / back anchor, extending +Z)
# -----------------------------------------------------------------------------
def build_weapons_and_wings():
    # --- Iron Battleaxe (Starter weapon at 00:00) ---
    reset_scene()
    m_wood = make_mat("AxeWood", (0.34, 0.22, 0.16), roughness=0.72)
    m_steel = make_mat("AxeSteel", (0.58, 0.64, 0.72), metallic=0.68, roughness=0.30)
    m_edge = make_mat("AxeEdge", (0.82, 0.88, 0.95), metallic=0.80, roughness=0.20)
    m_cyan = make_mat("AxeCyanGem", (0.32, 0.85, 1.0), emit_rgb=(0.32, 0.85, 1.0), emit_strength=2.6)
    objs = [
        add_cyl("AxeShaft", 0.026, 1.25, (0, 0, 0.45), mat=m_wood),
        add_uv_sphere("AxePommel", 0.045, (0, 0, -0.18), mat=m_steel),
        add_cube("AxeHeadCore", 0.16, (0, 0, 0.92), scale=(0.45, 0.95, 1.0), mat=m_steel),
        add_cone("AxeBladeF", 0.24, 0.06, 0.34, (0, -0.20, 0.93), scale=(0.24, 1.0, 1.2), rot_deg=(90, 0, 0), verts=8, mat=m_edge),
        add_cone("AxeBladeB", 0.18, 0.04, 0.22, (0, 0.16, 0.93), scale=(0.24, 1.0, 0.9), rot_deg=(-90, 0, 0), verts=8, mat=m_steel),
        add_uv_sphere("AxeGem", 0.045, (0, -0.07, 0.92), mat=m_cyan),
    ]
    for o in objs:
        finalize_mesh(o)
    export_glb(objs, os.path.join(OUT_ROOT, "weapons/axe_iron.glb"), with_anims=False)

    # --- Crimson Wyrm Staff (Main weapon in 00:02-00:25 video!) ---
    reset_scene()
    m_shaft = make_mat("StaffObsidian", (0.14, 0.12, 0.16), metallic=0.4, roughness=0.38)
    m_crimson = make_mat("StaffCrimson", (0.85, 0.08, 0.18), metallic=0.25, roughness=0.32)
    m_gold = make_mat("StaffGold", (0.95, 0.78, 0.30), metallic=0.72, roughness=0.25)
    m_core = make_mat("StaffCrimsonCore", (1.0, 0.22, 0.35), emit_rgb=(1.0, 0.24, 0.36), emit_strength=3.6)
    objs = [
        add_cyl("StaffShaft", 0.024, 1.48, (0, 0, 0.50), mat=m_shaft),
        add_cone("StaffTailSpike", 0.042, 0.008, 0.18, (0, 0, -0.26), rot_deg=(180, 0, 0), mat=m_crimson),
        add_cyl("StaffCollar", 0.055, 0.08, (0, 0, 1.12), mat=m_gold),
        add_cone("StaffWingL", 0.16, 0.02, 0.42, (0.14, 0, 1.32), scale=(0.55, 0.22, 1.0), rot_deg=(0, 32, 0), verts=8, mat=m_crimson),
        add_cone("StaffWingR", 0.16, 0.02, 0.42, (-0.14, 0, 1.32), scale=(0.55, 0.22, 1.0), rot_deg=(0, -32, 0), verts=8, mat=m_crimson),
        add_cone("StaffHornL", 0.08, 0.01, 0.34, (0.09, 0, 1.44), scale=(0.45, 0.3, 1.0), rot_deg=(0, 18, 0), verts=6, mat=m_shaft),
        add_cone("StaffHornR", 0.08, 0.01, 0.34, (-0.09, 0, 1.44), scale=(0.45, 0.3, 1.0), rot_deg=(0, -18, 0), verts=6, mat=m_shaft),
        add_uv_sphere("StaffCore", 0.085, (0, 0, 1.30), scale=(0.85, 0.85, 1.25), mat=m_core),
    ]
    for o in objs:
        finalize_mesh(o)
    export_glb(objs, os.path.join(OUT_ROOT, "weapons/staff_crimson.glb"), with_anims=False)

    # --- Azure Celestial Staff ---
    reset_scene()
    m_silver = make_mat("AzSilver", (0.78, 0.86, 0.96), metallic=0.75, roughness=0.25)
    m_azure = make_mat("AzGem", (0.24, 0.82, 1.0), emit_rgb=(0.24, 0.82, 1.0), emit_strength=3.8)
    m_navy = make_mat("AzShaft", (0.18, 0.24, 0.42), metallic=0.35, roughness=0.4)
    objs = [
        add_cyl("AzShaft", 0.022, 1.46, (0, 0, 0.48), mat=m_navy),
        add_cyl("AzCrownRing", 0.14, 0.03, (0, 0, 1.32), rot_deg=(90, 0, 0), verts=16, mat=m_silver),
        add_cone("AzTip", 0.05, 0.008, 0.24, (0, 0, 1.54), mat=m_silver),
        add_cone("AzWingL", 0.12, 0.015, 0.36, (0.14, 0, 1.32), scale=(0.45, 0.2, 1.0), rot_deg=(0, 42, 0), mat=m_silver),
        add_cone("AzWingR", 0.12, 0.015, 0.36, (-0.14, 0, 1.32), scale=(0.45, 0.2, 1.0), rot_deg=(0, -42, 0), mat=m_silver),
        add_uv_sphere("AzOrb", 0.08, (0, 0, 1.32), scale=(0.85, 0.85, 1.2), mat=m_azure),
    ]
    for o in objs:
        finalize_mesh(o)
    export_glb(objs, os.path.join(OUT_ROOT, "weapons/staff_azure.glb"), with_anims=False)

    # --- Golden Solaris Staff ---
    reset_scene()
    m_gold = make_mat("SolGold", (0.98, 0.78, 0.24), metallic=0.82, roughness=0.22)
    m_sun = make_mat("SolGem", (1.0, 0.84, 0.28), emit_rgb=(1.0, 0.78, 0.22), emit_strength=4.2)
    m_ivory = make_mat("SolIvory", (0.92, 0.88, 0.78), roughness=0.4)
    objs = [
        add_cyl("SolShaft", 0.023, 1.50, (0, 0, 0.50), mat=m_ivory),
        add_cyl("SolCollar", 0.05, 0.09, (0, 0, 1.15), mat=m_gold),
        add_uv_sphere("SolHalo", 0.16, (0, 0, 1.34), scale=(1.1, 0.22, 1.1), mat=m_gold),
        add_uv_sphere("SolSunCore", 0.085, (0, 0, 1.34), mat=m_sun),
        add_cone("SolCrown", 0.06, 0.01, 0.22, (0, 0, 1.56), mat=m_gold),
    ]
    for o in objs:
        finalize_mesh(o)
    export_glb(objs, os.path.join(OUT_ROOT, "weapons/staff_gold.glb"), with_anims=False)

    # --- Astral Runeblade Sword (Sword x Staff!) ---
    reset_scene()
    m_blade = make_mat("RuneBlade", (0.68, 0.88, 1.0), emit_rgb=(0.25, 0.78, 1.0), emit_strength=1.8, metallic=0.7, roughness=0.2)
    m_guard = make_mat("RuneGuard", (0.94, 0.76, 0.28), metallic=0.8, roughness=0.25)
    m_grip = make_mat("RuneGrip", (0.16, 0.12, 0.22), roughness=0.6)
    objs = [
        add_cyl("SwordGrip", 0.024, 0.28, (0, 0, 0.02), mat=m_grip),
        add_uv_sphere("SwordPommel", 0.045, (0, 0, -0.14), mat=m_guard),
        add_cube("SwordCrossguard", 0.34, (0, 0, 0.18), scale=(1.0, 0.18, 0.16), mat=m_guard),
        add_cube("SwordBlade", 1.0, (0, 0, 0.72), scale=(0.11, 0.028, 0.96), mat=m_blade),
        add_cone("SwordTip", 0.06, 0.005, 0.20, (0, 0, 1.28), scale=(0.95, 0.26, 1.0), verts=4, mat=m_blade),
    ]
    for o in objs:
        finalize_mesh(o)
    export_glb(objs, os.path.join(OUT_ROOT, "weapons/sword_astral.glb"), with_anims=False)

    # --- Crimson Bat Demon Wings (00:03 of video — sleek dark-crimson gothic silhouette!) ---
    reset_scene()
    m_frame = make_mat("WingBone", (0.10, 0.09, 0.13), metallic=0.25, roughness=0.45)
    m_memb = make_mat("WingMembrane", (0.48, 0.06, 0.12), roughness=0.52)
    m_wgold = make_mat("WingGold", (0.88, 0.70, 0.24), metallic=0.7, roughness=0.28)
    objs = [add_uv_sphere("WingCenter", 0.05, (0, 0, 0), mat=m_wgold)]
    for sgn in (-1, 1):
        # Curved main membrane sculpted from thin flattened tapered panels
        objs.append(add_cone(f"WingMemOuter_{sgn}", 0.28, 0.08, 0.62, (sgn * 0.44, 0.10, 0.14), scale=(1.1, 0.08, 0.85), rot_deg=(16, sgn * 64, sgn * 14), verts=6, mat=m_memb))
        objs.append(add_cone(f"WingMemInner_{sgn}", 0.22, 0.06, 0.46, (sgn * 0.24, 0.08, 0.04), scale=(1.0, 0.08, 0.80), rot_deg=(14, sgn * 78, sgn * 8), verts=6, mat=m_memb))
        # Dark spiked ribs framing wing top & talons
        objs.append(add_cone(f"WingRibTop_{sgn}", 0.032, 0.008, 0.76, (sgn * 0.36, 0.08, 0.26), rot_deg=(10, sgn * 58, 0), verts=8, mat=m_frame))
        objs.append(add_cone(f"WingRibMid_{sgn}", 0.024, 0.006, 0.56, (sgn * 0.34, 0.10, 0.06), rot_deg=(14, sgn * 86, 0), verts=8, mat=m_frame))
        objs.append(add_cone(f"WingRibLow_{sgn}", 0.022, 0.006, 0.44, (sgn * 0.24, 0.09, -0.10), rot_deg=(14, sgn * 118, 0), verts=8, mat=m_frame))
        objs.append(add_cone(f"WingClawTip_{sgn}", 0.032, 0.004, 0.16, (sgn * 0.64, 0.10, 0.42), rot_deg=(-24, sgn * 24, 0), verts=6, mat=m_wgold))
    for o in objs:
        finalize_mesh(o)
    export_glb(objs, os.path.join(OUT_ROOT, "wings/wings_demon.glb"), with_anims=False)

    # --- Seraph Golden Wings ---
    reset_scene()
    m_feather = make_mat("SeraphWhite", (0.86, 0.84, 0.80), roughness=0.48)
    m_sgold = make_mat("SeraphGold", (0.90, 0.72, 0.24), metallic=0.75, roughness=0.25)
    objs = [add_uv_sphere("SeraphCore", 0.055, (0, 0, 0), mat=m_sgold)]
    for sgn in (-1, 1):
        for idx, (ox, oz, ang, ln) in enumerate(((0.34, 0.18, 56, 0.68), (0.38, 0.03, 82, 0.56), (0.28, -0.11, 108, 0.44))):
            objs.append(add_cone(f"SeraphFeather_{sgn}_{idx}", 0.10, 0.015, ln, (sgn * ox, 0.10, oz), scale=(0.60, 0.12, 1.0), rot_deg=(12, sgn * ang, 0), verts=8, mat=m_feather))
    for o in objs:
        finalize_mesh(o)
    export_glb(objs, os.path.join(OUT_ROOT, "wings/wings_seraph.glb"), with_anims=False)


# -----------------------------------------------------------------------------
# 3. MONSTERS & COLOSSAL HORNED ARACHNID BOSS
# -----------------------------------------------------------------------------
def build_slime(out_path, face_tex_name, main_rgb, crest_rgb, scale=1.0):
    reset_scene()
    tex_path = os.path.join(TEX_ROOT, face_tex_name)
    mat_body = make_mat("SlimeBody", main_rgb, roughness=0.28)
    mat_face = make_mat("SlimeFace", (1.0, 1.0, 1.0), roughness=0.25, tex_path=tex_path)
    mat_crest = make_mat("SlimeCrest", crest_rgb, emit_rgb=crest_rgb, emit_strength=1.4, roughness=0.3)

    bpy.ops.object.armature_add(enter_editmode=True, location=(0, 0, 0))
    arm = bpy.context.active_object
    arm.name = "SlimeArmature"
    eb = arm.data.edit_bones
    eb.remove(eb[0])
    b = eb.new("SlimeRoot")
    b.head = Vector((0, 0, 0))
    b.tail = Vector((0, 0, 0.6 * scale))
    bpy.ops.object.mode_set(mode="OBJECT")

    body = add_uv_sphere("SlimeDome", 0.50 * scale, (0, 0, 0.36 * scale), scale=(1.08, 1.02, 0.82), segs=20, rings=14, mat=mat_body)
    attach_to_bone(arm, body, "SlimeRoot")

    # Front face UV decal plate
    bpy.ops.mesh.primitive_grid_add(x_subdivisions=6, y_subdivisions=6, size=0.52 * scale)
    fplate = bpy.context.active_object
    fplate.name = "SlimeFacePlate"
    fplate.data.materials.append(mat_face)
    uv = fplate.data.uv_layers.new(name="UVMap")
    for poly in fplate.data.polygons:
        for li in poly.loop_indices:
            v = fplate.data.vertices[fplate.data.loops[li].vertex_index]
            uv.data[li].uv = (v.co.x / (0.52 * scale) + 0.5, v.co.y / (0.52 * scale) + 0.5)
    for v in fplate.data.vertices:
        r2 = min(1.0, (v.co.x / (0.26 * scale)) ** 2 + (v.co.y / (0.26 * scale)) ** 2)
        bulge = math.sqrt(max(0.0, 1.0 - 0.5 * r2))
        v.co = Vector((v.co.x, -0.26 * scale - 0.255 * scale * bulge, 0.36 * scale + v.co.y * 0.85))
    attach_to_bone(arm, fplate, "SlimeRoot")

    sprout = add_cone("SlimeSprout", 0.08 * scale, 0.015 * scale, 0.24 * scale, (0, 0, 0.78 * scale), rot_deg=(0, 22, 0), mat=mat_crest)
    attach_to_bone(arm, sprout, "SlimeRoot")

    def anim_idle(a):
        set_bone_key(a, "SlimeRoot", 1, scale=(1.0, 1.0, 1.0))
        set_bone_key(a, "SlimeRoot", 11, scale=(1.08, 1.08, 0.88))
        set_bone_key(a, "SlimeRoot", 21, scale=(1.0, 1.0, 1.0))

    def anim_hop(a):
        set_bone_key(a, "SlimeRoot", 1, loc=(0, 0, 0), scale=(1.12, 1.12, 0.82))
        set_bone_key(a, "SlimeRoot", 8, loc=(0, 0, 0.35 * scale), scale=(0.88, 0.88, 1.18))
        set_bone_key(a, "SlimeRoot", 15, loc=(0, 0, 0), scale=(1.12, 1.12, 0.82))

    def anim_hit(a):
        set_bone_key(a, "SlimeRoot", 1, scale=(1.0, 1.0, 1.0))
        set_bone_key(a, "SlimeRoot", 4, scale=(1.22, 1.22, 0.68))
        set_bone_key(a, "SlimeRoot", 10, scale=(1.0, 1.0, 1.0))

    build_action(arm, "Idle_Loop", 21, anim_idle)
    build_action(arm, "Hop_Loop", 15, anim_hop)
    build_action(arm, "Hit_Chest", 10, anim_hit)
    export_glb([arm, body, fplate, sprout], out_path, with_anims=True)


def build_boss_arachnid():
    reset_scene()
    m_shell = make_mat("BossLavenderShell", (0.56, 0.48, 0.72), roughness=0.48)
    m_armor = make_mat("BossVioletArmor", (0.30, 0.22, 0.46), roughness=0.42)
    m_skull = make_mat("BossSkullPale", (0.78, 0.76, 0.84), roughness=0.45)
    m_leg = make_mat("BossLegChitin", (0.64, 0.60, 0.74), roughness=0.40)
    m_eye = make_mat("BossVoidEye", (0.85, 0.26, 1.0), emit_rgb=(0.85, 0.26, 1.0), emit_strength=2.6)
    m_core = make_mat("BossAbdomenCore", (0.22, 0.88, 0.86), emit_rgb=(0.22, 0.88, 0.86), emit_strength=1.8)

    bpy.ops.object.armature_add(enter_editmode=True, location=(0, 0, 0))
    arm = bpy.context.active_object
    arm.name = "BossArmature"
    eb = arm.data.edit_bones
    eb.remove(eb[0])

    def add_b(name, h, t, p=None):
        b = eb.new(name)
        b.head = Vector(h)
        b.tail = Vector(t)
        if p:
            b.parent = eb[p]
        return b

    add_b("Root", (0, 0, 0), (0, 0, 0.5))
    add_b("Thorax", (0, 0, 1.25), (0, 0, 1.95), "Root")
    add_b("Abdomen", (0, 0.75, 1.55), (0, 1.65, 2.25), "Thorax")
    add_b("Head", (0, -0.85, 1.35), (0, -1.45, 1.55), "Thorax")

    # 6 multi-jointed spider legs (3 left + 3 right)
    leg_angles = (-45, 0, 45)
    for side, sgn in (("L", 1), ("R", -1)):
        for i, ang_deg in enumerate(leg_angles):
            rad = math.radians(ang_deg)
            hx = sgn * 0.78
            hy = -0.35 + i * 0.48
            kx = hx + sgn * 1.05 * math.cos(rad)
            ky = hy + 0.65 * math.sin(rad)
            fx = kx + sgn * 0.75 * math.cos(rad)
            fy = ky + 0.45 * math.sin(rad)
            add_b(f"Leg_{side}_{i}_Upper", (hx, hy, 1.22), (kx, ky, 1.88), "Thorax")
            add_b(f"Leg_{side}_{i}_Lower", (kx, ky, 1.88), (fx, fy, 0.06), f"Leg_{side}_{i}_Upper")

    bpy.ops.object.mode_set(mode="OBJECT")
    meshes = []

    # Massive Spiked Bulbous Abdomen (matches frame_09.png!)
    abd = add_uv_sphere("BossAbdomen", 1.38, (0, 0.95, 1.85), scale=(1.05, 1.15, 0.96), segs=22, rings=16, mat=m_shell)
    attach_to_bone(arm, abd, "Abdomen")
    meshes.append(abd)

    plate = add_uv_sphere("BossDorsalPlate", 1.18, (0, 0.75, 2.18), scale=(0.95, 1.02, 0.72), segs=18, rings=12, mat=m_armor)
    attach_to_bone(arm, plate, "Abdomen")
    meshes.append(plate)

    # Dorsal Bone Spikes
    for sx, sy, sz, rx, ry in (
        (0.0, 0.85, 3.05, 12, 0),
        (0.85, 0.95, 2.75, 16, 36),
        (-0.85, 0.95, 2.75, 16, -36),
        (0.55, 1.65, 2.52, 42, 24),
        (-0.55, 1.65, 2.52, 42, -24),
    ):
        spk = add_cone("BossSpike", 0.30, 0.03, 0.92, (sx, sy, sz), rot_deg=(rx, ry, 0), verts=8, mat=m_skull)
        attach_to_bone(arm, spk, "Abdomen")
        meshes.append(spk)

    # Thorax + Glowing Underbelly Core
    thorax = add_uv_sphere("BossThorax", 0.92, (0, -0.25, 1.32), scale=(1.08, 1.05, 0.85), segs=18, rings=12, mat=m_armor)
    attach_to_bone(arm, thorax, "Thorax")
    meshes.append(thorax)

    belly_core = add_uv_sphere("BossUnderCore", 0.45, (0, -0.15, 0.68), scale=(1.0, 1.0, 0.55), mat=m_core)
    attach_to_bone(arm, belly_core, "Thorax")
    meshes.append(belly_core)

    # Pale Horned Skull Face
    skull = add_uv_sphere("BossSkull", 0.64, (0, -1.08, 1.36), scale=(0.98, 0.88, 0.96), segs=16, rings=12, mat=m_skull)
    attach_to_bone(arm, skull, "Head")
    meshes.append(skull)

    for sgn in (-1, 1):
        horn = add_cone(f"BossHorn_{sgn}", 0.19, 0.025, 0.92, (sgn * 0.46, -1.02, 2.02), rot_deg=(-22, sgn * 28, 0), verts=8, mat=m_skull)
        attach_to_bone(arm, horn, "Head")
        meshes.append(horn)

        cheek_horn = add_cone(f"BossMandible_{sgn}", 0.11, 0.02, 0.42, (sgn * 0.34, -1.50, 1.02), rot_deg=(125, sgn * 18, 0), verts=8, mat=m_skull)
        attach_to_bone(arm, cheek_horn, "Head")
        meshes.append(cheek_horn)

        eye = add_uv_sphere(f"BossEye_{sgn}", 0.11, (sgn * 0.24, -1.56, 1.38), scale=(0.9, 0.6, 1.15), mat=m_eye)
        attach_to_bone(arm, eye, "Head")
        meshes.append(eye)

    # Armored Multi-Jointed Legs
    for side, sgn in (("L", 1), ("R", -1)):
        for i, ang_deg in enumerate(leg_angles):
            rad = math.radians(ang_deg)
            hx = sgn * 0.78
            hy = -0.35 + i * 0.48
            kx = hx + sgn * 1.05 * math.cos(rad)
            ky = hy + 0.65 * math.sin(rad)
            fx = kx + sgn * 0.75 * math.cos(rad)
            fy = ky + 0.45 * math.sin(rad)

            u_mid = ((hx + kx) * 0.5, (hy + ky) * 0.5, (1.22 + 1.88) * 0.5)
            u_dir = Vector((kx - hx, ky - hy, 1.88 - 1.22))
            u_rot = Vector((0, 0, 1)).rotation_difference(u_dir.normalized()).to_euler("XYZ")
            upper = add_cyl(f"LegU_{side}_{i}", 0.17, u_dir.length * 1.05, u_mid, rot_deg=tuple(math.degrees(a) for a in u_rot), verts=10, mat=m_leg)
            attach_to_bone(arm, upper, f"Leg_{side}_{i}_Upper")
            meshes.append(upper)

            l_mid = ((kx + fx) * 0.5, (ky + fy) * 0.5, (1.88 + 0.06) * 0.5)
            l_dir = Vector((fx - kx, fy - ky, 0.06 - 1.88))
            l_rot = Vector((0, 0, 1)).rotation_difference(l_dir.normalized()).to_euler("XYZ")
            lower = add_cone(f"LegL_{side}_{i}", 0.22, 0.05, l_dir.length * 1.04, l_mid, rot_deg=tuple(math.degrees(a) for a in l_rot), verts=10, mat=m_leg)
            attach_to_bone(arm, lower, f"Leg_{side}_{i}_Lower")
            meshes.append(lower)

    # Boss Animations
    def anim_idle(a):
        for f, tz, hx in ((1, 0.0, 0.0), (20, -0.10, 6.0), (40, 0.0, 0.0)):
            set_bone_key(a, "Thorax", f, loc=(0, 0, tz))
            set_bone_key(a, "Abdomen", f, rot_deg=(hx, 0, 0))
            set_bone_key(a, "Head", f, rot_deg=(-hx * 0.8, 0, 0))

    def anim_walk(a):
        for f, p in ((1, 0), (11, 1), (21, 0), (31, -1), (41, 0)):
            set_bone_key(a, "Thorax", f, loc=(0, 0, abs(p) * 0.08), rot_deg=(0, p * 4, 0))
            for i in range(3):
                sgn = 1 if (i + (1 if p > 0 else 0)) % 2 == 0 else -1
                set_bone_key(a, f"Leg_L_{i}_Upper", f, rot_deg=(0, 0, p * 12 * sgn))
                set_bone_key(a, f"Leg_R_{i}_Upper", f, rot_deg=(0, 0, -p * 12 * sgn))

    def anim_sweep(a):
        set_bone_key(a, "Thorax", 1, rot_deg=(0, 0, 0), loc=(0, 0, 0))
        set_bone_key(a, "Thorax", 10, rot_deg=(-18, 0, 0), loc=(0, 0, 0.28))
        set_bone_key(a, "Leg_L_0_Upper", 10, rot_deg=(-28, 0, 14))
        set_bone_key(a, "Leg_R_0_Upper", 10, rot_deg=(-28, 0, -14))
        set_bone_key(a, "Thorax", 18, rot_deg=(12, 0, 0), loc=(0, -0.25, -0.14))
        set_bone_key(a, "Thorax", 30, rot_deg=(0, 0, 0), loc=(0, 0, 0))
        set_bone_key(a, "Leg_L_0_Upper", 30, rot_deg=(0, 0, 0))
        set_bone_key(a, "Leg_R_0_Upper", 30, rot_deg=(0, 0, 0))

    def anim_hit(a):
        set_bone_key(a, "Thorax", 1, rot_deg=(0, 0, 0))
        set_bone_key(a, "Thorax", 5, rot_deg=(-10, 0, 0))
        set_bone_key(a, "Thorax", 14, rot_deg=(0, 0, 0))

    def anim_death(a):
        set_bone_key(a, "Root", 1, loc=(0, 0, 0), scale=(1, 1, 1))
        set_bone_key(a, "Root", 18, loc=(0, 0, -0.65), scale=(1.15, 1.15, 0.42))

    build_action(arm, "Idle_Loop", 40, anim_idle)
    build_action(arm, "Walk_Loop", 41, anim_walk)
    build_action(arm, "Attack_Sweep", 30, anim_sweep)
    build_action(arm, "Hit_Chest", 14, anim_hit)
    build_action(arm, "Death01", 18, anim_death)
    export_glb([arm] + meshes, os.path.join(OUT_ROOT, "enemies/boss_arachnid.glb"), with_anims=True)


# -----------------------------------------------------------------------------
# 4. STYLIZED OPEN-WORLD ENVIRONMENT PROPS
# -----------------------------------------------------------------------------
def build_props():
    # Pine Tree
    reset_scene()
    m_trunk = make_mat("PineTrunk", (0.28, 0.18, 0.12), roughness=0.85)
    m_leaf_dark = make_mat("PineLeafDark", (0.07, 0.24, 0.22), roughness=0.72)
    m_leaf_mid = make_mat("PineLeafMid", (0.11, 0.34, 0.26), roughness=0.70)
    objs = [
        add_cyl("Trunk", 0.32, 6.2, (0, 0, 3.1), verts=10, mat=m_trunk),
        add_cone("Canopy1", 2.35, 0.35, 2.2, (0, 0, 3.4), verts=12, mat=m_leaf_dark),
        add_cone("Canopy2", 1.95, 0.30, 2.0, (0, 0, 4.7), verts=12, mat=m_leaf_mid),
        add_cone("Canopy3", 1.48, 0.22, 1.8, (0, 0, 5.9), verts=12, mat=m_leaf_dark),
        add_cone("Canopy4", 0.95, 0.08, 1.5, (0, 0, 7.0), verts=10, mat=m_leaf_mid),
    ]
    for o in objs:
        finalize_mesh(o)
    export_glb(objs, os.path.join(OUT_ROOT, "props/pine_tree.glb"), with_anims=False)

    # Ancient Runic Monolith Pillar (Boss Arena Ring!)
    reset_scene()
    m_stone = make_mat("RuneStone", (0.34, 0.42, 0.48), roughness=0.75)
    m_rune = make_mat("RuneCyanGlow", (0.25, 0.95, 0.92), emit_rgb=(0.25, 0.95, 0.92), emit_strength=3.8)
    objs = [
        add_cube("PillarBase", 1.0, (0, 0, 0.25), scale=(1.25, 0.95, 0.5), mat=m_stone),
        add_cube("PillarShaft", 1.0, (0, 0, 1.85), scale=(0.95, 0.62, 2.8), rot_deg=(0, 3, 0), mat=m_stone),
        add_cube("RuneStripFront", 1.0, (0, -0.32, 1.85), scale=(0.14, 0.06, 2.1), mat=m_rune),
        add_cube("RuneCross", 1.0, (0, -0.32, 2.35), scale=(0.48, 0.06, 0.14), mat=m_rune),
    ]
    for o in objs:
        finalize_mesh(o)
    export_glb(objs, os.path.join(OUT_ROOT, "props/ruin_monolith.glb"), with_anims=False)

    # Wooden Lantern Post
    reset_scene()
    m_wood = make_mat("LampWood", (0.36, 0.23, 0.14), roughness=0.8)
    m_iron = make_mat("LampIron", (0.18, 0.20, 0.24), metallic=0.6, roughness=0.45)
    m_glow = make_mat("LampAmber", (1.0, 0.86, 0.42), emit_rgb=(1.0, 0.82, 0.34), emit_strength=4.5)
    objs = [
        add_cyl("Post", 0.10, 2.4, (0, 0, 1.2), verts=8, mat=m_wood),
        add_cube("Arm", 1.0, (0.35, 0, 2.25), scale=(0.82, 0.12, 0.12), mat=m_wood),
        add_cube("LanternCap", 0.34, (0.68, 0, 2.02), scale=(1.0, 1.0, 0.28), mat=m_iron),
        add_cube("LanternGlass", 0.24, (0.68, 0, 1.82), scale=(1.0, 1.0, 1.15), mat=m_glow),
    ]
    for o in objs:
        finalize_mesh(o)
    export_glb(objs, os.path.join(OUT_ROOT, "props/lantern_post.glb"), with_anims=False)

    # Stone Ruin Wall
    reset_scene()
    m_brick = make_mat("WallSlate", (0.44, 0.50, 0.56), roughness=0.82)
    m_moss = make_mat("WallMoss", (0.24, 0.52, 0.28), roughness=0.88)
    objs = []
    for row in range(3):
        count = 4 - (1 if row == 2 else 0)
        for col in range(count):
            ox = (col - (count - 1) * 0.5) * 1.02 + (0.25 if row % 2 == 1 else 0.0)
            oz = 0.26 + row * 0.50
            objs.append(add_cube(f"Brick_{row}_{col}", 0.96, (ox, 0, oz), scale=(1.0, 0.64, 0.48), mat=m_brick))
    objs.append(add_uv_sphere("WallMossPatch", 0.42, (-0.5, -0.22, 1.45), scale=(1.5, 0.6, 0.45), mat=m_moss))
    for o in objs:
        finalize_mesh(o)
    export_glb(objs, os.path.join(OUT_ROOT, "props/stone_wall.glb"), with_anims=False)

    # Spotted Red Mushroom
    reset_scene()
    m_stem = make_mat("MushStem", (0.94, 0.90, 0.82), roughness=0.65)
    m_cap = make_mat("MushRed", (0.82, 0.16, 0.18), roughness=0.45)
    m_spot = make_mat("MushSpot", (0.98, 0.96, 0.92), roughness=0.5)
    objs = [
        add_cyl("Stem", 0.14, 0.36, (0, 0, 0.18), mat=m_stem),
        add_uv_sphere("Cap", 0.38, (0, 0, 0.38), scale=(1.0, 1.0, 0.62), mat=m_cap),
        add_uv_sphere("Spot1", 0.07, (0.18, -0.18, 0.50), mat=m_spot),
        add_uv_sphere("Spot2", 0.06, (-0.20, -0.10, 0.48), mat=m_spot),
        add_uv_sphere("Spot3", 0.065, (0.04, 0.22, 0.49), mat=m_spot),
    ]
    for o in objs:
        finalize_mesh(o)
    export_glb(objs, os.path.join(OUT_ROOT, "props/mushroom_red.glb"), with_anims=False)

    # Glowing Spirit Crystal Flower
    reset_scene()
    m_fstem = make_mat("FlowerStem", (0.22, 0.65, 0.48), roughness=0.6)
    m_fglow = make_mat("FlowerBlueGlow", (0.35, 0.92, 1.0), emit_rgb=(0.35, 0.92, 1.0), emit_strength=3.6)
    objs = [
        add_cyl("FStem", 0.04, 0.42, (0, 0, 0.21), mat=m_fstem),
        add_cone("FBlossom", 0.18, 0.02, 0.32, (0, 0, 0.48), rot_deg=(180, 0, 0), verts=6, mat=m_fglow),
    ]
    for o in objs:
        finalize_mesh(o)
    export_glb(objs, os.path.join(OUT_ROOT, "props/crystal_flower.glb"), with_anims=False)

    # Mossy Forest Boulder
    reset_scene()
    m_rock = make_mat("BoulderRock", (0.46, 0.54, 0.60), roughness=0.85)
    m_rmoss = make_mat("BoulderMoss", (0.25, 0.58, 0.28), roughness=0.82)
    objs = [
        add_uv_sphere("RockA", 1.15, (0, 0, 0.55), scale=(1.25, 1.0, 0.78), segs=10, rings=7, mat=m_rock),
        add_uv_sphere("RockB", 0.78, (0.75, -0.25, 0.36), scale=(1.1, 0.9, 0.68), segs=9, rings=6, mat=m_rock),
        add_uv_sphere("MossCap", 0.85, (0, 0, 0.95), scale=(1.05, 0.82, 0.32), segs=10, rings=6, mat=m_rmoss),
    ]
    for o in objs:
        finalize_mesh(o)
    export_glb(objs, os.path.join(OUT_ROOT, "props/boulder_moss.glb"), with_anims=False)

    # Treasure Chest
    reset_scene()
    m_cwood = make_mat("ChestWood", (0.42, 0.24, 0.14), roughness=0.65)
    m_cgold = make_mat("ChestGold", (0.96, 0.78, 0.24), metallic=0.78, roughness=0.25)
    m_cgem = make_mat("ChestAura", (1.0, 0.88, 0.35), emit_rgb=(1.0, 0.85, 0.30), emit_strength=3.5)
    objs = [
        add_cube("ChestBase", 1.0, (0, 0, 0.34), scale=(1.1, 0.76, 0.68), mat=m_cwood),
        add_cyl("ChestLid", 0.38, 1.12, (0, 0, 0.68), rot_deg=(0, 90, 0), verts=12, mat=m_cwood),
        add_cube("ChestTrimL", 1.0, (-0.42, 0, 0.52), scale=(0.12, 0.82, 0.78), mat=m_cgold),
        add_cube("ChestTrimR", 1.0, (0.42, 0, 0.52), scale=(0.12, 0.82, 0.78), mat=m_cgold),
        add_cube("ChestLock", 0.22, (0, -0.40, 0.62), scale=(1.0, 0.35, 1.1), mat=m_cgem),
    ]
    for o in objs:
        finalize_mesh(o)
    export_glb(objs, os.path.join(OUT_ROOT, "props/treasure_chest.glb"), with_anims=False)


def main():
    build_heroine()
    build_weapons_and_wings()
    build_slime(os.path.join(OUT_ROOT, "enemies/slime_mini.glb"), "slime_mint_face.png", (0.74, 0.82, 0.72), (0.35, 0.88, 0.52), scale=0.82)
    build_slime(os.path.join(OUT_ROOT, "enemies/slime_amber.glb"), "slime_amber_face.png", (0.86, 0.48, 0.18), (0.96, 0.76, 0.22), scale=0.95)
    build_slime(os.path.join(OUT_ROOT, "enemies/slime_king.glb"), "slime_gold_face.png", (0.88, 0.72, 0.26), (0.98, 0.84, 0.28), scale=1.55)
    build_boss_arachnid()
    build_props()
    print("ALL 3D GLB ASSETS BUILT SUCCESSFULLY!")


if __name__ == "__main__":
    main()
