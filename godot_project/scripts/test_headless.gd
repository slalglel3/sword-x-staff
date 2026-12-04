extends SceneTree
## Headless GDScript verification test suite for GameState, OpenWorldMap seamless terrain, and Combat progression.

func _init() -> void:
	var passed := 0
	var failed := 0

	# Test 1: GameState catalog & starter loadout
	var state := GameState.new()
	state.load_from_catalog()
	if state.hero_name == "펀치퀸" and state.level == 15 and state.atk == 17 and state.def_val == 30 and int(state.max_hp) == 316:
		passed += 1
	else:
		push_error("FAIL starter stats: atk=%d def=%d hp=%d" % [state.atk, state.def_val, int(state.max_hp)])
		failed += 1

	# Test 2: Equip Crimson Staff + Demon Wings + Weapon Enhance
	var base_cp := state.combat_power
	var ok_staff := state.use_or_equip_backpack_index(0) # staff_crimson
	var ok_wings := state.use_or_equip_backpack_index(1) # wings_demon
	if ok_staff and ok_wings and state.get_equipped_weapon_id() == "staff_crimson" and state.get_equipped_wing_id() == "wings_demon" and state.combat_power > base_cp + 15000:
		passed += 1
	else:
		push_error("FAIL gear equip: cp=%d base=%d" % [state.combat_power, base_cp])
		failed += 1

	# Test 3: OpenWorldMap seamless continuity (no sudden cliff drops > 0.65m per 1m step along entire trail!)
	var wmap := OpenWorldMap.new()
	var prev_h := wmap.get_height(0.0, 22.0)
	var max_step_delta := 0.0
	for z_i in range(22, -53, -1):
		var h := wmap.get_height(0.0, float(z_i))
		max_step_delta = maxf(max_step_delta, absf(h - prev_h))
		prev_h = h
	if max_step_delta < 0.65 and not is_nan(prev_h):
		passed += 1
	else:
		push_error("FAIL seamless open-world slope check: max_step_delta=%f" % max_step_delta)
		failed += 1

	# Test 4: Open-world zone naming & branch paths
	var z_start := wmap.get_zone_name(Vector3(0.0, 0.0, 20.0))
	var z_grove := wmap.get_zone_name(Vector3(28.0, 0.0, -14.0))
	var z_boss := wmap.get_zone_name(Vector3(0.0, 0.0, -52.0))
	if z_start == "여명의 숲 입구" and z_grove == "수정 영혼의 숲" and z_boss == "고대 룬 결계 투기장":
		passed += 1
	else:
		push_error("FAIL zone names: %s / %s / %s" % [z_start, z_grove, z_boss])
		failed += 1

	wmap.free()
	state.free()

	print("GODOT_HEADLESS_TESTS: passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)
