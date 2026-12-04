extends Node3D
## Main coordinator for Kanstin Chronicles: Sword x Staff Open-World Action RPG.
## Manages WorldEnvironment, Directional Shadows, Dynamic Follow/Gear Camera,
## Player Input + Auto-Hunt AI, Procedural Audio Cues, and Optional rpg-engine Companion Sync.

var state: GameState = null
var world_map: OpenWorldMap = null
var hero: HeroController = null
var combat: CombatDirector = null
var hud: HudController = null
var camera: Camera3D = null
var dir_light: DirectionalLight3D = null

var _trauma: float = 0.0
var _auto_hunt: bool = false
var _muted: bool = false
var _cam_pos_smooth: Vector3 = Vector3.ZERO
var _cam_look_smooth: Vector3 = Vector3.ZERO
var _rng := RandomNumberGenerator.new()

# Optional automated verification harness (only active if --verify-phase=... cmdline arg is passed)
var _verify_phase: String = ""
var _verify_timer: float = 0.0
var _verify_step: int = 0

# Lightweight procedural audio synthesizer
var _sfx_player: AudioStreamPlayer = null


func _ready() -> void:
	get_tree().set_quit_on_go_back(false)
	_rng.seed = 20261204
	if _verify_phase.is_empty():
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--verify-phase="):
				_verify_phase = arg.trim_prefix("--verify-phase=")

	state = GameState.new()
	state.name = "GameState"
	add_child(state)
	state.load_from_catalog()
	_setup_environment()
	_setup_world_and_actors()
	_setup_audio()
	_connect_signals()

	# Equip starter gear silently on spawn
	var starter_w := state.get_item(state.get_equipped_weapon_id())
	if not starter_w.is_empty():
		hero.equip_weapon_sprite(str(starter_w.get("sprite", starter_w.get("model", ""))), false)
	var starter_wg := state.get_item(state.get_equipped_wing_id())
	if not starter_wg.is_empty():
		hero.equip_wing_sprite(str(starter_wg.get("sprite", starter_wg.get("model", ""))), false)

	_snap_camera()

	if not _verify_phase.is_empty():
		_init_verify_phase(_verify_phase)


func _setup_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.16, 0.23, 0.34)
	sky_mat.sky_horizon_color = Color(0.36, 0.48, 0.62)
	sky_mat.ground_bottom_color = Color(0.12, 0.16, 0.22)
	sky_mat.ground_horizon_color = Color(0.30, 0.42, 0.54)
	sky.sky_material = sky_mat
	env.sky = sky

	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.42, 0.52, 0.66)
	env.ambient_light_energy = 0.60

	env.fog_enabled = true
	env.fog_light_color = Color(0.32, 0.42, 0.54)
	env.fog_density = 0.0082

	env.glow_enabled = true
	env.glow_intensity = 0.70
	env.glow_strength = 0.88
	env.glow_bloom = 0.14
	env.glow_hdr_threshold = 1.48

	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	dir_light = DirectionalLight3D.new()
	dir_light.light_color = Color(1.0, 0.95, 0.86)
	dir_light.light_energy = 1.12
	dir_light.shadow_enabled = true
	dir_light.shadow_bias = 0.04
	dir_light.directional_shadow_max_distance = 75.0
	dir_light.rotation_degrees = Vector3(-48.0, 32.0, 0.0)
	add_child(dir_light)

	camera = Camera3D.new()
	camera.fov = 33.0
	camera.near = 0.2
	camera.far = 220.0
	add_child(camera)


func _setup_world_and_actors() -> void:
	world_map = OpenWorldMap.new()
	world_map.name = "OpenWorldMap"
	add_child(world_map)
	world_map.build_world()

	hero = HeroController.new()
	hero.name = "Hero"
	hero.position = Vector3(OpenWorldMap.START_CAMP.x, world_map.get_height(OpenWorldMap.START_CAMP.x, OpenWorldMap.START_CAMP.y), OpenWorldMap.START_CAMP.y)
	add_child(hero)
	hero.setup(world_map)

	combat = CombatDirector.new()
	combat.name = "CombatDirector"
	add_child(combat)
	combat.setup(world_map, hero, state)

	hud = HudController.new()
	hud.name = "HUD"
	add_child(hud)
	hud.setup(state, camera)


func _setup_audio() -> void:
	_sfx_player = AudioStreamPlayer.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = 22050
	gen.buffer_length = 0.12
	_sfx_player.stream = gen
	_sfx_player.volume_db = -12.0
	add_child(_sfx_player)


func _connect_signals() -> void:
	state.item_equipped.connect(_on_item_equipped)
	state.item_used.connect(_on_item_used)
	hud.backpack_toggled.connect(func(_open: bool) -> void: pass)
	hud.backpack_item_clicked.connect(func(idx: int) -> void: state.use_or_equip_backpack_index(idx))
	hud.skill_pressed.connect(_on_skill_pressed)
	hud.auto_hunt_toggled.connect(func(en: bool) -> void: _auto_hunt = en)
	hud.mute_toggled.connect(func(m: bool) -> void: _muted = m)
	hud.respawn_boss_pressed.connect(func() -> void:
		combat.spawn_boss()
		hud.show_toast("각성한 심연의 거미군주가 소환되었습니다!")
	)
	world_map.chest_opened.connect(_on_chest_opened)
	world_map.shrine_used.connect(_on_shrine_used)
	combat.damage_popup.connect(hud.spawn_damage_popup)
	combat.cutin_requested.connect(hud.show_cutin)
	combat.boss_hud_updated.connect(hud.update_boss_hud)
	combat.camera_trauma.connect(func(amt: float) -> void: _trauma = minf(1.0, _trauma + amt))
	combat.sfx_cue.connect(_play_cue)


func _on_item_equipped(slot_name: String, _item_id: String, data: Dictionary) -> void:
	var res_path := str(data.get("sprite", data.get("model", "")))
	if slot_name == "weapon":
		hero.equip_weapon_sprite(res_path, true)
		_play_cue("equip")
	elif slot_name == "wing":
		hero.equip_wing_sprite(res_path, true)
		_play_cue("equip")


func _on_item_used(_item_id: String, _msg: String) -> void:
	hero.spawn_upgrade_pillar_vfx(Color(0.45, 0.98, 0.62))
	_play_cue("equip")


func _on_chest_opened(_cid: String, pos: Vector3, loot: Array) -> void:
	state.chests_opened += 1
	combat.spawn_loot_orbs(pos, 14, 3.2, 1)
	var names: Array[String] = []
	for iid in loot:
		state.add_to_backpack(str(iid), 1)
		names.append(str(state.get_item(str(iid)).get("name", iid)))
	hud.show_toast("보물상자 개봉! 획득: %s" % ", ".join(names))
	_play_cue("equip")


func _on_shrine_used(_pos: Vector3) -> void:
	state.current_hp = state.max_hp
	state.state_changed.emit()
	hero.spawn_upgrade_pillar_vfx(Color(0.35, 0.95, 0.92))
	hud.show_toast("회복의 성소 축복! 생명력 100% 회복")
	_play_cue("orb")


func _on_skill_pressed(skill_id: String) -> void:
	match skill_id:
		"basic":
			combat.trigger_basic_attack()
		"skill1":
			combat.trigger_skill_1()
		"skill2":
			combat.trigger_skill_2()
		"ult":
			combat.trigger_ultimate()
		"dash":
			if hero.try_dash(_read_manual_move()):
				_play_cue("dash")
		"interact":
			world_map.try_interact_nearby(hero.position)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if hud != null and hud.is_backpack_open():
			hud.set_backpack_open(false)
		elif hud != null:
			hud.show_toast("모험 계속 진행 중 (종료하려면 홈 버튼을 누르세요)")


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var kc := (event as InputEventKey).keycode
		match kc:
			KEY_I, KEY_B:
				hud.set_backpack_open(not hud.is_backpack_open())
			KEY_SPACE, KEY_SHIFT:
				if not hud.is_backpack_open():
					_on_skill_pressed("dash")
			KEY_J, KEY_ENTER:
				if not hud.is_backpack_open():
					_on_skill_pressed("basic")
			KEY_1, KEY_Q:
				if not hud.is_backpack_open():
					_on_skill_pressed("skill1")
			KEY_2, KEY_E:
				if not hud.is_backpack_open():
					var used := world_map.try_interact_nearby(hero.position)
					if used.is_empty():
						_on_skill_pressed("skill2")
			KEY_3, KEY_R:
				if not hud.is_backpack_open():
					_on_skill_pressed("ult")


func _process(delta: float) -> void:
	if not _verify_phase.is_empty():
		_step_verify_phase(delta)

	var manual_move := _read_manual_move()
	var move_vec := manual_move
	if not hud.is_backpack_open():
		if _auto_hunt and manual_move.length() < 0.08:
			move_vec = _step_auto_hunt()
		hero.step_movement(delta, move_vec, state.move_speed)
	else:
		hero.step_movement(delta, Vector2.ZERO, state.move_speed)

	state.current_zone_name = world_map.get_zone_name(hero.position)
	combat.step(delta)

	hud.update_cooldowns(
		combat.cd_skill1, CombatDirector.MAX_CD_SKILL1,
		combat.cd_skill2, CombatDirector.MAX_CD_SKILL2,
		combat.cd_ult, CombatDirector.MAX_CD_ULT
	)
	hud.update_minimap(hero.position, hero.rotation.y, combat.get_active_enemy_positions(), world_map.get_unopened_chests())

	var near_inter := ""
	for cp in world_map.get_unopened_chests():
		if Vector2(cp.x - hero.position.x, cp.z - hero.position.z).length() <= 3.0:
			near_inter = "chest"
			break
	if near_inter.is_empty() and Vector2(-4.5 - hero.position.x, 20.0 - hero.position.z).length() <= 3.2:
		near_inter = "shrine"
	var near_altar := (not combat._boss_alive) and Vector2(OpenWorldMap.BOSS_CENTER.x - hero.position.x, OpenWorldMap.BOSS_CENTER.y - hero.position.z).length() < 12.0
	hud.update_interact_prompts(near_inter, near_altar)

	_update_camera(delta)


func _read_manual_move() -> Vector2:
	var v := hud.get_joystick_vector()
	if v.length() > 0.05:
		return v
	var kv := Vector2.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		kv.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		kv.x += 1.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		kv.y -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		kv.y += 1.0
	if kv.length() > 1.0:
		kv = kv.normalized()
	return kv


func _step_auto_hunt() -> Vector2:
	# Dodge active boss ground telegraphs first!
	var dodge := combat.get_dangerous_telegraph_avoidance(hero.position)
	if dodge.length() > 0.1:
		hero.try_dash(dodge)
		return dodge

	var nearest := combat.find_nearest_enemy(hero.position, 42.0)
	if nearest.is_empty():
		# Walk toward north Boss Sanctuary
		var to_boss := Vector2(OpenWorldMap.BOSS_CENTER.x - hero.position.x, OpenWorldMap.BOSS_CENTER.y - hero.position.z)
		if to_boss.length() > 8.0:
			return to_boss.normalized()
		return Vector2.ZERO

	var ep := (nearest["node"] as Node3D).position
	var rel := Vector2(ep.x - hero.position.x, ep.z - hero.position.z)
	var dist := rel.length()
	var is_staff := state.get_combat_mode().begins_with("staff")
	var desired_range := 7.2 if is_staff else 2.2

	if dist <= desired_range + 3.5:
		if combat.cd_ult <= 0.0:
			combat.trigger_ultimate()
		elif combat.cd_skill2 <= 0.0:
			combat.trigger_skill_2()
		elif combat.cd_skill1 <= 0.0:
			combat.trigger_skill_1()
		elif combat.cd_basic <= 0.0:
			combat.trigger_basic_attack()

	if dist > desired_range:
		return rel.normalized()
	elif is_staff and dist < 4.5:
		return -rel.normalized()
	return Vector2.ZERO


func _update_camera(delta: float) -> void:
	_trauma = maxf(0.0, _trauma - delta * 1.9)
	var shake_amt := _trauma * _trauma * 0.45
	var shake := Vector3(_rng.randf_range(-shake_amt, shake_amt), _rng.randf_range(-shake_amt, shake_amt), 0.0)

	var target_cam_pos: Vector3
	var target_look: Vector3
	var showcase := hud.is_backpack_open()
	hero.set_showcase_mode(showcase)
	if showcase:
		# Close-up 2.5D showcase framing: hero cleanly centered above Backpack sheet
		target_cam_pos = hero.position + Vector3(0.0, 2.15, 7.8)
		target_look = hero.position + Vector3(0.0, -0.10, 0.0)
	else:
		# Crisp 2.5D quarter-view telephoto framing
		target_cam_pos = hero.position + Vector3(0.0, 14.2, 17.5)
		target_look = hero.position + Vector3(0.0, 1.1, -4.5)

	_cam_pos_smooth = _cam_pos_smooth.lerp(target_cam_pos, clampf(delta * 5.8, 0.0, 1.0))
	_cam_look_smooth = _cam_look_smooth.lerp(target_look, clampf(delta * 6.8, 0.0, 1.0))
	camera.position = _cam_pos_smooth + shake
	camera.look_at(_cam_look_smooth, Vector3.UP)


func _snap_camera() -> void:
	_cam_pos_smooth = hero.position + Vector3(0.0, 14.2, 17.5)
	_cam_look_smooth = hero.position + Vector3(0.0, 1.1, -4.5)
	camera.position = _cam_pos_smooth
	camera.look_at(_cam_look_smooth, Vector3.UP)


func _play_cue(cue: String) -> void:
	if _muted or _sfx_player == null:
		return
	if not _sfx_player.playing:
		_sfx_player.play()
	var pb := _sfx_player.get_stream_playback() as AudioStreamGeneratorPlayback
	if pb == null:
		return
	var frames := mini(pb.get_frames_available(), 1400)
	if frames <= 0:
		return
	var freq := 520.0
	match cue:
		"equip": freq = 760.0
		"orb": freq = 980.0
		"ultimate": freq = 340.0
		"hit": freq = 260.0
		"pillar": freq = 145.0
		"boss_defeat": freq = 880.0
	for i in range(frames):
		var t := float(i) / 22050.0
		var env := exp(-t * 14.0)
		var sample := sin(TAU * freq * t * (1.0 + 0.35 * env)) * env * 0.35
		pb.push_frame(Vector2(sample, sample))


# ---------------------------------------------------------------------------
# Closed-Loop MovieMaker Visual Verification Harness (--verify-phase=...)
# ---------------------------------------------------------------------------
func _init_verify_phase(phase: String) -> void:
	_verify_timer = 0.0
	_verify_step = 0
	if phase == "gear":
		hero.position = Vector3(0.0, world_map.get_height(0.0, 18.0), 18.0)
		hero.set_showcase_mode(true)
		hud.set_backpack_open(true)
		_cam_pos_smooth = hero.position + Vector3(0.0, 2.15, 7.8)
		_cam_look_smooth = hero.position + Vector3(0.0, -0.10, 0.0)
	elif phase == "slime":
		state.use_or_equip_backpack_index(0) # equip Crimson Staff
		state.use_or_equip_backpack_index(1) # equip Demon Wings
		for c in hero.get_children():
			if c.is_in_group("upgrade_burst"):
				hero.remove_child(c)
				c.free()
		hud.show_toast("")
		hero.position = Vector3(0.0, world_map.get_height(0.0, 10.5), 10.5)
		_snap_camera()
	elif phase == "boss":
		state.use_or_equip_backpack_index(0) # equip Crimson Staff
		state.use_or_equip_backpack_index(1) # equip Demon Wings
		for c in hero.get_children():
			if c.is_in_group("upgrade_burst"):
				hero.remove_child(c)
				c.free()
		hud.show_toast("")
		hero.position = Vector3(0.0, world_map.get_height(0.0, -40.5), -40.5)
		_snap_camera()


func _step_verify_phase(delta: float) -> void:
	_verify_timer += delta
	if _verify_phase == "gear":
		if _verify_step == 0 and _verify_timer >= 0.35:
			_verify_step = 1
			state.use_or_equip_backpack_index(0) # Equip Crimson Staff!
		elif _verify_step == 1 and _verify_timer >= 1.15:
			_verify_step = 2
			state.use_or_equip_backpack_index(1) # Equip Demon Wings!
	elif _verify_phase == "slime":
		if _verify_step == 0 and _verify_timer >= 0.25:
			_verify_step = 1
			combat.trigger_skill_1() # Fire Diamond Barrage
		elif _verify_step == 1 and _verify_timer >= 0.70:
			_verify_step = 2
			combat.trigger_skill_2() # Magenta Homing Ribbons
		elif _verify_timer > 0.9:
			_auto_hunt = true
	elif _verify_phase == "boss":
		if _verify_step == 0 and _verify_timer >= 0.20:
			_verify_step = 1
			combat.trigger_skill_2()
		elif _verify_step == 1 and _verify_timer >= 0.85:
			_verify_step = 2
			combat.trigger_ultimate() # Solar Chakram + Cut-in!
		elif _verify_timer > 1.2:
			_auto_hunt = true
