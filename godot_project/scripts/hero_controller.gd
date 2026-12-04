class_name HeroController
extends Node3D
## 3D Chibi Anime Heroine controller with rigged animation, live WeaponSocket/WingSocket swapping,
## golden equip-pillar burst VFX, dash roll, and smooth open-world terrain movement.

signal attack_triggered(target_pos: Vector3)

const HEROINE_GLB := preload("res://assets/models/heroine.glb")
const TOON_SHADER := preload("res://shared/shaders/toon_cel_outline.gdshader")
const OUTLINE_SHADER := preload("res://shared/shaders/toon_outline_nextpass.gdshader")
const TELEGRAPH_SHADER := preload("res://shaders/ground_telegraph.gdshader")
const VOID_SHADER := preload("res://shaders/void_pillar.gdshader")
const FBM_NOISE := preload("res://shared/textures/noise_fbm.png")

var model_root: Node3D = null
var anim_player: AnimationPlayer = null
var skeleton: Skeleton3D = null
var weapon_socket: BoneAttachment3D = null
var wing_socket: BoneAttachment3D = null
var current_weapon_node: Node3D = null
var current_wing_node: Node3D = null
var shadow_disc: MeshInstance3D = null

var _cel_mats: Array[ShaderMaterial] = []
var _flash_tween: Tween = null
var _world_map: OpenWorldMap = null
var _facing_yaw: float = 0.0
var _current_clip: String = ""
var _action_lock_timer: float = 0.0
var _dash_timer: float = 0.0
var _dash_cooldown: float = 0.0
var _dash_dir: Vector3 = Vector3.ZERO
var _invuln_timer: float = 0.0
var is_moving: bool = false


func setup(world_map: OpenWorldMap) -> void:
	_world_map = world_map
	model_root = Node3D.new()
	model_root.name = "HeroModel"
	# Rotate PI around Y so Blender -Y front faces Godot -Z forward
	model_root.rotation.y = PI
	add_child(model_root)

	var inst := HEROINE_GLB.instantiate() as Node3D
	model_root.add_child(inst)

	anim_player = _find_anim_player(inst)
	skeleton = _find_skeleton(inst)
	_configure_loops()
	_apply_cel_materials(inst)

	if skeleton != null:
		weapon_socket = BoneAttachment3D.new()
		weapon_socket.name = "WeaponAttach"
		weapon_socket.bone_name = "WeaponSocket"
		skeleton.add_child(weapon_socket)

		wing_socket = BoneAttachment3D.new()
		wing_socket.name = "WingAttach"
		wing_socket.bone_name = "WingSocket"
		skeleton.add_child(wing_socket)

	_build_shadow_disc()
	play_anim("Idle_Loop", 0.0)


func _build_shadow_disc() -> void:
	shadow_disc = MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.56
	cyl.bottom_radius = 0.56
	cyl.height = 0.02
	cyl.radial_segments = 16
	shadow_disc.mesh = cyl
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.05, 0.07, 0.10, 0.45)
	shadow_disc.material_override = mat
	shadow_disc.position = Vector3(0.0, 0.03, 0.0)
	add_child(shadow_disc)


func equip_weapon_glb(res_path: String, with_burst: bool = true) -> void:
	if weapon_socket == null:
		return
	if current_weapon_node != null:
		current_weapon_node.queue_free()
		current_weapon_node = null
	if res_path.is_empty() or not ResourceLoader.exists(res_path):
		return
	var scene := load(res_path) as PackedScene
	if scene == null:
		return
	var w := scene.instantiate() as Node3D
	w.scale = Vector3.ONE * 0.88
	# Align grip cleanly outward in hand
	w.rotation_degrees = Vector3(26.0, 0.0, -24.0)
	weapon_socket.add_child(w)
	_apply_cel_materials(w)
	current_weapon_node = w
	if with_burst:
		spawn_upgrade_pillar_vfx(Color(1.0, 0.86, 0.34, 1.0))


func equip_wing_glb(res_path: String, with_burst: bool = true) -> void:
	if wing_socket == null:
		return
	if current_wing_node != null:
		current_wing_node.queue_free()
		current_wing_node = null
	if res_path.is_empty() or not ResourceLoader.exists(res_path):
		return
	var scene := load(res_path) as PackedScene
	if scene == null:
		return
	var wg := scene.instantiate() as Node3D
	wg.scale = Vector3.ONE * 1.25
	wg.position = Vector3(0.0, 0.0, 0.0)
	wing_socket.add_child(wg)
	_apply_cel_materials(wg)
	current_wing_node = wg
	if with_burst:
		spawn_upgrade_pillar_vfx(Color(1.0, 0.56, 0.24, 1.0))


func spawn_upgrade_pillar_vfx(core_col: Color) -> void:
	# Towering golden vertical light streaks matching 00:00-00:03 of video!
	var holder := Node3D.new()
	holder.name = "UpgradeBurst"
	add_child(holder)

	for i in range(6):
		var ribbon := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(0.28, 3.4)
		ribbon.mesh = qm
		var sm := ShaderMaterial.new()
		sm.shader = VOID_SHADER
		sm.set_shader_parameter("noise_tex", FBM_NOISE)
		sm.set_shader_parameter("core_color", Color(1.0, 0.94, 0.65, 1.0))
		sm.set_shader_parameter("edge_color", core_col)
		sm.set_shader_parameter("hdr_intensity", 2.1)
		sm.set_shader_parameter("fade_alpha", 0.72)
		ribbon.material_override = sm
		var ang := float(i) / 6.0 * TAU
		ribbon.position = Vector3(cos(ang) * 0.52, 1.65, sin(ang) * 0.52)
		ribbon.rotation.y = ang + float(i) * 0.5
		holder.add_child(ribbon)

	var ring := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(2.6, 2.6)
	ring.mesh = pm
	var rmat := ShaderMaterial.new()
	rmat.shader = TELEGRAPH_SHADER
	rmat.set_shader_parameter("shape_mode", 0)
	rmat.set_shader_parameter("main_color", Color(1.0, 0.85, 0.32, 0.72))
	rmat.set_shader_parameter("rim_color", Color(1.0, 0.96, 0.8, 0.92))
	rmat.set_shader_parameter("progress", 1.0)
	rmat.set_shader_parameter("hdr_intensity", 1.9)
	ring.material_override = rmat
	ring.position = Vector3(0.0, 0.08, 0.0)
	holder.add_child(ring)

	var tw := create_tween().set_parallel(true)
	tw.tween_property(holder, "scale", Vector3(1.15, 1.4, 1.15), 0.52).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_property(holder, "position:y", 0.3, 0.52)
	for child in holder.get_children():
		if child is MeshInstance3D and child.material_override is ShaderMaterial:
			var cmat := child.material_override as ShaderMaterial
			if child == ring:
				tw.tween_method(func(v: float) -> void: cmat.set_shader_parameter("hdr_intensity", v), 1.9, 0.0, 0.52)
			else:
				tw.tween_method(func(v: float) -> void: cmat.set_shader_parameter("fade_alpha", v), 0.72, 0.0, 0.52)
	tw.chain().tween_callback(holder.queue_free)


func step_movement(delta: float, move_input: Vector2, speed: float) -> void:
	_dash_cooldown = maxf(0.0, _dash_cooldown - delta)
	_invuln_timer = maxf(0.0, _invuln_timer - delta)
	_action_lock_timer = maxf(0.0, _action_lock_timer - delta)

	var vel := Vector3.ZERO
	if _dash_timer > 0.0:
		_dash_timer -= delta
		vel = _dash_dir * (speed * 2.65)
		is_moving = true
	elif move_input.length() > 0.06:
		var dir3 := Vector3(move_input.x, 0.0, move_input.y).normalized()
		vel = dir3 * speed
		_facing_yaw = atan2(-dir3.x, -dir3.z)
		is_moving = true
	else:
		is_moving = false

	if vel.length_squared() > 0.0001 and _world_map != null:
		var next_pos := position + vel * delta
		position = _world_map.resolve_world_collision(next_pos, 0.52)
	elif _world_map != null:
		position.y = _world_map.get_height(position.x, position.z)

	# Smoothly rotate heroine toward facing yaw (notice model_root has PI offset so -Z is forward)
	var cur_rot := rotation.y
	var diff := wrapf(_facing_yaw - cur_rot, -PI, PI)
	rotation.y = cur_rot + diff * clampf(delta * 14.0, 0.0, 1.0)

	# Subtle wing flutter breathing when wings are equipped
	if current_wing_node != null:
		var t_sec := float(Time.get_ticks_msec()) * 0.001
		current_wing_node.scale = Vector3(1.15 + sin(t_sec * 6.5) * 0.05, 1.15, 1.15)

	if _action_lock_timer <= 0.0:
		play_anim("Run_Loop" if is_moving else "Idle_Loop")


func face_world_point(world_pos: Vector3) -> void:
	var dx := world_pos.x - position.x
	var dz := world_pos.z - position.z
	if dx * dx + dz * dz > 0.001:
		_facing_yaw = atan2(-dx, -dz)
		rotation.y = _facing_yaw


func get_forward_dir() -> Vector3:
	return Vector3(-sin(_facing_yaw), 0.0, -cos(_facing_yaw)).normalized()


func get_staff_tip_world() -> Vector3:
	if weapon_socket != null:
		return weapon_socket.global_position + Vector3(0.0, 0.9, 0.0) + get_forward_dir() * 0.45
	return global_position + Vector3(0.0, 1.2, 0.0) + get_forward_dir() * 0.6


func try_dash(move_input: Vector2) -> bool:
	if _dash_cooldown > 0.0:
		return false
	_dash_cooldown = 1.6
	_dash_timer = 0.22
	_invuln_timer = 0.35
	if move_input.length() > 0.1:
		_dash_dir = Vector3(move_input.x, 0.0, move_input.y).normalized()
		_facing_yaw = atan2(-_dash_dir.x, -_dash_dir.z)
	else:
		_dash_dir = get_forward_dir()
	play_anim("Run_Loop", 0.04)
	return true


func play_attack_anim(is_staff: bool) -> void:
	_action_lock_timer = 0.32
	play_anim("Cast_Shoot" if is_staff else "Attack_Swing", 0.05)


func play_ultimate_anim() -> void:
	_action_lock_timer = 0.65
	_invuln_timer = 0.75
	play_anim("Ultimate_Spin", 0.05)


func trigger_hit_flash() -> void:
	if _invuln_timer > 0.0:
		return
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	_flash_tween = create_tween()
	_set_flash(0.95)
	_flash_tween.tween_method(_set_flash, 0.95, 0.0, 0.18)


func is_invulnerable() -> bool:
	return _invuln_timer > 0.0


func play_anim(clip_name: String, blend: float = 0.12) -> void:
	if anim_player == null:
		return
	var target := _resolve_clip(clip_name)
	if target.is_empty():
		return
	if target == _current_clip and _action_lock_timer <= 0.0:
		return
	_current_clip = target
	anim_player.play(target, blend)


func _set_flash(v: float) -> void:
	for sm in _cel_mats:
		if is_instance_valid(sm):
			sm.set_shader_parameter("hit_flash_amount", v)


func _apply_cel_materials(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			var is_face := mi.name.contains("FacePlate")
			for s in range(mi.mesh.get_surface_count()):
				var orig := mi.get_active_material(s)
				var sm := ShaderMaterial.new()
				sm.shader = TOON_SHADER
				sm.set_shader_parameter("shadow_tint", Color(0.32, 0.24, 0.38, 1.0))
				sm.set_shader_parameter("rim_color", Color(1.0, 0.56, 0.42, 1.0))
				sm.set_shader_parameter("rim_strength", 0.24 if not is_face else 0.05)
				var is_emissive := false
				if orig is BaseMaterial3D:
					var bm := orig as BaseMaterial3D
					sm.set_shader_parameter("albedo_color", bm.albedo_color)
					if bm.albedo_texture != null:
						sm.set_shader_parameter("albedo_tex", bm.albedo_texture)
						sm.set_shader_parameter("use_albedo_tex", true)
					if bm.emission_enabled and bm.emission_energy_multiplier > 0.2:
						sm.set_shader_parameter("emission_color", bm.emission)
						sm.set_shader_parameter("emission_strength", bm.emission_energy_multiplier)
						is_emissive = true
				if not is_face and not is_emissive:
					var om := ShaderMaterial.new()
					om.shader = OUTLINE_SHADER
					om.set_shader_parameter("outline_width", 0.014)
					sm.next_pass = om
				mi.set_surface_override_material(s, sm)
				_cel_mats.append(sm)
	for c in node.get_children():
		_apply_cel_materials(c)


func _configure_loops() -> void:
	if anim_player == null:
		return
	for lib_name in anim_player.get_animation_library_list():
		var lib := anim_player.get_animation_library(lib_name)
		for anim_name in lib.get_animation_list():
			var anim := lib.get_animation(anim_name)
			var low := String(anim_name).to_lower()
			anim.loop_mode = Animation.LOOP_LINEAR if low.contains("loop") else Animation.LOOP_NONE


func _resolve_clip(wanted: String) -> String:
	if anim_player == null:
		return ""
	if anim_player.has_animation(wanted):
		return wanted
	var trimmed := wanted.trim_suffix("_Loop")
	if anim_player.has_animation(trimmed):
		return trimmed
	for aname in anim_player.get_animation_list():
		var s := String(aname)
		if s.contains(trimmed):
			return s
	return ""


func _find_anim_player(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		return n as AnimationPlayer
	for c in n.get_children():
		var f := _find_anim_player(c)
		if f != null:
			return f
	return null


func _find_skeleton(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n as Skeleton3D
	for c in n.get_children():
		var f := _find_skeleton(c)
		if f != null:
			return f
	return null
