class_name CombatDirector
extends Node3D
## Manages open-world slime packs, the colossal Horned Arachnid Boss (with 3 readable telegraphs & purple void pillars),
## weapon-adaptive skills, glowing homing ribbons, fiery diamonds, solar chakram ultimate, orb vacuum drops, & damage popups.

signal damage_popup(world_pos: Vector3, amount: int, is_crit: bool, is_player_hit: bool)
signal cutin_requested(title: String, accent: Color)
signal boss_hud_updated(active: bool, boss_name: String, cur_hp: float, max_hp: float, bars_total: int)
signal camera_trauma(amount: float)
signal orb_collected(shards_gained: int, gold_gained: int, exp_gained: int)
signal sfx_cue(cue_name: String)

const SLIME_MINI_TEX := preload("res://assets/sprites/slime_mini.png")
const SLIME_AMBER_TEX := preload("res://assets/sprites/slime_amber.png")
const SLIME_KING_TEX := preload("res://assets/sprites/slime_king.png")
const BOSS_TEX := preload("res://assets/sprites/boss_arachnid.png")

const SPRITE_25D_SHADER := preload("res://shaders/sprite_25d_cel.gdshader")
const TELEGRAPH_SHADER := preload("res://shaders/ground_telegraph.gdshader")
const VOID_SHADER := preload("res://shaders/void_pillar.gdshader")
const CHAKRAM_SHADER := preload("res://shaders/solar_chakram.gdshader")
const FBM_NOISE := preload("res://shared/textures/noise_fbm.png")

var _world_map: OpenWorldMap = null
var _hero: HeroController = null
var _state: GameState = null

var _enemies: Array[Dictionary] = []     # Active slimes + boss
var _projectiles: Array[Dictionary] = [] # Hero ribbons, embers, sword waves
var _orbs: Array[Dictionary] = []        # Glowing ground drops that vacuum to player
var _hazards: Array[Dictionary] = []     # Active boss telegraphs -> eruptions
var _chakram_nodes: Array[Node3D] = []
var _camp_timers: Array[Dictionary] = [] # Respawnable open-world camps
var _boss_alive: bool = false
var _boss_level: int = 15

# Hero Cooldowns
var cd_basic: float = 0.0
var cd_skill1: float = 0.0 # Ember Barrage
var cd_skill2: float = 0.0 # Homing Ribbons
var cd_ult: float = 0.0    # Solar Chakram Storm
const MAX_CD_SKILL1 := 3.2
const MAX_CD_SKILL2 := 4.8
const MAX_CD_ULT := 9.5

var _ult_active_timer: float = 0.0
var _ult_tick_timer: float = 0.0
var _ult_center: Vector3 = Vector3.ZERO
var _rng := RandomNumberGenerator.new()


func setup(world_map: OpenWorldMap, hero: HeroController, state: GameState) -> void:
	_world_map = world_map
	_hero = hero
	_state = state
	_rng.seed = 90300

	_camp_timers = [
		{ "pos": Vector2(-1.5, 4.0), "kind": "meadow_south", "timer": 0.0, "active": false },
		{ "pos": Vector2(2.0, -14.0), "kind": "meadow_north", "timer": 0.0, "active": false },
		{ "pos": Vector2(25.0, -13.0), "kind": "crystal_grove", "timer": 0.0, "active": false },
		{ "pos": Vector2(-24.0, -16.0), "kind": "ruin_outpost", "timer": 0.0, "active": false },
	]
	for camp in _camp_timers:
		_spawn_camp(camp)
	spawn_boss()


func _spawn_camp(camp: Dictionary) -> void:
	camp["active"] = true
	var center: Vector2 = camp["pos"]
	var kind: String = str(camp["kind"])

	var offsets := [
		{ "dx": -2.4, "dz": 1.6, "type": "mini" },
		{ "dx": 2.2, "dz": 1.2, "type": "mini" },
		{ "dx": -1.8, "dz": -2.0, "type": "amber" },
		{ "dx": 2.4, "dz": -1.6, "type": "amber" },
	]
	if kind == "meadow_north" or kind == "crystal_grove":
		offsets.append({ "dx": 0.2, "dz": -0.6, "type": "king" })

	for item in offsets:
		var sx := center.x + float(item["dx"])
		var sz := center.y + float(item["dz"])
		_spawn_slime(Vector3(sx, _world_map.get_height(sx, sz), sz), str(item["type"]), camp)


func _spawn_slime(pos: Vector3, stype: String, camp_ref: Dictionary) -> void:
	var tex: Texture2D = SLIME_MINI_TEX
	var max_hp := 95.0
	var rad := 0.72
	var dmg := 12.0
	var quad_size := 1.45
	var shadow_rad := 0.62
	var sname := "초원 슬라임"
	if stype == "amber":
		tex = SLIME_AMBER_TEX
		max_hp = 155.0
		dmg = 16.0
		rad = 0.86
		quad_size = 1.72
		shadow_rad = 0.74
		sname = "호박 슬라임"
	elif stype == "king":
		tex = SLIME_KING_TEX
		max_hp = 420.0
		dmg = 24.0
		rad = 1.35
		quad_size = 2.65
		shadow_rad = 1.15
		sname = "황금 대왕 슬라임"

	var root := Node3D.new()
	root.position = pos
	add_child(root)

	var bb := _create_25d_billboard(tex, quad_size, shadow_rad, root)
	var mats: Array[ShaderMaterial] = [bb["mat"]]

	_enemies.append({
		"id": _rng.randi(),
		"is_boss": false,
		"stype": stype,
		"name": sname,
		"node": root,
		"model": bb["quad"],
		"shadow": bb["shadow"],
		"sprite_mat": bb["mat"],
		"base_scale": bb["base_scale"],
		"mats": mats,
		"hp": max_hp,
		"max_hp": max_hp,
		"radius": rad,
		"atk_dmg": dmg,
		"home": pos,
		"camp": camp_ref,
		"atk_cd": _rng.randf_range(0.6, 1.5),
		"hop_phase": _rng.randf_range(0.0, TAU),
		"hit_flash": 0.0,
		"lunge_timer": 0.0,
		"alive": true,
	})


func spawn_boss() -> void:
	if _boss_alive:
		return
	_boss_alive = true
	_world_map.set_boss_altar_active(false)

	var bpos := Vector3(OpenWorldMap.BOSS_CENTER.x, _world_map.get_height(OpenWorldMap.BOSS_CENTER.x, OpenWorldMap.BOSS_CENTER.y), OpenWorldMap.BOSS_CENTER.y)
	var root := Node3D.new()
	root.position = bpos
	add_child(root)

	var bb := _create_25d_billboard(BOSS_TEX, 5.4, 2.35, root)
	var mats: Array[ShaderMaterial] = [bb["mat"]]

	var scale_mult := 1.0 + float(_boss_level - 15) * 0.25
	var boss_hp := 4800.0 * scale_mult
	_enemies.append({
		"id": 99999,
		"is_boss": true,
		"stype": "boss",
		"name": "심연의 각수 거미군주 · 아라크노르 (Lv.%d)" % _boss_level,
		"node": root,
		"model": bb["quad"],
		"shadow": bb["shadow"],
		"sprite_mat": bb["mat"],
		"base_scale": bb["base_scale"],
		"mats": mats,
		"hp": boss_hp,
		"max_hp": boss_hp,
		"bars_total": 90,
		"radius": 2.45,
		"atk_dmg": 34.0 * scale_mult,
		"home": bpos,
		"camp": {},
		"atk_cd": 0.45,
		"pattern_idx": 2,
		"hit_flash": 0.0,
		"lunge_timer": 0.0,
		"alive": true,
	})


func step(delta: float) -> void:
	cd_basic = maxf(0.0, cd_basic - delta)
	cd_skill1 = maxf(0.0, cd_skill1 - delta)
	cd_skill2 = maxf(0.0, cd_skill2 - delta)
	cd_ult = maxf(0.0, cd_ult - delta)

	_step_camp_respawns(delta)
	_step_enemies(delta)
	_step_projectiles(delta)
	_step_hazards(delta)
	_step_ultimate(delta)
	_step_orbs(delta)
	_update_boss_hud()


func trigger_basic_attack() -> bool:
	if cd_basic > 0.0:
		return false
	var mode := _state.get_combat_mode()
	var is_staff := mode.begins_with("staff")
	cd_basic = 0.34 if is_staff else (0.32 if mode == "sword_astral" else 0.44)

	var target := find_nearest_enemy(_hero.position, 16.0)
	if target.is_empty():
		var dir := _hero.get_forward_dir()
		_hero.play_attack_anim(is_staff)
		if is_staff:
			_spawn_ribbon(_hero.get_staff_tip_world(), _hero.position + dir * 9.0, {}, _staff_color(mode), float(_state.atk) * 2.8)
		else:
			_spawn_melee_cleave(dir, mode)
		sfx_cue.emit("cast" if is_staff else "swing")
		return true

	var tpos: Vector3 = (target["node"] as Node3D).position
	_hero.face_world_point(tpos)
	_hero.play_attack_anim(is_staff)
	sfx_cue.emit("cast" if is_staff else "swing")

	if is_staff:
		var col := _staff_color(mode)
		var dmg_base := float(_state.atk) * 3.1
		_spawn_ribbon(_hero.get_staff_tip_world(), tpos + Vector3(0, 1.0, 0), target, col, dmg_base, -0.9)
		_spawn_ribbon(_hero.get_staff_tip_world(), tpos + Vector3(0, 1.0, 0), target, col, dmg_base * 0.85, 0.9)
	else:
		_spawn_melee_cleave((tpos - _hero.position).normalized(), mode)
	return true


func trigger_skill_1() -> bool:
	# Ember Diamond Barrage (frame_05.png!)
	if cd_skill1 > 0.0:
		return false
	cd_skill1 = MAX_CD_SKILL1
	var target := find_nearest_enemy(_hero.position, 18.0)
	if not target.is_empty():
		_hero.face_world_point((target["node"] as Node3D).position)
	_hero.play_attack_anim(true)
	sfx_cue.emit("fire_barrage")

	var fwd := _hero.get_forward_dir()
	var origin := _hero.get_staff_tip_world()
	for i in range(9):
		var spread := (float(i) - 4.0) * 0.12 + _rng.randf_range(-0.04, 0.04)
		var dir := fwd.rotated(Vector3.UP, spread)
		var spd := _rng.randf_range(13.5, 17.5)
		_spawn_ember(origin + Vector3(0, _rng.randf_range(-0.15, 0.25), 0), dir, spd, float(_state.atk) * 4.2)
	return true


func trigger_skill_2() -> bool:
	# Magenta/Pink Homing Arcane Ribbon Salvo (frame_06.png & frame_11.png!)
	if cd_skill2 > 0.0:
		return false
	cd_skill2 = MAX_CD_SKILL2
	_hero.play_attack_anim(true)
	sfx_cue.emit("arcane_salvo")

	var targets := _find_enemies_in_radius(_hero.position, 20.0)
	var mode := _state.get_combat_mode()
	var col := Color(1.0, 0.24, 0.68, 1.0) if mode == "staff_crimson" or mode == "melee_axe" else _staff_color(mode)
	var origin := _hero.get_staff_tip_world()

	for i in range(6):
		var tgt: Dictionary = {}
		if not targets.is_empty():
			tgt = targets[i % targets.size()]
			_hero.face_world_point((tgt["node"] as Node3D).position)
		var arc_side := (-1.8 + float(i) * 0.72)
		var fallback := _hero.position + _hero.get_forward_dir() * 10.0
		_spawn_ribbon(origin, fallback, tgt, col, float(_state.atk) * 5.2, arc_side)
	return true


func trigger_ultimate() -> bool:
	# Solar Chakram Storm + Golden Diamond Floor Rune + Anime Cut-in (frame_14.png!)
	if cd_ult > 0.0:
		return false
	cd_ult = MAX_CD_ULT
	_hero.play_ultimate_anim()
	cutin_requested.emit("태양륜 폭발 · SOLAR CHAKRAM!!", Color(1.0, 0.52, 0.16))
	camera_trauma.emit(0.45)
	sfx_cue.emit("ultimate")

	var target := find_nearest_enemy(_hero.position, 20.0)
	_ult_center = (target["node"] as Node3D).position if not target.is_empty() else (_hero.position + _hero.get_forward_dir() * 3.5)
	_ult_active_timer = 2.6
	_ult_tick_timer = 0.05

	# Spawn golden diamond rune under hero
	_spawn_floor_rune(_hero.position + Vector3(0, 0.08, 0), 3.4, 2.2)

	# Spawn twin giant spinning fiery solar rings around boss / impact center
	for c in _chakram_nodes:
		if is_instance_valid(c):
			c.queue_free()
	_chakram_nodes.clear()

	for idx in range(2):
		var ring := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(7.4, 7.4)
		ring.mesh = pm
		var sm := ShaderMaterial.new()
		sm.shader = CHAKRAM_SHADER
		sm.set_shader_parameter("noise_tex", FBM_NOISE)
		sm.set_shader_parameter("spin_speed", 4.6 if idx == 0 else -4.6)
		sm.set_shader_parameter("hdr_intensity", 3.5)
		ring.material_override = sm
		ring.position = _ult_center + Vector3(0.0, 1.45 + float(idx) * 0.65, 0.0)
		ring.rotation_degrees = Vector3(22.0 if idx == 0 else -18.0, float(idx) * 45.0, 18.0 if idx == 0 else -22.0)
		add_child(ring)
		_chakram_nodes.append(ring)
	return true


func find_nearest_enemy(from_pos: Vector3, max_dist: float) -> Dictionary:
	var best: Dictionary = {}
	var best_d2 := max_dist * max_dist
	for e in _enemies:
		if not bool(e["alive"]):
			continue
		var ep: Vector3 = (e["node"] as Node3D).position
		var d2 := Vector2(ep.x - from_pos.x, ep.z - from_pos.z).length_squared()
		if d2 < best_d2:
			best_d2 = d2
			best = e
	return best


func get_active_enemy_positions() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e in _enemies:
		if bool(e["alive"]):
			out.append({
				"pos": (e["node"] as Node3D).position,
				"is_boss": bool(e["is_boss"]),
			})
	return out


func get_dangerous_telegraph_avoidance(from_pos: Vector3) -> Vector2:
	# Used by Auto-Hunt AI to smartly dodge ground telegraphs!
	for hz in _hazards:
		var hp: Vector3 = hz["pos"]
		var rad: float = float(hz.get("radius", 3.0))
		var d := Vector2(from_pos.x - hp.x, from_pos.z - hp.z)
		if d.length() < rad + 1.2:
			if d.length() < 0.05:
				return Vector2(1.0, 0.0)
			return d.normalized()
	return Vector2.ZERO


func spawn_loot_orbs(world_pos: Vector3, count: int, burst_radius: float = 2.6, shard_val: int = 1) -> void:
	for i in range(count):
		var orb := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.14
		sm.height = 0.28
		sm.radial_segments = 10
		sm.rings = 6
		orb.mesh = sm
		var mat := StandardMaterial3D.new()
		var is_pink := (i % 3 == 0 and count >= 15)
		var col := Color(1.0, 0.45, 0.78) if is_pink else Color(0.95, 0.90, 0.48)
		mat.albedo_color = col
		mat.emission_enabled = true
		mat.emission = col
		mat.emission_energy_multiplier = 2.1
		orb.material_override = mat
		orb.position = world_pos + Vector3(0.0, 0.65, 0.0)
		add_child(orb)

		var ang := _rng.randf_range(0.0, TAU)
		var dist := _rng.randf_range(1.1, burst_radius)
		var land_x := world_pos.x + cos(ang) * dist
		var land_z := world_pos.z + sin(ang) * dist
		var land_pos := Vector3(land_x, _world_map.get_height(land_x, land_z) + 0.48, land_z)

		_orbs.append({
			"node": orb,
			"start": orb.position,
			"target": land_pos,
			"age": 0.0,
			"shards": shard_val,
			"gold": 25 if count < 15 else 65,
			"exp": 14,
			"magnet_range": 17.5 if count >= 15 else 9.0,
		})


func _step_camp_respawns(delta: float) -> void:
	for camp in _camp_timers:
		if bool(camp["active"]):
			var any_alive := false
			for e in _enemies:
				if bool(e["alive"]) and e.get("camp", null) == camp:
					any_alive = true
					break
			if not any_alive:
				camp["active"] = false
				camp["timer"] = 14.0
		else:
			camp["timer"] = float(camp["timer"]) - delta
			if float(camp["timer"]) <= 0.0:
				_spawn_camp(camp)


func _step_enemies(delta: float) -> void:
	var hpos := _hero.position
	for i in range(_enemies.size() - 1, -1, -1):
		var e := _enemies[i]
		if not bool(e["alive"]):
			continue
		var node := e["node"] as Node3D
		if not is_instance_valid(node):
			_enemies.remove_at(i)
			continue

		# Hit-flash decay
		if float(e["hit_flash"]) > 0.0:
			e["hit_flash"] = maxf(0.0, float(e["hit_flash"]) - delta * 5.2)
			for sm in e["mats"]:
				(sm as ShaderMaterial).set_shader_parameter("hit_flash_amount", float(e["hit_flash"]))

		var dist := Vector2(hpos.x - node.position.x, hpos.z - node.position.z).length()
		var is_boss := bool(e["is_boss"])

		if is_boss:
			_step_boss_ai(e, node, hpos, dist, delta)
		else:
			_step_slime_ai(e, node, hpos, dist, delta)


func _step_slime_ai(e: Dictionary, node: Node3D, hpos: Vector3, dist: float, delta: float) -> void:
	var quad := e["model"] as MeshInstance3D
	var shadow := e["shadow"] as MeshInstance3D
	var sm := e["sprite_mat"] as ShaderMaterial
	var bs: Vector3 = e["base_scale"]
	var home: Vector3 = e["home"]
	var hopping := false

	if dist < 11.5:
		var dir := Vector3(hpos.x - node.position.x, 0.0, hpos.z - node.position.z)
		if absf(dir.x) > 0.2 and sm != null:
			sm.set_shader_parameter("flip_x", dir.x > 0.0)
		if dir.length() > float(e["radius"]) + 0.75:
			var step_v := dir.normalized() * 2.45 * delta
			node.position += step_v
			node.position.y = _world_map.get_height(node.position.x, node.position.z)
			hopping = true
		else:
			e["atk_cd"] = float(e["atk_cd"]) - delta
			if float(e["atk_cd"]) <= 0.0:
				e["atk_cd"] = 1.65
				e["lunge_timer"] = 0.26
				_damage_hero(float(e["atk_dmg"]))
	else:
		var to_home := Vector3(home.x - node.position.x, 0.0, home.z - node.position.z)
		if to_home.length() > 1.5:
			node.position += to_home.normalized() * 1.5 * delta
			node.position.y = _world_map.get_height(node.position.x, node.position.z)
			hopping = true

	var hop_spd := 6.8 if hopping else 3.2
	var phase := float(e["hop_phase"]) + delta * hop_spd
	e["hop_phase"] = phase
	var hop_arc := absf(sin(phase))
	var lunge_t := maxf(0.0, float(e.get("lunge_timer", 0.0)) - delta)
	e["lunge_timer"] = lunge_t
	var lift := (hop_arc * (0.38 if hopping else 0.14)) + (sin(lunge_t * 12.0) * 0.22 if lunge_t > 0.0 else 0.0)
	if is_instance_valid(quad):
		quad.position.y = 0.02 + maxf(0.0, lift)
		var squash := clampf(1.0 - (hop_arc - 0.35) * 0.22, 0.88, 1.14)
		quad.scale = Vector3(bs.x * squash, bs.y * (2.0 - squash), 1.0)
	if is_instance_valid(shadow):
		var sh_sc := 1.0 - hop_arc * (0.20 if hopping else 0.08)
		shadow.scale = Vector3(sh_sc, 1.0, sh_sc)


func _step_boss_ai(e: Dictionary, node: Node3D, hpos: Vector3, dist: float, delta: float) -> void:
	var quad := e["model"] as MeshInstance3D
	var sm := e["sprite_mat"] as ShaderMaterial
	var bs: Vector3 = e["base_scale"]
	var t_sec := float(Time.get_ticks_msec()) * 0.001

	if dist > 21.0:
		if is_instance_valid(quad):
			var idle_b := sin(t_sec * 2.2)
			quad.position.y = 0.02
			quad.scale = Vector3(bs.x * (1.0 + idle_b * 0.022), bs.y * (1.0 - idle_b * 0.022), 1.0)
		return

	var to_hero := Vector3(hpos.x - node.position.x, 0.0, hpos.z - node.position.z)
	if absf(to_hero.x) > 0.35 and sm != null:
		sm.set_shader_parameter("flip_x", to_hero.x > 0.0)

	var walking := false
	if dist > 6.4:
		var move_v := to_hero.normalized() * 1.9 * delta
		var next_b := node.position + move_v
		if Vector2(next_b.x - OpenWorldMap.BOSS_CENTER.x, next_b.z - OpenWorldMap.BOSS_CENTER.y).length() < 7.5:
			node.position = next_b
			node.position.y = _world_map.get_height(node.position.x, node.position.z)
			walking = true

	var lunge_t := maxf(0.0, float(e.get("lunge_timer", 0.0)) - delta)
	e["lunge_timer"] = lunge_t
	if is_instance_valid(quad):
		if lunge_t > 0.0:
			var p := lunge_t / 0.45
			var rear := sin(p * PI)
			quad.position.y = 0.02 + rear * 0.55
			quad.scale = Vector3(bs.x * (1.0 - rear * 0.06), bs.y * (1.0 + rear * 0.16), 1.0)
		elif walking:
			var stomp := absf(sin(t_sec * 6.4))
			quad.position.y = 0.02 + stomp * 0.18
			quad.scale = Vector3(bs.x * (1.0 + stomp * 0.04), bs.y * (1.0 - stomp * 0.04), 1.0)
		else:
			var pulse := sin(t_sec * 2.6)
			quad.position.y = 0.02
			quad.scale = Vector3(bs.x * (1.0 + pulse * 0.028), bs.y * (1.0 - pulse * 0.028), 1.0)

	e["atk_cd"] = float(e["atk_cd"]) - delta
	if float(e["atk_cd"]) <= 0.0:
		var pat := int(e["pattern_idx"]) % 3
		e["pattern_idx"] = pat + 1
		e["atk_cd"] = 3.2
		e["lunge_timer"] = 0.45
		var b_dmg := float(e["atk_dmg"])

		if pat == 0:
			# Pattern 0: Cyan Sweeping Arc Cone Telegraph (frame_09.png / 00:15!)
			var dir_ang := atan2(to_hero.x, to_hero.z)
			_spawn_hazard({
				"kind": "cone",
				"pos": Vector3(node.position.x, node.position.y + 0.07, node.position.z),
				"yaw": atan2(-to_hero.x, -to_hero.z),
				"radius": 10.2,
				"half_ang": 0.85,
				"duration": 0.95,
				"elapsed": 0.0,
				"dmg": b_dmg * 1.1,
				"dir_ang": dir_ang,
			})
		elif pat == 1:
			# Pattern 1: 4-Lane Orange Fan Beam Telegraph (frame_10.png!)
			var base_yaw := atan2(-to_hero.x, -to_hero.z)
			for k in range(4):
				var offset_ang := (float(k) - 1.5) * 0.36
				_spawn_hazard({
					"kind": "beam",
					"pos": Vector3(node.position.x, node.position.y + 0.08, node.position.z),
					"yaw": base_yaw + offset_ang,
					"radius": 12.5,
					"width": 1.75,
					"duration": 0.90,
					"elapsed": 0.0,
					"dmg": b_dmg * 1.15,
				})
		else:
			# Pattern 2: 4 Circular Hazard Rings -> 4 Towering Purple Shadow Lightning Pillars (frame_12.png!)
			for k in range(4):
				var ppos := hpos if k == 0 else Vector3(
					OpenWorldMap.BOSS_CENTER.x + _rng.randf_range(-8.2, 8.2),
					node.position.y,
					OpenWorldMap.BOSS_CENTER.y + _rng.randf_range(-5.5, 9.0)
				)
				_spawn_hazard({
					"kind": "pillar",
					"pos": Vector3(ppos.x, _world_map.get_height(ppos.x, ppos.z) + 0.08, ppos.z),
					"yaw": 0.0,
					"radius": 2.45,
					"duration": 0.85,
					"elapsed": 0.0,
					"dmg": b_dmg * 1.3,
				})


func _spawn_hazard(hz: Dictionary) -> void:
	var plane := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	var kind := str(hz["kind"])
	var sm := ShaderMaterial.new()
	sm.shader = TELEGRAPH_SHADER

	if kind == "cone":
		var r := float(hz["radius"])
		pm.size = Vector2(r * 2.0, r * 2.0)
		sm.set_shader_parameter("shape_mode", 1)
		sm.set_shader_parameter("main_color", Color(0.24, 0.72, 1.0, 0.72))
		sm.set_shader_parameter("rim_color", Color(0.55, 0.96, 1.0, 0.95))
		sm.set_shader_parameter("fan_half_angle", float(hz.get("half_ang", 0.85)))
	elif kind == "beam":
		var ln := float(hz["radius"])
		var wd := float(hz["width"])
		pm.size = Vector2(wd, ln)
		sm.set_shader_parameter("shape_mode", 2)
		sm.set_shader_parameter("main_color", Color(1.0, 0.42, 0.10, 0.78))
		sm.set_shader_parameter("rim_color", Color(1.0, 0.82, 0.25, 0.95))
		# Offset forward along -Z
		var fwd := Vector3(-sin(float(hz["yaw"])), 0.0, -cos(float(hz["yaw"])))
		plane.position = (hz["pos"] as Vector3) + fwd * (ln * 0.5)
	else:
		var r2 := float(hz["radius"])
		pm.size = Vector2(r2 * 2.0, r2 * 2.0)
		sm.set_shader_parameter("shape_mode", 0)
		sm.set_shader_parameter("main_color", Color(1.0, 0.36, 0.08, 0.82))
		sm.set_shader_parameter("rim_color", Color(1.0, 0.78, 0.24, 0.98))

	plane.mesh = pm
	plane.material_override = sm
	if kind != "beam":
		plane.position = hz["pos"]
	plane.rotation.y = float(hz["yaw"])
	add_child(plane)
	hz["mesh"] = plane
	hz["mat"] = sm
	_hazards.append(hz)


func _step_hazards(delta: float) -> void:
	for i in range(_hazards.size() - 1, -1, -1):
		var hz := _hazards[i]
		hz["elapsed"] = float(hz["elapsed"]) + delta
		var dur := float(hz["duration"])
		var p := clampf(float(hz["elapsed"]) / dur, 0.0, 1.0)
		(hz["mat"] as ShaderMaterial).set_shader_parameter("progress", p)

		if p >= 1.0:
			_detonate_hazard(hz)
			var m := hz["mesh"] as Node3D
			if is_instance_valid(m):
				m.queue_free()
			_hazards.remove_at(i)


func _detonate_hazard(hz: Dictionary) -> void:
	var kind := str(hz["kind"])
	var pos: Vector3 = hz["pos"]
	var hpos := _hero.position
	var dmg := float(hz["dmg"])
	var hit := false

	if kind == "pillar":
		_spawn_void_pillar_vfx(pos, float(hz["radius"]))
		sfx_cue.emit("pillar")
		camera_trauma.emit(0.32)
		if Vector2(hpos.x - pos.x, hpos.z - pos.z).length() <= float(hz["radius"]):
			hit = true
	elif kind == "beam":
		var yaw := float(hz["yaw"])
		var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
		var right := Vector3(fwd.z, 0.0, -fwd.x)
		var rel := Vector3(hpos.x - pos.x, 0.0, hpos.z - pos.z)
		var along := rel.dot(fwd)
		var perp := absf(rel.dot(right))
		if along >= 0.0 and along <= float(hz["radius"]) and perp <= float(hz["width"]) * 0.55:
			hit = true
		sfx_cue.emit("beam_blast")
	elif kind == "cone":
		var rel2 := Vector2(hpos.x - pos.x, hpos.z - pos.z)
		if rel2.length() <= float(hz["radius"]):
			var yaw2 := float(hz["yaw"])
			var fwd2 := Vector2(-sin(yaw2), -cos(yaw2)).normalized()
			if rel2.length() < 0.5 or fwd2.angle_to(rel2.normalized()) <= float(hz["half_ang"]):
				hit = true
		camera_trauma.emit(0.24)
		sfx_cue.emit("cone_slam")

	if hit:
		_damage_hero(dmg)


func _spawn_void_pillar_vfx(pos: Vector3, rad: float) -> void:
	# Towering 3D Purple Shadow Lightning Pillar (frame_12.png!)
	var holder := Node3D.new()
	holder.position = pos
	add_child(holder)

	var cyl := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = rad * 0.56
	cm.bottom_radius = rad * 0.68
	cm.height = 9.5
	cm.radial_segments = 14
	cm.cap_top = false
	cm.cap_bottom = false
	cyl.mesh = cm
	var sm := ShaderMaterial.new()
	sm.shader = VOID_SHADER
	sm.set_shader_parameter("noise_tex", FBM_NOISE)
	sm.set_shader_parameter("hdr_intensity", 3.4)
	cyl.material_override = sm
	cyl.position = Vector3(0.0, 4.75, 0.0)
	holder.add_child(cyl)

	var tw := create_tween()
	tw.tween_method(func(v: float) -> void: sm.set_shader_parameter("fade_alpha", v), 1.0, 0.0, 0.72)
	tw.tween_callback(holder.queue_free)


func _spawn_floor_rune(pos: Vector3, size_m: float, dur: float) -> void:
	var plane := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(size_m, size_m)
	plane.mesh = pm
	var sm := ShaderMaterial.new()
	sm.shader = TELEGRAPH_SHADER
	sm.set_shader_parameter("shape_mode", 3)
	sm.set_shader_parameter("main_color", Color(1.0, 0.65, 0.16, 0.9))
	sm.set_shader_parameter("rim_color", Color(1.0, 0.94, 0.55, 1.0))
	sm.set_shader_parameter("hdr_intensity", 2.8)
	plane.material_override = sm
	plane.position = pos
	add_child(plane)
	var tw := create_tween()
	tw.tween_property(plane, "rotation:y", PI * 0.5, dur)
	tw.parallel().tween_method(func(v: float) -> void: sm.set_shader_parameter("hdr_intensity", v), 2.8, 0.0, dur)
	tw.tween_callback(plane.queue_free)


func _step_ultimate(delta: float) -> void:
	if _ult_active_timer <= 0.0:
		return
	_ult_active_timer -= delta
	_ult_tick_timer -= delta

	# Keep spinning chakrams tracking nearest target or center
	var tgt := find_nearest_enemy(_ult_center, 12.0)
	if not tgt.is_empty():
		_ult_center = _ult_center.lerp((tgt["node"] as Node3D).position, clampf(delta * 5.0, 0.0, 1.0))
	for idx in range(_chakram_nodes.size()):
		var ring := _chakram_nodes[idx]
		if is_instance_valid(ring):
			ring.position = _ult_center + Vector3(0.0, 1.45 + float(idx) * 0.65, 0.0)
			ring.rotate_y(delta * (5.2 if idx == 0 else -5.2))

	if _ult_tick_timer <= 0.0:
		_ult_tick_timer = 0.24
		var targets := _find_enemies_in_radius(_ult_center, 5.2)
		for e in targets:
			_apply_damage_to_enemy(e, float(_state.atk) * 3.8, true)

	if _ult_active_timer <= 0.0:
		for c in _chakram_nodes:
			if is_instance_valid(c):
				c.queue_free()
		_chakram_nodes.clear()


func _spawn_ribbon(start: Vector3, fallback_end: Vector3, target: Dictionary, col: Color, dmg: float, side_curve: float = 0.0) -> void:
	var bead := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.11
	sm.height = 0.56
	bead.mesh = sm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = col
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = 2.4
	bead.material_override = mat
	bead.position = start
	bead.rotation_degrees.x = 90.0
	add_child(bead)

	var dir := (fallback_end - start).normalized()
	if dir.length_squared() < 0.01:
		dir = _hero.get_forward_dir()
	var perp := Vector3(-dir.z, 0.0, dir.x) * side_curve

	_projectiles.append({
		"kind": "ribbon",
		"node": bead,
		"target": target,
		"pos": start,
		"vel": (dir * 14.0) + perp * 4.5 + Vector3(0, 1.6, 0),
		"dmg": dmg,
		"col": col,
		"life": 1.35,
		"radius": 0.85,
		"trail_timer": 0.0,
	})


func _spawn_ember(origin: Vector3, dir: Vector3, speed: float, dmg: float) -> void:
	var diamond := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.36, 0.36, 0.36)
	diamond.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.56, 0.14)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.38, 0.08)
	mat.emission_energy_multiplier = 3.8
	diamond.material_override = mat
	diamond.position = origin
	diamond.rotation_degrees = Vector3(45, 45, 0)
	add_child(diamond)

	_projectiles.append({
		"kind": "ember",
		"node": diamond,
		"target": {},
		"pos": origin,
		"vel": dir * speed,
		"dmg": dmg,
		"col": Color(1.0, 0.48, 0.14),
		"life": 0.85,
		"radius": 1.15,
		"trail_timer": 0.0,
	})


func _spawn_melee_cleave(dir: Vector3, mode: String) -> void:
	var is_sword := (mode == "sword_astral")
	var col := Color(0.28, 0.90, 1.0) if is_sword else Color(1.0, 0.65, 0.25)
	var center := _hero.position + dir * 2.1 + Vector3(0.0, 0.9, 0.0)
	_spawn_spark_burst(center, col, 1.6)
	var hits := _find_enemies_in_radius(center, 2.9 if is_sword else 2.5)
	for e in hits:
		_apply_damage_to_enemy(e, float(_state.atk) * (4.4 if is_sword else 3.8), is_sword)
	if is_sword:
		_spawn_ember(_hero.get_staff_tip_world(), dir, 17.5, float(_state.atk) * 3.4)


func _step_projectiles(delta: float) -> void:
	for i in range(_projectiles.size() - 1, -1, -1):
		var pr := _projectiles[i]
		pr["life"] = float(pr["life"]) - delta
		var node := pr["node"] as Node3D
		if float(pr["life"]) <= 0.0 or not is_instance_valid(node):
			if is_instance_valid(node):
				node.queue_free()
			_projectiles.remove_at(i)
			continue

		var pos: Vector3 = pr["pos"]
		var vel: Vector3 = pr["vel"]
		if str(pr["kind"]) == "ribbon":
			var tgt: Dictionary = pr["target"]
			if not tgt.is_empty() and bool(tgt.get("alive", false)):
				var tpos := (tgt["node"] as Node3D).position + Vector3(0.0, 1.15, 0.0)
				var desired := (tpos - pos).normalized() * 19.0
				vel = vel.lerp(desired, clampf(delta * 8.5, 0.0, 1.0))
			# Spawn glowing fading ribbon tail beads
			pr["trail_timer"] = float(pr["trail_timer"]) - delta
			if float(pr["trail_timer"]) <= 0.0:
				pr["trail_timer"] = 0.032
				_spawn_ribbon_afterimage(pos, pr["col"] as Color)
		else:
			node.rotate_y(delta * 10.0)
			node.rotate_x(delta * 8.0)

		pos += vel * delta
		pr["pos"] = pos
		pr["vel"] = vel
		node.position = pos
		if vel.length_squared() > 0.05 and str(pr["kind"]) == "ribbon":
			node.look_at(pos + vel, Vector3.UP)

		# Hit check against enemies
		var hit_enemy: Dictionary = {}
		for e in _enemies:
			if not bool(e["alive"]):
				continue
			var ep := (e["node"] as Node3D).position + Vector3(0.0, 1.0, 0.0)
			var hr := float(e["radius"]) + float(pr["radius"])
			if Vector2(ep.x - pos.x, ep.z - pos.z).length() <= hr:
				hit_enemy = e
				break

		if not hit_enemy.is_empty():
			_spawn_spark_burst(pos, pr["col"] as Color, 1.15)
			_apply_damage_to_enemy(hit_enemy, float(pr["dmg"]), false)
			node.queue_free()
			_projectiles.remove_at(i)


func _spawn_ribbon_afterimage(pos: Vector3, col: Color) -> void:
	var seg := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.08
	sm.height = 0.22
	sm.radial_segments = 6
	sm.rings = 4
	seg.mesh = sm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = col
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = 1.9
	seg.material_override = mat
	seg.position = pos
	add_child(seg)
	var tw := create_tween()
	tw.tween_property(seg, "scale", Vector3.ONE * 0.15, 0.22)
	tw.parallel().tween_property(mat, "albedo_color:a", 0.0, 0.22)
	tw.tween_callback(seg.queue_free)


func _spawn_spark_burst(pos: Vector3, col: Color, burst_scale: float) -> void:
	var ring := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.42 * burst_scale
	sm.height = 0.84 * burst_scale
	sm.radial_segments = 8
	sm.rings = 5
	ring.mesh = sm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = col
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = 3.8
	ring.material_override = mat
	ring.position = pos
	add_child(ring)
	var tw := create_tween()
	tw.tween_property(ring, "scale", Vector3.ONE * 1.9, 0.18)
	tw.parallel().tween_property(mat, "albedo_color:a", 0.0, 0.18)
	tw.tween_callback(ring.queue_free)


func _apply_damage_to_enemy(e: Dictionary, raw_dmg: float, force_crit: bool) -> void:
	if not bool(e["alive"]):
		return
	var is_crit := force_crit or (_rng.randf() < _state.crit_rate)
	var final_dmg := int(round(raw_dmg * _rng.randf_range(0.92, 1.12) * (1.68 if is_crit else 1.0) * 14.0))
	e["hp"] = maxf(0.0, float(e["hp"]) - float(final_dmg) / 14.0)
	e["hit_flash"] = 1.0

	var node := e["node"] as Node3D
	var hit_pos := node.position + Vector3(_rng.randf_range(-0.6, 0.6), 2.1 if bool(e["is_boss"]) else 1.2, 0.0)
	damage_popup.emit(hit_pos, final_dmg, is_crit, false)
	sfx_cue.emit("hit")

	if float(e["hp"]) <= 0.0:
		_on_enemy_killed(e)


func _on_enemy_killed(e: Dictionary) -> void:
	e["alive"] = false
	var node := e["node"] as Node3D
	var epos := node.position
	var is_boss := bool(e["is_boss"])

	if is_boss:
		_boss_alive = false
		_state.boss_defeated_count += 1
		_boss_level += 5
		_world_map.set_boss_altar_active(true)
		camera_trauma.emit(0.75)
		sfx_cue.emit("boss_defeat")
		_spawn_spark_burst(epos + Vector3(0, 1.5, 0), Color(1.0, 0.62, 0.85), 4.2)
		# Colossal 42-Orb Boss Loot Fountain (frame_15.png!)
		spawn_loot_orbs(epos, 42, 7.2, 1)
		_state.add_to_backpack("boss_trophy", 1)
		if _state.boss_defeated_count == 1:
			_state.add_to_backpack("staff_gold", 1)
	else:
		_state.slimes_defeated += 1
		sfx_cue.emit("slime_pop")
		_spawn_spark_burst(epos + Vector3(0, 0.5, 0), Color(1.0, 0.45, 0.82), 1.25)
		var orb_cnt := 8 if str(e["stype"]) == "king" else 4
		spawn_loot_orbs(epos, orb_cnt, 2.2, 1)
		if str(e["stype"]) == "king":
			_state.add_to_backpack("mana_gem", 1)

	node.queue_free()


func _damage_hero(raw_dmg: float) -> void:
	if _hero.is_invulnerable():
		return
	var mitigated := maxf(4.0, raw_dmg - float(_state.def_val) * 0.45)
	_state.current_hp = maxf(1.0, _state.current_hp - mitigated)
	_hero.trigger_hit_flash()
	damage_popup.emit(_hero.position + Vector3(0, 1.6, 0), int(round(mitigated)), false, true)
	camera_trauma.emit(0.18)
	_state.state_changed.emit()


func _step_orbs(delta: float) -> void:
	var hpos := _hero.position + Vector3(0.0, 0.85, 0.0)
	for i in range(_orbs.size() - 1, -1, -1):
		var ob := _orbs[i]
		ob["age"] = float(ob["age"]) + delta
		var age := float(ob["age"])
		var node := ob["node"] as Node3D
		if not is_instance_valid(node):
			_orbs.remove_at(i)
			continue

		if age < 0.42:
			var t := age / 0.42
			var p: Vector3 = (ob["start"] as Vector3).lerp(ob["target"] as Vector3, t)
			p.y += sin(t * PI) * 1.45
			node.position = p
		else:
			var dist := node.position.distance_to(hpos)
			if dist < float(ob["magnet_range"]):
				var pull_speed := 12.0 + (age * 16.0)
				node.position = node.position.move_toward(hpos, pull_speed * delta)
				if node.position.distance_to(hpos) < 0.72:
					var sh := int(ob["shards"])
					var gd := int(ob["gold"])
					var xp := int(ob["exp"])
					_state.grant_rewards(gd, sh, xp)
					orb_collected.emit(sh, gd, xp)
					sfx_cue.emit("orb")
					node.queue_free()
					_orbs.remove_at(i)
					continue
			else:
				var base_y := (ob["target"] as Vector3).y
				node.position.y = base_y + sin(age * 4.5) * 0.14


func _update_boss_hud() -> void:
	var hpos := _hero.position
	for e in _enemies:
		if bool(e["alive"]) and bool(e["is_boss"]):
			var bp := (e["node"] as Node3D).position
			var dist := Vector2(bp.x - hpos.x, bp.z - hpos.z).length()
			boss_hud_updated.emit(dist <= 22.0, str(e["name"]), float(e["hp"]), float(e["max_hp"]), int(e["bars_total"]))
			return
	boss_hud_updated.emit(false, "", 0.0, 1.0, 90)


func _find_enemies_in_radius(center: Vector3, rad: float) -> Array[Dictionary]:
	var res: Array[Dictionary] = []
	var r2 := rad * rad
	for e in _enemies:
		if not bool(e["alive"]):
			continue
		var ep := (e["node"] as Node3D).position
		if Vector2(ep.x - center.x, ep.z - center.z).length_squared() <= r2 + float(e["radius"]) * float(e["radius"]):
			res.append(e)
	return res


func _staff_color(mode: String) -> Color:
	match mode:
		"staff_azure":
			return Color(0.28, 0.84, 1.0, 1.0)
		"staff_gold":
			return Color(1.0, 0.82, 0.24, 1.0)
		_:
			return Color(1.0, 0.28, 0.68, 1.0)


func _create_25d_billboard(tex: Texture2D, quad_size: float, shadow_radius: float, parent: Node3D) -> Dictionary:
	var quad := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(1.0, 1.0)
	quad.mesh = qm
	quad.scale = Vector3(quad_size, quad_size, 1.0)
	quad.position = Vector3(0.0, 0.02, 0.0)
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var sm := ShaderMaterial.new()
	sm.shader = SPRITE_25D_SHADER
	sm.set_shader_parameter("albedo_tex", tex)
	sm.set_shader_parameter("y_pivot_offset", 0.5)
	sm.set_shader_parameter("alpha_cutoff", 0.30)
	sm.set_shader_parameter("hit_flash_amount", 0.0)
	quad.material_override = sm
	parent.add_child(quad)

	var shadow := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = shadow_radius
	cyl.bottom_radius = shadow_radius
	cyl.height = 0.02
	cyl.radial_segments = 16
	shadow.mesh = cyl
	var sh_mat := StandardMaterial3D.new()
	sh_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sh_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sh_mat.albedo_color = Color(0.04, 0.06, 0.10, 0.48)
	shadow.material_override = sh_mat
	shadow.position = Vector3(0.0, 0.03, 0.0)
	parent.add_child(shadow)

	return {
		"quad": quad,
		"shadow": shadow,
		"mat": sm,
		"base_scale": Vector3(quad_size, quad_size, 1.0),
	}
