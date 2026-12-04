class_name GameState
extends Node
## Core RPG progression, stats, equipment, backpack, and open-world quest state.

signal state_changed()
signal item_equipped(slot_name: String, item_id: String, item_data: Dictionary)
signal item_used(item_id: String, message: String)
signal level_up(new_level: int)

const CATALOG_PATH := "res://data/game_catalog.json"

var catalog: Dictionary = {}
var hero_name: String = "펀치퀸"
var level: int = 15
var exp: int = 0
var exp_to_next: int = 240
var gold: int = 78654
var shards: int = 37
var current_hp: float = 316.0
var max_hp: float = 316.0
var atk: int = 11
var def_val: int = 28
var crit_rate: float = 0.16
var move_speed: float = 6.8
var combat_power: int = 72900

var perm_atk_bonus: int = 0
var perm_hp_bonus: int = 0
var weapon_enhance_levels: Dictionary = {} # item_id -> int

var equipped: Dictionary = {
	"armor": "armor_gothic",
	"helm": "hair_twintail",
	"weapon": "axe_iron",
	"wing": "",
	"gloves": "gloves_rose",
	"boots": "boots_crimson",
}
var backpack: Array[Dictionary] = [] # [{ "id": String, "qty": int }]
var last_equipped_slot: String = ""

# Open-world quest / tracking
var slimes_defeated: int = 0
var chests_opened: int = 0
var boss_defeated_count: int = 0
var has_swapped_gear: bool = false
var current_zone_name: String = "여명의 숲 입구"


func load_from_catalog() -> void:
	var f := FileAccess.open(CATALOG_PATH, FileAccess.READ)
	if f == null:
		push_error("Failed to open game_catalog.json")
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Invalid JSON in game_catalog.json")
		return
	catalog = parsed as Dictionary
	var h: Dictionary = catalog.get("hero", {})
	hero_name = str(h.get("name", "펀치퀸"))
	level = int(h.get("level", 15))
	gold = int(h.get("start_gold", 78654))
	shards = int(h.get("start_shards", 37))

	var starter_eq: Dictionary = catalog.get("starter_equipped", {})
	for k in equipped.keys():
		equipped[k] = str(starter_eq.get(k, ""))

	backpack.clear()
	for entry in catalog.get("starter_backpack", []):
		if entry is Dictionary:
			backpack.append({
				"id": str(entry.get("id", "")),
				"qty": int(entry.get("qty", 1)),
			})
	recompute_stats(true)


func get_item(item_id: String) -> Dictionary:
	var items: Dictionary = catalog.get("items", {})
	return items.get(item_id, {})


func get_equipped_weapon_id() -> String:
	return str(equipped.get("weapon", "axe_iron"))


func get_equipped_wing_id() -> String:
	return str(equipped.get("wing", ""))


func get_combat_mode() -> String:
	var w := get_item(get_equipped_weapon_id())
	return str(w.get("combat_mode", "melee_axe"))


func recompute_stats(fill_hp_ratio: bool = false) -> void:
	var prev_max: float = maxf(max_hp, 1.0)
	var ratio: float = clampf(current_hp / prev_max, 0.0, 1.0)

	var h: Dictionary = catalog.get("hero", {})
	var base_atk: int = int(h.get("base_atk", 1)) + (level - 15) * 3 + perm_atk_bonus
	var base_def: int = int(h.get("base_def", 8)) + (level - 15) * 2
	var base_hp: int = int(h.get("base_hp", 128)) + (level - 15) * 26 + perm_hp_bonus
	var base_cp: int = int(h.get("base_cp", 56900)) + (level - 15) * 3800 + perm_atk_bonus * 900
	var crit_acc: float = float(h.get("base_crit", 0.12))
	var spd_acc: float = 6.6

	for slot_name in equipped.keys():
		var iid := str(equipped[slot_name])
		if iid.is_empty():
			continue
		var data := get_item(iid)
		if data.is_empty():
			continue
		var enh: int = int(weapon_enhance_levels.get(iid, 0))
		base_atk += int(data.get("atk", 0)) + enh * 4
		base_def += int(data.get("def", 0)) + enh * 1
		base_hp += int(data.get("hp", 0)) + enh * 14
		base_cp += int(data.get("cp", 0)) + enh * 3200
		crit_acc += float(data.get("crit", 0.0))
		spd_acc += float(data.get("speed_bonus", 0.0))

	atk = base_atk
	def_val = base_def
	max_hp = float(base_hp)
	crit_rate = clampf(crit_acc, 0.05, 0.85)
	move_speed = clampf(spd_acc, 5.5, 11.5)
	combat_power = base_cp

	if fill_hp_ratio:
		current_hp = max_hp
	else:
		current_hp = clampf(ratio * max_hp, 1.0, max_hp)
	state_changed.emit()


func use_or_equip_backpack_index(idx: int) -> bool:
	if idx < 0 or idx >= backpack.size():
		return false
	var entry := backpack[idx]
	var iid := str(entry.get("id", ""))
	var data := get_item(iid)
	if data.is_empty():
		return false

	var slot_name := str(data.get("slot", ""))
	if slot_name == "consumable":
		return _consume_item(idx, iid, data)

	if not equipped.has(slot_name):
		return false

	var prev_id := str(equipped[slot_name])
	equipped[slot_name] = iid
	last_equipped_slot = slot_name
	has_swapped_gear = true

	var qty := int(entry.get("qty", 1))
	if qty > 1:
		entry["qty"] = qty - 1
		if not prev_id.is_empty():
			add_to_backpack(prev_id, 1)
	else:
		if prev_id.is_empty():
			backpack.remove_at(idx)
		else:
			backpack[idx] = { "id": prev_id, "qty": 1 }

	recompute_stats(false)
	# Give minor bonus HP heal on upgrade equip
	current_hp = minf(max_hp, current_hp + 20.0)
	item_equipped.emit(slot_name, iid, data)
	state_changed.emit()
	return true


func _consume_item(idx: int, iid: String, data: Dictionary) -> bool:
	var msg := ""
	if data.has("heal_ratio"):
		var ratio := float(data.get("heal_ratio", 0.45))
		var heal_amt := max_hp * ratio
		current_hp = minf(max_hp, current_hp + heal_amt)
		msg = "%s 사용! 체력 +%d 회복" % [str(data.get("name", "사과")), int(round(heal_amt))]
	elif data.has("upgrade_weapon"):
		var wid := get_equipped_weapon_id()
		if wid.is_empty():
			return false
		var cur_lv: int = int(weapon_enhance_levels.get(wid, 0)) + int(data.get("upgrade_weapon", 1))
		weapon_enhance_levels[wid] = cur_lv
		var wname := str(get_item(wid).get("name", "무기"))
		msg = "%s +%d 강화 성공! (공격력/전투력 상승)" % [wname, cur_lv]
		last_equipped_slot = "weapon"
	elif data.has("permanent_atk"):
		var add_a := int(data.get("permanent_atk", 5))
		var add_h := int(data.get("permanent_hp", 50))
		perm_atk_bonus += add_a
		perm_hp_bonus += add_h
		msg = "거미군주의 영혼 흡수! 영구 공격 +%d / 생명 +%d" % [add_a, add_h]
	else:
		return false

	var qty := int(backpack[idx].get("qty", 1)) - 1
	if qty <= 0:
		backpack.remove_at(idx)
	else:
		backpack[idx]["qty"] = qty

	recompute_stats(false)
	item_used.emit(iid, msg)
	state_changed.emit()
	return true


func add_to_backpack(item_id: String, qty: int = 1) -> void:
	if item_id.is_empty() or get_item(item_id).is_empty():
		return
	var data := get_item(item_id)
	if str(data.get("slot", "")) == "consumable":
		for entry in backpack:
			if str(entry.get("id", "")) == item_id:
				entry["qty"] = int(entry.get("qty", 1)) + qty
				state_changed.emit()
				return
	if backpack.size() < 20:
		backpack.append({ "id": item_id, "qty": qty })
	else:
		gold += 450 * qty
	state_changed.emit()


func grant_rewards(add_gold: int, add_shards: int, add_exp: int) -> void:
	gold += add_gold
	shards += add_shards
	exp += add_exp
	while exp >= exp_to_next:
		exp -= exp_to_next
		level += 1
		exp_to_next = int(round(exp_to_next * 1.25))
		recompute_stats(true)
		level_up.emit(level)
	state_changed.emit()


func format_cp() -> String:
	if combat_power >= 1000:
		return "%.1fK" % (float(combat_power) / 1000.0)
	return str(combat_power)


func get_quest_text() -> String:
	if not has_swapped_gear:
		return "목표 1: 우측 하단 [배낭]에서 스탭과 날개 장착하기"
	if slimes_defeated < 5:
		return "목표 2: 숲길을 따라 초원 슬라임 처치 (%d/5)" % slimes_defeated
	if boss_defeated_count < 1:
		return "목표 3: 북쪽 고대 룬 투기장의 거미군주 토벌!"
	return "자유 탐험: 오픈월드 보물상자(%d/2) & 각성 보스 재도전!" % mini(chests_opened, 2)
