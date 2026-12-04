class_name HeroController
extends Node3D
## 2.5D Anime Cel Paper-Doll Heroine controller: renders Heroine + live swappable
## 2D Weapons & Wings inside a SubViewport onto a grounded 3D camera billboard quad,
## keeping 3D terrain collision, dash, and golden equip-pillar burst VFX intact.

signal attack_triggered(target_pos: Vector3)

const TEX_FRONT := preload("res://assets/sprites/heroine_front.png")
const TEX_BACK := preload("res://assets/sprites/heroine_back.png")
const SPRITE_25D_SHADER := preload("res://shaders/sprite_25d_cel.gdshader")
const TELEGRAPH_SHADER := preload("res://shaders/ground_telegraph.gdshader")
const VOID_SHADER := preload("res://shaders/void_pillar.gdshader")
const FBM_NOISE := preload("res://shared/textures/noise_fbm.png")

const VP_SIZE := 512
const FEET_POS := Vector2(256.0, 504.0)
const BODY_SCALE := 0.72
const WING_BASE_SCALE := 1.16
const WEAPON_BASE_SCALE := 0.72
const WEAPON_BASE_DEG := 26.0
const QUAD_WORLD_SIZE := 2.95

var model_root: Node3D = null
var shadow_disc: MeshInstance3D = null
var hero_mesh: MeshInstance3D = null
var hero_mat: ShaderMaterial = null

var _paper_vp: SubViewport = null
var _doll_root: Node2D = null
var _body_sprite: Sprite2D = null
var _wing_sprite: Sprite2D = null
var _weapon_pivot: Node2D = null
var _weapon_sprite: Sprite2D = null

var _weapon_tween: Tween = null
var _flash_tween: Tween = null
var _world_map: OpenWorldMap = null
var _facing_yaw: float = 0.0
var _flip_sign: float = 1.0
var _show_back: bool = false
var _showcase_mode: bool = false
var _action_lock_timer: float = 0.0
var _attack_pose_active: bool = false
var _dash_timer: float = 0.0
var _dash_cooldown: float = 0.0
var _dash_dir: Vector3 = Vector3.ZERO
var _invuln_timer: float = 0.0
var is_moving: bool = false


func setup(world_map: OpenWorldMap) -> void:
	_world_map = world_map
	model_root = Node3D.new()
	model_root.name = "HeroModel"
	add_child(model_root)

	_build_paper_doll_viewport()
	_build_billboard_mesh()
	_build_shadow_disc()


func _build_paper_doll_viewport() -> void:
	_paper_vp = SubViewport.new()
	_paper_vp.name = "PaperDollViewport"
	_paper_vp.size = Vector2i(VP_SIZE, VP_SIZE)
	_paper_vp.transparent_bg = true
	_paper_vp.disable_3d = true
	_paper_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_paper_vp)

	_doll_root = Node2D.new()
	_doll_root.name = "DollRoot"
	_doll_root.position = FEET_POS
	_paper_vp.add_child(_doll_root)

	_wing_sprite = Sprite2D.new()
	_wing_sprite.name = "WingSprite"
	_wing_sprite.centered = true
	_wing_sprite.position = Vector2(0.0, -193.0)
	_wing_sprite.scale = Vector2.ONE * WING_BASE_SCALE
	_wing_sprite.z_index = 0
	_doll_root.add_child(_wing_sprite)

	_body_sprite = Sprite2D.new()
	_body_sprite.name = "BodySprite"
	_body_sprite.texture = TEX_FRONT
	_body_sprite.centered = true
	# Align pixel y=502 feet of 512x512 sprite onto DollRoot origin (0, 0)
	_body_sprite.position = Vector2(0.0, -246.0 * BODY_SCALE)
	_body_sprite.scale = Vector2.ONE * BODY_SCALE
	_body_sprite.z_index = 1
	_doll_root.add_child(_body_sprite)

	_weapon_pivot = Node2D.new()
	_weapon_pivot.name = "WeaponPivot"
	_weapon_pivot.position = Vector2(94.0, -169.0)
	_weapon_pivot.rotation_degrees = WEAPON_BASE_DEG
	_weapon_pivot.z_index = 2
	_doll_root.add_child(_weapon_pivot)

	_weapon_sprite = Sprite2D.new()
	_weapon_sprite.name = "WeaponSprite"
	_weapon_sprite.centered = true
	# Place lower hilt (y~205 of 256px sprite) cleanly inside heroine's grip
	_weapon_sprite.offset = Vector2(0.0, -77.0)
	_weapon_sprite.scale = Vector2.ONE * WEAPON_BASE_SCALE
	_weapon_pivot.add_child(_weapon_sprite)


func _build_billboard_mesh() -> void:
	hero_mesh = MeshInstance3D.new()
	hero_mesh.name = "HeroBillboard"
	var qm := QuadMesh.new()
	qm.size = Vector2(1.0, 1.0)
	hero_mesh.mesh = qm
	hero_mesh.scale = Vector3(QUAD_WORLD_SIZE, QUAD_WORLD_SIZE, 1.0)
	hero_mesh.position = Vector3(0.0, 0.02, 0.0)
	hero_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	hero_mat = ShaderMaterial.new()
	hero_mat.shader = SPRITE_25D_SHADER
	hero_mat.set_shader_parameter("albedo_tex", _paper_vp.get_texture())
	hero_mat.set_shader_parameter("y_pivot_offset", 0.5)
	hero_mat.set_shader_parameter("alpha_cutoff", 0.30)
	hero_mat.set_shader_parameter("hit_flash_amount", 0.0)
	hero_mesh.material_override = hero_mat
	model_root.add_child(hero_mesh)


func _build_shadow_disc() -> void:
	shadow_disc = MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.62
	cyl.bottom_radius = 0.62
	cyl.height = 0.02
	cyl.radial_segments = 18
	shadow_disc.mesh = cyl
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.05, 0.07, 0.11, 0.48)
	shadow_disc.material_override = mat
	shadow_disc.position = Vector3(0.0, 0.03, 0.0)
	add_child(shadow_disc)


func equip_weapon_sprite(res_path: String, with_burst: bool = true) -> void:
	if _weapon_sprite == null:
		return
	if res_path.is_empty() or not ResourceLoader.exists(res_path):
		_weapon_sprite.texture = null
		return
	var tex := load(res_path) as Texture2D
	_weapon_sprite.texture = tex
	if with_burst:
		spawn_upgrade_pillar_vfx(Color(1.0, 0.86, 0.34, 1.0))


func equip_wing_sprite(res_path: String, with_burst: bool = true) -> void:
	if _wing_sprite == null:
		return
	if res_path.is_empty() or not ResourceLoader.exists(res_path):
		_wing_sprite.texture = null
		return
	var tex := load(res_path) as Texture2D
	_wing_sprite.texture = tex
	if with_burst:
		spawn_upgrade_pillar_vfx(Color(1.0, 0.56, 0.24, 1.0))


func equip_weapon_glb(res_path: String, with_burst: bool = true) -> void:
	equip_weapon_sprite(res_path, with_burst)


func equip_wing_glb(res_path: String, with_burst: bool = true) -> void:
	equip_wing_sprite(res_path, with_burst)


func set_showcase_mode(enabled: bool) -> void:
	_showcase_mode = enabled
	if _body_sprite == null:
		return
	if enabled:
		_show_back = false
		_flip_sign = 1.0
		_sync_doll_pose()


func spawn_upgrade_pillar_vfx(core_col: Color) -> void:
	# Towering golden vertical light streaks around equipped hero!
	var holder := Node3D.new()
	holder.name = "UpgradeBurst"
	holder.add_to_group("upgrade_burst")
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
		ribbon.position = Vector3(cos(ang) * 0.56, 1.65, sin(ang) * 0.56)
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
	if _action_lock_timer <= 0.0:
		_attack_pose_active = false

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

	_update_facing_from_dir(get_forward_dir())
	_step_2d_animation()


func _update_facing_from_dir(fwd: Vector3) -> void:
	if _showcase_mode:
		_show_back = false
		_flip_sign = 1.0
	else:
		if fwd.z < -0.18:
			_show_back = true
		elif fwd.z > 0.18:
			_show_back = false
		if fwd.x < -0.14:
			_flip_sign = -1.0
		elif fwd.x > 0.14:
			_flip_sign = 1.0
	_sync_doll_pose()


func _sync_doll_pose() -> void:
	if _body_sprite == null:
		return
	var target_tex: Texture2D = TEX_BACK if _show_back else TEX_FRONT
	if _body_sprite.texture != target_tex:
		_body_sprite.texture = target_tex
	if _show_back:
		_body_sprite.z_index = 0
		_wing_sprite.z_index = 1
		_weapon_pivot.position = Vector2(106.0, -176.0)
	else:
		_wing_sprite.z_index = 0
		_body_sprite.z_index = 1
		_weapon_pivot.position = Vector2(94.0, -169.0)


func _step_2d_animation() -> void:
	if _doll_root == null:
		return
	var t_sec := float(Time.get_ticks_msec()) * 0.001

	if _wing_sprite != null and _wing_sprite.texture != null:
		var flap := sin(t_sec * (9.5 if is_moving else 5.4))
		_wing_sprite.scale = Vector2(WING_BASE_SCALE + flap * 0.09, WING_BASE_SCALE - flap * 0.03)

	if _showcase_mode:
		var breathe := sin(t_sec * 3.0)
		_doll_root.position = FEET_POS
		_doll_root.scale = Vector2(1.0 - breathe * 0.014, 1.0 + breathe * 0.018)
		_body_sprite.rotation = 0.0
		if shadow_disc != null:
			shadow_disc.scale = Vector3.ONE
		if not _attack_pose_active and _weapon_pivot != null:
			_weapon_pivot.rotation_degrees = WEAPON_BASE_DEG + breathe * 2.5
		return

	if _dash_timer > 0.0:
		_doll_root.position = FEET_POS + Vector2(0.0, -14.0)
		_doll_root.scale = Vector2(_flip_sign * 1.07, 0.94)
		_body_sprite.rotation = 0.16
		if shadow_disc != null:
			shadow_disc.scale = Vector3(0.84, 1.0, 0.84)
		return

	if is_moving:
		var stride := absf(sin(t_sec * 12.5))
		var sway := cos(t_sec * 12.5)
		_doll_root.position = FEET_POS + Vector2(0.0, -stride * 13.0)
		_doll_root.scale = Vector2(_flip_sign * (1.0 - stride * 0.045), 1.0 + stride * 0.055)
		_body_sprite.rotation = sway * 0.045
		if shadow_disc != null:
			var sc := 1.0 - stride * 0.14
			shadow_disc.scale = Vector3(sc, 1.0, sc)
		if not _attack_pose_active and _weapon_pivot != null:
			_weapon_pivot.rotation_degrees = WEAPON_BASE_DEG + sway * 9.0
	else:
		var idle_b := sin(t_sec * 3.4)
		_doll_root.position = FEET_POS
		_doll_root.scale = Vector2(_flip_sign * (1.0 - idle_b * 0.015), 1.0 + idle_b * 0.018)
		_body_sprite.rotation = 0.0
		if shadow_disc != null:
			shadow_disc.scale = Vector3.ONE
		if not _attack_pose_active and _weapon_pivot != null:
			_weapon_pivot.rotation_degrees = WEAPON_BASE_DEG + idle_b * 3.2


func face_world_point(world_pos: Vector3) -> void:
	var dx := world_pos.x - position.x
	var dz := world_pos.z - position.z
	if dx * dx + dz * dz > 0.001:
		_facing_yaw = atan2(-dx, -dz)
		_update_facing_from_dir(get_forward_dir())


func get_forward_dir() -> Vector3:
	return Vector3(-sin(_facing_yaw), 0.0, -cos(_facing_yaw)).normalized()


func get_staff_tip_world() -> Vector3:
	return global_position + Vector3(0.0, 1.28, 0.0) + get_forward_dir() * 0.62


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
	_update_facing_from_dir(_dash_dir)
	return true


func play_attack_anim(is_staff: bool) -> void:
	_action_lock_timer = 0.32
	_attack_pose_active = true
	if _weapon_pivot == null:
		return
	if _weapon_tween != null and _weapon_tween.is_valid():
		_weapon_tween.kill()
	_weapon_tween = create_tween()
	if is_staff:
		_weapon_tween.tween_property(_weapon_pivot, "rotation_degrees", -14.0, 0.08).set_trans(Tween.TRANS_QUAD)
		_weapon_tween.tween_property(_weapon_pivot, "rotation_degrees", 48.0, 0.10).set_trans(Tween.TRANS_BACK)
		_weapon_tween.tween_property(_weapon_pivot, "rotation_degrees", WEAPON_BASE_DEG, 0.14)
	else:
		_weapon_tween.tween_property(_weapon_pivot, "rotation_degrees", -36.0, 0.06).set_trans(Tween.TRANS_QUAD)
		_weapon_tween.tween_property(_weapon_pivot, "rotation_degrees", 108.0, 0.11).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
		_weapon_tween.tween_property(_weapon_pivot, "rotation_degrees", WEAPON_BASE_DEG, 0.15)


func play_ultimate_anim() -> void:
	_action_lock_timer = 0.65
	_invuln_timer = 0.75
	_attack_pose_active = true
	if _weapon_pivot == null:
		return
	if _weapon_tween != null and _weapon_tween.is_valid():
		_weapon_tween.kill()
	_weapon_tween = create_tween()
	_weapon_pivot.rotation_degrees = WEAPON_BASE_DEG
	_weapon_tween.tween_property(_weapon_pivot, "rotation_degrees", WEAPON_BASE_DEG + 720.0, 0.56).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_weapon_tween.tween_callback(func() -> void:
		if is_instance_valid(_weapon_pivot):
			_weapon_pivot.rotation_degrees = WEAPON_BASE_DEG
	)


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


func _set_flash(v: float) -> void:
	if hero_mat != null:
		hero_mat.set_shader_parameter("hit_flash_amount", v)
