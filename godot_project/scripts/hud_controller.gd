class_name HudController
extends CanvasLayer
## Portrait-first responsive RPG HUD, Minimap Radar, Floating Damage Popups, Ultimate Cut-In,
## Virtual Analog Joystick, Action Skill Buttons, and Ornate Half-Screen Backpack/Equipment Drawer.

signal backpack_toggled(is_open: bool)
signal backpack_item_clicked(idx: int)
signal skill_pressed(skill_id: String) # "basic", "skill1", "skill2", "ult", "dash", "interact"
signal auto_hunt_toggled(enabled: bool)
signal mute_toggled(muted: bool)
signal respawn_boss_pressed()

const TEX_PORTRAIT := preload("res://assets/ui/hero_portrait.png")
const TEX_CUTIN := preload("res://assets/ui/cutin_ultimate.png")
const TEX_PANEL := preload("res://assets/ui/frames/ornate_panel.png")
const TEX_SLOT := preload("res://assets/ui/frames/slot_frame.png")
const TEX_SLOT_HI := preload("res://assets/ui/frames/slot_highlight.png")
const TEX_SHARD := preload("res://assets/ui/icons/star_shard.png")
const TEX_BOSS_ICON := preload("res://assets/ui/icons/boss_trophy.png")
const TEX_CHEST_ICON := preload("res://assets/ui/icons/chest_gold.png")
const FONT_BOLD := preload("res://assets/fonts/NanumSquareRoundB.ttf")

var _state: GameState = null
var _camera: Camera3D = null

# Top HUD
var _lbl_level: Label
var _lbl_name: Label
var _lbl_cp: Label
var _hp_fill: ColorRect
var _hp_label: Label
var _lbl_shards: Label
var _lbl_zone: Label
var _lbl_quest: Label
var _btn_auto: Button
var _btn_mute: Button
var _minimap: Control

# Boss HUD
var _boss_box: PanelContainer
var _boss_name_lbl: Label
var _boss_bar_ghost: ColorRect
var _boss_bar_fill: ColorRect
var _boss_seg_lbl: Label
var _boss_ghost_ratio: float = 1.0

# Gameplay Controls & Backpack
var _action_layer: Control
var _joystick: Control
var _joy_knob_offset: Vector2 = Vector2.ZERO
var _joy_active: bool = false
var _joy_touch_idx: int = -1
var _joy_vec: Vector2 = Vector2.ZERO

var _btn_cd_labels: Dictionary = {}
var _btn_interact: Button
var _btn_summon_boss: Button

var _backpack_panel: NinePatchRect
var _backpack_open: bool = false
var _bp_gold_lbl: Label
var _bp_shard_lbl: Label
var _bp_lv_lbl: Label
var _bp_atk_lbl: Label
var _bp_def_lbl: Label
var _bp_hp_lbl: Label
var _bp_feedback_lbl: Label
var _eq_slots_ui: Dictionary = {} # slot_name -> { "bg": TextureRect, "icon": TextureRect, "tag": Label }
var _bp_grid: GridContainer
var _stat_modal: PanelContainer
var _stat_modal_lbl: Label

# Overlays
var _damage_layer: Control
var _cutin_panel: PanelContainer
var _cutin_lbl: Label
var _toast_lbl: Label
var _toast_timer: float = 0.0
var _auto_enabled: bool = false
var _muted: bool = false
var _displayed_cp: float = 72900.0

# Minimap state
var _mm_hero_pos: Vector3 = Vector3.ZERO
var _mm_hero_yaw: float = 0.0
var _mm_enemies: Array[Dictionary] = []
var _mm_chests: Array[Vector3] = []


func setup(state: GameState, camera: Camera3D) -> void:
	_state = state
	_camera = camera
	_displayed_cp = float(_state.combat_power)
	_build_ui()
	_state.state_changed.connect(refresh_ui)
	_state.item_equipped.connect(_on_item_equipped)
	_state.item_used.connect(_on_item_used)
	_state.level_up.connect(func(nlv: int) -> void: show_toast("레벨 업!! Lv.%d 달성!" % nlv))
	refresh_ui()


func _process(delta: float) -> void:
	if _state == null:
		return
	# Smooth animated CP roll-up (matches video 72.9K -> 81.5K -> 90.3K!)
	var target_cp := float(_state.combat_power)
	if absf(_displayed_cp - target_cp) > 5.0:
		_displayed_cp = lerpf(_displayed_cp, target_cp, clampf(delta * 8.5, 0.0, 1.0))
		_lbl_cp.text = "⚔ %.1fK" % (_displayed_cp / 1000.0)
	else:
		_displayed_cp = target_cp
		_lbl_cp.text = "⚔ %s" % _state.format_cp()

	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0:
			_toast_lbl.visible = false

	# Smooth ghost decay on boss bar
	if _boss_box.visible:
		var target_w := _boss_bar_fill.anchor_right
		_boss_ghost_ratio = lerpf(_boss_ghost_ratio, target_w, clampf(delta * 2.8, 0.0, 1.0))
		_boss_bar_ghost.anchor_right = maxf(target_w, _boss_ghost_ratio)


func get_joystick_vector() -> Vector2:
	return _joy_vec


func is_backpack_open() -> bool:
	return _backpack_open


func set_backpack_open(open: bool) -> void:
	_backpack_open = open
	_backpack_panel.visible = open
	_action_layer.visible = not open
	if not open:
		_stat_modal.visible = false
	backpack_toggled.emit(open)


func update_cooldowns(cd1: float, max1: float, cd2: float, max2: float, cdu: float, maxu: float) -> void:
	_set_cd_lbl("skill1", cd1, max1)
	_set_cd_lbl("skill2", cd2, max2)
	_set_cd_lbl("ult", cdu, maxu)


func _set_cd_lbl(key: String, cd: float, _mx: float) -> void:
	if not _btn_cd_labels.has(key):
		return
	var lbl := _btn_cd_labels[key] as Label
	if cd > 0.05:
		lbl.visible = true
		lbl.text = "%.1fs" % cd
	else:
		lbl.visible = false


func update_interact_prompts(near_interact: String, can_summon_boss: bool) -> void:
	_btn_interact.visible = not near_interact.is_empty() and not _backpack_open
	if near_interact == "chest":
		_btn_interact.text = "보물상자 열기 [E]"
	elif near_interact == "shrine":
		_btn_interact.text = "회복의 성소 [E]"
	_btn_summon_boss.visible = can_summon_boss and not _backpack_open


func update_minimap(hero_pos: Vector3, hero_yaw: float, enemies: Array[Dictionary], chests: Array[Vector3]) -> void:
	_mm_hero_pos = hero_pos
	_mm_hero_yaw = hero_yaw
	_mm_enemies = enemies
	_mm_chests = chests
	_minimap.queue_redraw()


func update_boss_hud(active: bool, boss_name: String, cur_hp: float, max_hp: float, bars_total: int) -> void:
	_boss_box.visible = active
	if not active:
		return
	_boss_name_lbl.text = boss_name
	var ratio := clampf(cur_hp / maxf(max_hp, 1.0), 0.0, 1.0)
	var per_bar := maxf(1.0 / float(bars_total), 0.001)
	var bars_left := maxi(1, int(ceil(ratio * float(bars_total))))
	var sub_ratio := fmod(ratio, per_bar) / per_bar
	if sub_ratio <= 0.001 and ratio > 0.0:
		sub_ratio = 1.0
	_boss_bar_fill.anchor_right = sub_ratio
	_boss_seg_lbl.text = "x%d" % bars_left


func spawn_damage_popup(world_pos: Vector3, amount: int, is_crit: bool, is_player_hit: bool) -> void:
	if _camera == null or _camera.is_position_behind(world_pos):
		return
	var screen_pos := _camera.unproject_position(world_pos)
	var lbl := Label.new()
	lbl.text = ("%d!" % amount) if is_crit else str(amount)
	lbl.add_theme_font_override("font", FONT_BOLD)
	lbl.add_theme_font_size_override("font_size", 32 if is_crit else 24)
	if is_player_hit:
		lbl.add_theme_color_override("font_color", Color(1.0, 0.25, 0.28))
	elif is_crit:
		lbl.add_theme_color_override("font_color", Color(1.0, 0.86, 0.24))
	else:
		lbl.add_theme_color_override("font_color", Color(1.0, 0.96, 0.90))
	lbl.add_theme_color_override("font_outline_color", Color(0.10, 0.04, 0.06, 0.95))
	lbl.add_theme_constant_override("outline_size", 6)
	lbl.position = screen_pos + Vector2(-36.0, -24.0)
	lbl.scale = Vector2(1.45, 1.45) if is_crit else Vector2(1.2, 1.2)
	_damage_layer.add_child(lbl)

	var tw := create_tween().set_parallel(true)
	tw.tween_property(lbl, "position:y", lbl.position.y - 54.0, 0.65).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(lbl, "scale", Vector2.ONE, 0.22)
	tw.tween_property(lbl, "modulate:a", 0.0, 0.35).set_delay(0.32)
	tw.chain().tween_callback(lbl.queue_free)


func show_cutin(title: String, accent: Color) -> void:
	_cutin_lbl.text = title
	var sb := _cutin_panel.get_theme_stylebox("panel") as StyleBoxFlat
	if sb != null:
		sb.border_color = accent
	_cutin_panel.visible = true
	_cutin_panel.position.x = -760.0
	_cutin_panel.modulate.a = 1.0
	var tw := create_tween()
	tw.tween_property(_cutin_panel, "position:x", 24.0, 0.22).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_interval(0.72)
	tw.tween_property(_cutin_panel, "modulate:a", 0.0, 0.22)
	tw.tween_callback(func() -> void: _cutin_panel.visible = false)


func show_toast(msg: String) -> void:
	if msg.is_empty():
		_toast_lbl.visible = false
		_toast_timer = 0.0
		return
	_toast_lbl.text = msg
	_toast_lbl.visible = true
	_toast_timer = 1.6


func refresh_ui() -> void:
	if _state == null:
		return
	_lbl_level.text = "Lv.%d" % _state.level
	_lbl_name.text = _state.hero_name
	_hp_fill.anchor_right = clampf(_state.current_hp / maxf(_state.max_hp, 1.0), 0.0, 1.0)
	_hp_label.text = "%d / %d" % [int(round(_state.current_hp)), int(round(_state.max_hp))]
	_lbl_shards.text = str(_state.shards)
	_lbl_zone.text = _state.current_zone_name
	_lbl_quest.text = _state.get_quest_text()

	# Backpack Stats
	_bp_gold_lbl.text = str(_state.gold)
	_bp_shard_lbl.text = str(_state.shards)
	_bp_lv_lbl.text = "Lv.%d  %s" % [_state.level, _state.hero_name]
	_bp_atk_lbl.text = "공격 :  %d" % _state.atk
	_bp_def_lbl.text = "방어 :  %d" % _state.def_val
	_bp_hp_lbl.text = "생명 :  %d" % int(round(_state.max_hp))

	# Update 6 Equipped Gear Slots
	for slot_name in _eq_slots_ui.keys():
		var ui: Dictionary = _eq_slots_ui[slot_name]
		var iid := str(_state.equipped.get(slot_name, ""))
		var bg := ui["bg"] as TextureRect
		var icon := ui["icon"] as TextureRect
		var tag := ui["tag"] as Label
		bg.texture = TEX_SLOT_HI if slot_name == _state.last_equipped_slot else TEX_SLOT
		if iid.is_empty():
			icon.texture = null
			tag.text = _slot_ko_name(slot_name)
			tag.add_theme_color_override("font_color", Color(0.62, 0.62, 0.70, 0.85))
		else:
			var data := _state.get_item(iid)
			icon.texture = load(str(data.get("icon", ""))) as Texture2D
			var enh := int(_state.weapon_enhance_levels.get(iid, 0))
			tag.text = "+%d" % enh if enh > 0 else ""
			tag.add_theme_color_override("font_color", Color(1.0, 0.88, 0.35))

	# Rebuild 4x4 Backpack Grid
	for child in _bp_grid.get_children():
		child.queue_free()

	for slot_idx in range(16):
		var cell := PanelContainer.new()
		cell.custom_minimum_size = Vector2(74, 74)
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.11, 0.12, 0.17, 0.92)
		style.border_color = Color(0.55, 0.48, 0.32, 0.85)
		style.set_border_width_all(2)
		style.set_corner_radius_all(6)

		if slot_idx < _state.backpack.size():
			var entry := _state.backpack[slot_idx]
			var iid := str(entry.get("id", ""))
			var qty := int(entry.get("qty", 1))
			var data := _state.get_item(iid)
			style.border_color = _rarity_color(str(data.get("rarity", "common")))
			cell.add_theme_stylebox_override("panel", style)

			var btn := Button.new()
			btn.flat = true
			btn.anchor_right = 1.0
			btn.anchor_bottom = 1.0
			btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			btn.pressed.connect(func() -> void: backpack_item_clicked.emit(slot_idx))
			cell.add_child(btn)

			var icon := TextureRect.new()
			icon.texture = load(str(data.get("icon", ""))) as Texture2D
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
			icon.custom_minimum_size = Vector2(62, 62)
			cell.add_child(icon)

			if qty > 1:
				var qlbl := Label.new()
				qlbl.text = "x%d" % qty
				qlbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
				qlbl.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
				qlbl.add_theme_font_size_override("font_size", 14)
				qlbl.add_theme_color_override("font_color", Color(1.0, 0.96, 0.85))
				qlbl.add_theme_color_override("font_outline_color", Color.BLACK)
				qlbl.add_theme_constant_override("outline_size", 4)
				qlbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
				cell.add_child(qlbl)
		else:
			cell.add_theme_stylebox_override("panel", style)

		_bp_grid.add_child(cell)

	_stat_modal_lbl.text = (
		"=== 상세 속성 개요 (칸스틴 모험가) ===\n"
		+ "전투력 (CP) : %s (%d)\n"
		+ "무기 방식 : %s\n"
		+ "치명타 확률 : %.1f%%\n"
		+ "이동 속도 : %.1f m/s\n"
		+ "슬라임 처치 : %d  |  보물상자 : %d  |  보스 토벌 : %d"
	) % [
		_state.format_cp(),
		_state.combat_power,
		str(_state.get_item(_state.get_equipped_weapon_id()).get("name", "")),
		_state.crit_rate * 100.0,
		_state.move_speed,
		_state.slimes_defeated,
		_state.chests_opened,
		_state.boss_defeated_count,
	]


func _on_item_equipped(_slot: String, _item_id: String, data: Dictionary) -> void:
	var msg := "%s 장착! 전투력 %s" % [str(data.get("name", "장비")), _state.format_cp()]
	_bp_feedback_lbl.text = msg
	show_toast(msg)


func _on_item_used(_item_id: String, msg: String) -> void:
	_bp_feedback_lbl.text = msg
	show_toast(msg)


func _build_ui() -> void:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_damage_layer = Control.new()
	_damage_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_damage_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_damage_layer)

	_build_top_hud(root)
	_build_boss_hud(root)
	_build_cutin_and_toast(root)
	_build_action_controls(root)
	_build_backpack_drawer(root)


func _build_top_hud(root: Control) -> void:
	# Top-Left Hero Frame (matches video top-left!)
	var hero_card := HBoxContainer.new()
	hero_card.position = Vector2(14, 14)
	hero_card.add_theme_constant_override("separation", 10)
	hero_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(hero_card)

	var portrait_box := PanelContainer.new()
	portrait_box.custom_minimum_size = Vector2(78, 78)
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color(0.10, 0.12, 0.18, 0.95)
	psb.border_color = Color(0.92, 0.78, 0.34)
	psb.set_border_width_all(3)
	psb.set_corner_radius_all(39)
	portrait_box.add_theme_stylebox_override("panel", psb)
	hero_card.add_child(portrait_box)

	var portrait := TextureRect.new()
	portrait.texture = TEX_PORTRAIT
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	portrait_box.add_child(portrait)

	_lbl_level = Label.new()
	_lbl_level.text = "Lv.15"
	_lbl_level.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_level.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_lbl_level.add_theme_font_size_override("font_size", 14)
	_lbl_level.add_theme_color_override("font_color", Color(1.0, 0.92, 0.55))
	_lbl_level.add_theme_color_override("font_outline_color", Color.BLACK)
	_lbl_level.add_theme_constant_override("outline_size", 5)
	portrait_box.add_child(_lbl_level)

	var info_col := VBoxContainer.new()
	info_col.add_theme_constant_override("separation", 4)
	hero_card.add_child(info_col)

	_lbl_name = Label.new()
	_lbl_name.add_theme_font_size_override("font_size", 18)
	_lbl_name.add_theme_color_override("font_outline_color", Color.BLACK)
	_lbl_name.add_theme_constant_override("outline_size", 4)
	info_col.add_child(_lbl_name)

	var hp_bg := ColorRect.new()
	hp_bg.custom_minimum_size = Vector2(170, 18)
	hp_bg.color = Color(0.08, 0.09, 0.12, 0.88)
	info_col.add_child(hp_bg)

	_hp_fill = ColorRect.new()
	_hp_fill.anchor_right = 1.0
	_hp_fill.anchor_bottom = 1.0
	_hp_fill.color = Color(0.42, 0.84, 0.34, 1.0)
	hp_bg.add_child(_hp_fill)

	_hp_label = Label.new()
	_hp_label.anchor_right = 1.0
	_hp_label.anchor_bottom = 1.0
	_hp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hp_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hp_label.add_theme_font_size_override("font_size", 12)
	_hp_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_hp_label.add_theme_constant_override("outline_size", 3)
	hp_bg.add_child(_hp_label)

	var cp_pill := PanelContainer.new()
	var cpsb := StyleBoxFlat.new()
	cpsb.bg_color = Color(0.10, 0.12, 0.18, 0.85)
	cpsb.set_corner_radius_all(8)
	cpsb.content_margin_left = 8
	cpsb.content_margin_right = 10
	cpsb.content_margin_top = 2
	cpsb.content_margin_bottom = 2
	cp_pill.add_theme_stylebox_override("panel", cpsb)
	info_col.add_child(cp_pill)

	_lbl_cp = Label.new()
	_lbl_cp.add_theme_font_size_override("font_size", 17)
	_lbl_cp.add_theme_color_override("font_color", Color(1.0, 0.94, 0.72))
	cp_pill.add_child(_lbl_cp)

	# Quest + Zone Pill under hero frame
	var quest_pill := PanelContainer.new()
	quest_pill.position = Vector2(14, 102)
	var qsb := StyleBoxFlat.new()
	qsb.bg_color = Color(0.08, 0.10, 0.16, 0.78)
	qsb.border_color = Color(0.68, 0.58, 0.34, 0.65)
	qsb.set_border_width_all(1)
	qsb.set_corner_radius_all(8)
	qsb.content_margin_left = 10
	qsb.content_margin_right = 10
	qsb.content_margin_top = 5
	qsb.content_margin_bottom = 5
	quest_pill.add_theme_stylebox_override("panel", qsb)
	root.add_child(quest_pill)

	var qv := VBoxContainer.new()
	qv.add_theme_constant_override("separation", 2)
	quest_pill.add_child(qv)

	_lbl_zone = Label.new()
	_lbl_zone.add_theme_font_size_override("font_size", 13)
	_lbl_zone.add_theme_color_override("font_color", Color(0.45, 0.92, 0.95))
	qv.add_child(_lbl_zone)

	_lbl_quest = Label.new()
	_lbl_quest.add_theme_font_size_override("font_size", 13)
	_lbl_quest.add_theme_color_override("font_color", Color(0.95, 0.92, 0.84))
	qv.add_child(_lbl_quest)

	# Top-Right Currency + Minimap Radar + Controls
	var tr_col := VBoxContainer.new()
	tr_col.anchor_left = 1.0
	tr_col.anchor_right = 1.0
	tr_col.offset_left = -196
	tr_col.offset_top = 14
	tr_col.offset_right = -14
	tr_col.add_theme_constant_override("separation", 6)
	root.add_child(tr_col)

	var shard_pill := PanelContainer.new()
	var ssb := StyleBoxFlat.new()
	ssb.bg_color = Color(0.08, 0.10, 0.16, 0.88)
	ssb.border_color = Color(0.84, 0.68, 0.34, 0.8)
	ssb.set_border_width_all(1)
	ssb.set_corner_radius_all(14)
	ssb.content_margin_left = 8
	ssb.content_margin_right = 12
	ssb.content_margin_top = 3
	ssb.content_margin_bottom = 3
	shard_pill.add_theme_stylebox_override("panel", ssb)
	tr_col.add_child(shard_pill)

	var sh_row := HBoxContainer.new()
	sh_row.add_theme_constant_override("separation", 6)
	shard_pill.add_child(sh_row)

	var sh_icon := TextureRect.new()
	sh_icon.texture = TEX_SHARD
	sh_icon.custom_minimum_size = Vector2(24, 24)
	sh_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sh_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	sh_row.add_child(sh_icon)

	_lbl_shards = Label.new()
	_lbl_shards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lbl_shards.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_lbl_shards.add_theme_font_size_override("font_size", 18)
	sh_row.add_child(_lbl_shards)

	var mm_row := HBoxContainer.new()
	mm_row.alignment = BoxContainer.ALIGNMENT_END
	mm_row.add_theme_constant_override("separation", 6)
	tr_col.add_child(mm_row)

	var btn_col := VBoxContainer.new()
	btn_col.add_theme_constant_override("separation", 6)
	mm_row.add_child(btn_col)

	_btn_auto = _make_pill_btn("자동", Color(0.16, 0.22, 0.32), Vector2(64, 34))
	_btn_auto.pressed.connect(func() -> void:
		_auto_enabled = not _auto_enabled
		_btn_auto.text = "자동 ON" if _auto_enabled else "자동"
		_btn_auto.modulate = Color(0.55, 1.0, 0.65) if _auto_enabled else Color.WHITE
		auto_hunt_toggled.emit(_auto_enabled)
	)
	btn_col.add_child(_btn_auto)

	_btn_mute = _make_pill_btn("소리", Color(0.16, 0.18, 0.24), Vector2(64, 34))
	_btn_mute.pressed.connect(func() -> void:
		_muted = not _muted
		_btn_mute.text = "음소거" if _muted else "소리"
		mute_toggled.emit(_muted)
	)
	btn_col.add_child(_btn_mute)

	var mm_frame := PanelContainer.new()
	mm_frame.custom_minimum_size = Vector2(106, 106)
	var mmsb := StyleBoxFlat.new()
	mmsb.bg_color = Color(0.08, 0.12, 0.18, 0.86)
	mmsb.border_color = Color(0.75, 0.68, 0.42, 0.9)
	mmsb.set_border_width_all(2)
	mmsb.set_corner_radius_all(12)
	mm_frame.add_theme_stylebox_override("panel", mmsb)
	mm_row.add_child(mm_frame)

	_minimap = Control.new()
	_minimap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_minimap.draw.connect(_draw_minimap)
	mm_frame.add_child(_minimap)


func _draw_minimap() -> void:
	var sz := _minimap.size
	var center := sz * 0.5
	var map_scale := sz.x / 138.0
	var to_mm := func(wx: float, wz: float) -> Vector2:
		return center + Vector2(wx, wz + 14.0) * map_scale

	# Dirt trail paths on radar
	var road_col := Color(0.52, 0.46, 0.36, 0.75)
	_minimap.draw_line(to_mm.call(0.0, 22.0), to_mm.call(0.0, -52.0), road_col, 4.0)
	_minimap.draw_line(to_mm.call(2.0, -2.0), to_mm.call(28.0, -14.0), road_col, 3.0)
	_minimap.draw_line(to_mm.call(-3.0, -4.0), to_mm.call(-28.0, -18.0), road_col, 3.0)

	# Boss sanctuary ring
	_minimap.draw_arc(to_mm.call(OpenWorldMap.BOSS_CENTER.x, OpenWorldMap.BOSS_CENTER.y), 14.0 * map_scale, 0.0, TAU, 20, Color(0.28, 0.92, 0.90, 0.8), 2.0)

	# Unopened chests (gold squares)
	for cp in _mm_chests:
		var mp: Vector2 = to_mm.call(cp.x, cp.z)
		_minimap.draw_rect(Rect2(mp - Vector2(3, 3), Vector2(6, 6)), Color(1.0, 0.86, 0.25))

	# Enemies (red / purple boss dots)
	for e in _mm_enemies:
		var ep: Vector3 = e["pos"]
		var mp2: Vector2 = to_mm.call(ep.x, ep.z)
		if bool(e["is_boss"]):
			_minimap.draw_circle(mp2, 5.5, Color(0.88, 0.32, 1.0))
		else:
			_minimap.draw_circle(mp2, 2.5, Color(1.0, 0.34, 0.28))

	# Hero arrow
	var hp_mm: Vector2 = to_mm.call(_mm_hero_pos.x, _mm_hero_pos.z)
	_minimap.draw_circle(hp_mm, 4.2, Color(0.38, 1.0, 0.56))


func _build_boss_hud(root: Control) -> void:
	_boss_box = PanelContainer.new()
	_boss_box.visible = false
	_boss_box.anchor_left = 0.5
	_boss_box.anchor_right = 0.5
	_boss_box.offset_left = -210
	_boss_box.offset_right = 210
	_boss_box.offset_top = 158
	_boss_box.offset_bottom = 224
	var bsb := StyleBoxFlat.new()
	bsb.bg_color = Color(0.08, 0.07, 0.14, 0.86)
	bsb.border_color = Color(0.76, 0.42, 0.92, 0.85)
	bsb.set_border_width_all(2)
	bsb.set_corner_radius_all(10)
	bsb.content_margin_left = 10
	bsb.content_margin_right = 10
	bsb.content_margin_top = 6
	bsb.content_margin_bottom = 6
	_boss_box.add_theme_stylebox_override("panel", bsb)
	root.add_child(_boss_box)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 10)
	_boss_box.add_child(hbox)

	var bicon := TextureRect.new()
	bicon.texture = TEX_BOSS_ICON
	bicon.custom_minimum_size = Vector2(44, 44)
	bicon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bicon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	hbox.add_child(bicon)

	var vcol := VBoxContainer.new()
	vcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vcol.add_theme_constant_override("separation", 4)
	hbox.add_child(vcol)

	var top_row := HBoxContainer.new()
	vcol.add_child(top_row)

	_boss_name_lbl = Label.new()
	_boss_name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_boss_name_lbl.add_theme_font_size_override("font_size", 14)
	_boss_name_lbl.add_theme_color_override("font_color", Color(0.96, 0.88, 1.0))
	top_row.add_child(_boss_name_lbl)

	_boss_seg_lbl = Label.new()
	_boss_seg_lbl.text = "x90"
	_boss_seg_lbl.add_theme_font_size_override("font_size", 14)
	_boss_seg_lbl.add_theme_color_override("font_color", Color(1.0, 0.84, 0.35))
	top_row.add_child(_boss_seg_lbl)

	var bar_bg := ColorRect.new()
	bar_bg.custom_minimum_size = Vector2(0, 16)
	bar_bg.color = Color(0.12, 0.08, 0.16, 0.95)
	vcol.add_child(bar_bg)

	_boss_bar_ghost = ColorRect.new()
	_boss_bar_ghost.anchor_right = 1.0
	_boss_bar_ghost.anchor_bottom = 1.0
	_boss_bar_ghost.color = Color(1.0, 0.84, 0.36, 0.85)
	bar_bg.add_child(_boss_bar_ghost)

	_boss_bar_fill = ColorRect.new()
	_boss_bar_fill.anchor_right = 1.0
	_boss_bar_fill.anchor_bottom = 1.0
	_boss_bar_fill.color = Color(0.90, 0.24, 0.42, 1.0)
	bar_bg.add_child(_boss_bar_fill)


func _build_cutin_and_toast(root: Control) -> void:
	_cutin_panel = PanelContainer.new()
	_cutin_panel.visible = false
	_cutin_panel.position = Vector2(-760, 236)
	_cutin_panel.custom_minimum_size = Vector2(670, 138)
	var csb := StyleBoxFlat.new()
	csb.bg_color = Color(0.10, 0.04, 0.08, 0.92)
	csb.border_color = Color(1.0, 0.56, 0.18)
	csb.set_border_width_all(3)
	csb.set_corner_radius_all(12)
	_cutin_panel.add_theme_stylebox_override("panel", csb)
	root.add_child(_cutin_panel)

	var cutin_wrap := Control.new()
	cutin_wrap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_cutin_panel.add_child(cutin_wrap)

	var img := TextureRect.new()
	img.texture = TEX_CUTIN
	img.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	cutin_wrap.add_child(img)

	var cutin_strip := ColorRect.new()
	cutin_strip.color = Color(0.05, 0.02, 0.04, 0.78)
	cutin_strip.anchor_top = 1.0
	cutin_strip.anchor_bottom = 1.0
	cutin_strip.anchor_right = 1.0
	cutin_strip.offset_top = -34
	cutin_wrap.add_child(cutin_strip)

	_cutin_lbl = Label.new()
	_cutin_lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_cutin_lbl.offset_right = -14
	_cutin_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_cutin_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_cutin_lbl.add_theme_font_size_override("font_size", 20)
	_cutin_lbl.add_theme_color_override("font_color", Color(1.0, 0.94, 0.56))
	_cutin_lbl.add_theme_color_override("font_outline_color", Color(0.10, 0.02, 0.04))
	_cutin_lbl.add_theme_constant_override("outline_size", 5)
	cutin_strip.add_child(_cutin_lbl)

	_toast_lbl = Label.new()
	_toast_lbl.visible = false
	_toast_lbl.anchor_left = 0.5
	_toast_lbl.anchor_right = 0.5
	_toast_lbl.offset_left = -240
	_toast_lbl.offset_right = 240
	_toast_lbl.offset_top = 160
	_toast_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_lbl.add_theme_font_size_override("font_size", 18)
	_toast_lbl.add_theme_color_override("font_color", Color(1.0, 0.92, 0.48))
	_toast_lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	_toast_lbl.add_theme_constant_override("outline_size", 6)
	root.add_child(_toast_lbl)


func _build_action_controls(root: Control) -> void:
	_action_layer = Control.new()
	_action_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_action_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_action_layer)

	# Bottom-Left Virtual Analog Joystick
	_joystick = Control.new()
	_joystick.anchor_top = 1.0
	_joystick.anchor_bottom = 1.0
	_joystick.offset_left = 26
	_joystick.offset_top = -205
	_joystick.offset_right = 186
	_joystick.offset_bottom = -45
	_joystick.draw.connect(_draw_joystick)
	_joystick.gui_input.connect(_on_joystick_input)
	_action_layer.add_child(_joystick)

	# Context Interact & Boss Re-summon Buttons (center-bottom)
	_btn_interact = _make_pill_btn("보물상자 열기 [E]", Color(0.56, 0.42, 0.14), Vector2(180, 46))
	_btn_interact.visible = false
	_btn_interact.anchor_left = 0.5
	_btn_interact.anchor_right = 0.5
	_btn_interact.anchor_top = 1.0
	_btn_interact.anchor_bottom = 1.0
	_btn_interact.offset_left = -90
	_btn_interact.offset_right = 90
	_btn_interact.offset_top = -248
	_btn_interact.offset_bottom = -202
	_btn_interact.pressed.connect(func() -> void: skill_pressed.emit("interact"))
	_action_layer.add_child(_btn_interact)

	_btn_summon_boss = _make_pill_btn("각성 거미군주 소환", Color(0.46, 0.16, 0.54), Vector2(190, 44))
	_btn_summon_boss.visible = false
	_btn_summon_boss.anchor_left = 0.5
	_btn_summon_boss.anchor_right = 0.5
	_btn_summon_boss.anchor_top = 1.0
	_btn_summon_boss.anchor_bottom = 1.0
	_btn_summon_boss.offset_left = -95
	_btn_summon_boss.offset_right = 95
	_btn_summon_boss.offset_top = -302
	_btn_summon_boss.offset_bottom = -258
	_btn_summon_boss.pressed.connect(func() -> void: respawn_boss_pressed.emit())
	_action_layer.add_child(_btn_summon_boss)

	# Bottom-Right Action Skill Cluster + Backpack Button
	var br := Control.new()
	br.anchor_left = 1.0
	br.anchor_top = 1.0
	br.anchor_right = 1.0
	br.anchor_bottom = 1.0
	br.offset_left = -290
	br.offset_top = -270
	br.offset_right = -16
	br.offset_bottom = -24
	br.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_action_layer.add_child(br)

	var btn_bp := _make_circle_skill_btn("배낭", Color(0.28, 0.22, 0.14), Vector2(68, 68), TEX_CHEST_ICON)
	btn_bp.position = Vector2(200, 0)
	btn_bp.pressed.connect(func() -> void: set_backpack_open(true))
	br.add_child(btn_bp)

	var btn_dash := _make_circle_skill_btn("대시", Color(0.18, 0.34, 0.46), Vector2(66, 66))
	btn_dash.position = Vector2(36, 168)
	btn_dash.pressed.connect(func() -> void: skill_pressed.emit("dash"))
	br.add_child(btn_dash)

	var btn_s1 := _make_circle_skill_btn("화염탄", Color(0.68, 0.24, 0.10), Vector2(72, 72))
	btn_s1.position = Vector2(46, 86)
	btn_s1.pressed.connect(func() -> void: skill_pressed.emit("skill1"))
	br.add_child(btn_s1)
	_btn_cd_labels["skill1"] = _attach_cd_overlay(btn_s1)

	var btn_s2 := _make_circle_skill_btn("추적탄", Color(0.58, 0.16, 0.46), Vector2(72, 72))
	btn_s2.position = Vector2(114, 24)
	btn_s2.pressed.connect(func() -> void: skill_pressed.emit("skill2"))
	br.add_child(btn_s2)
	_btn_cd_labels["skill2"] = _attach_cd_overlay(btn_s2)

	var btn_ult := _make_circle_skill_btn("태양륜", Color(0.84, 0.48, 0.12), Vector2(78, 78))
	btn_ult.position = Vector2(124, 98)
	btn_ult.pressed.connect(func() -> void: skill_pressed.emit("ult"))
	br.add_child(btn_ult)
	_btn_cd_labels["ult"] = _attach_cd_overlay(btn_ult)

	var btn_atk := _make_circle_skill_btn("공격", Color(0.76, 0.16, 0.24), Vector2(96, 96))
	btn_atk.position = Vector2(174, 146)
	btn_atk.pressed.connect(func() -> void: skill_pressed.emit("basic"))
	br.add_child(btn_atk)


func _draw_joystick() -> void:
	var c := _joystick.size * 0.5
	var r := 64.0
	_joystick.draw_circle(c, r, Color(0.10, 0.12, 0.18, 0.42))
	_joystick.draw_arc(c, r, 0.0, TAU, 32, Color(0.92, 0.84, 0.60, 0.72), 2.5)
	_joystick.draw_circle(c + _joy_knob_offset, 26.0, Color(0.95, 0.90, 0.76, 0.85))


func _on_joystick_input(event: InputEvent) -> void:
	var c := _joystick.size * 0.5
	var max_r := 52.0
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed and _joy_touch_idx == -1:
			_joy_touch_idx = st.index
			_joy_active = true
			_update_joy_pos(st.position - c, max_r)
		elif not st.pressed and st.index == _joy_touch_idx:
			_reset_joy()
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if sd.index == _joy_touch_idx:
			_update_joy_pos(sd.position - c, max_r)
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.device == InputEvent.DEVICE_ID_EMULATION:
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_joy_active = true
				_update_joy_pos(mb.position - c, max_r)
			else:
				_reset_joy()
	elif event is InputEventMouseMotion and _joy_active:
		var mm := event as InputEventMouseMotion
		if mm.device == InputEvent.DEVICE_ID_EMULATION:
			return
		_update_joy_pos(mm.position - c, max_r)


func _update_joy_pos(delta_v: Vector2, max_r: float) -> void:
	if delta_v.length() > max_r:
		delta_v = delta_v.normalized() * max_r
	_joy_knob_offset = delta_v
	_joy_vec = delta_v / max_r
	_joystick.queue_redraw()


func _reset_joy() -> void:
	_joy_touch_idx = -1
	_joy_active = false
	_joy_knob_offset = Vector2.ZERO
	_joy_vec = Vector2.ZERO
	_joystick.queue_redraw()


func _build_backpack_drawer(root: Control) -> void:
	_backpack_panel = NinePatchRect.new()
	_backpack_panel.visible = false
	_backpack_panel.texture = TEX_PANEL
	_backpack_panel.patch_margin_left = 20
	_backpack_panel.patch_margin_top = 20
	_backpack_panel.patch_margin_right = 20
	_backpack_panel.patch_margin_bottom = 20
	_backpack_panel.anchor_left = 0.0
	_backpack_panel.anchor_right = 1.0
	_backpack_panel.anchor_top = 0.50
	_backpack_panel.anchor_bottom = 1.0
	_backpack_panel.offset_left = 8
	_backpack_panel.offset_right = -8
	_backpack_panel.offset_bottom = -8
	root.add_child(_backpack_panel)

	var main_v := VBoxContainer.new()
	main_v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	main_v.offset_left = 14
	main_v.offset_top = 12
	main_v.offset_right = -14
	main_v.offset_bottom = -12
	main_v.add_theme_constant_override("separation", 8)
	_backpack_panel.add_child(main_v)

	# Header Row
	var header := HBoxContainer.new()
	main_v.add_child(header)

	var spacer_l := Control.new()
	spacer_l.custom_minimum_size = Vector2(36, 32)
	header.add_child(spacer_l)

	var title := Label.new()
	title.text = "배낭"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.98, 0.88, 0.64))
	header.add_child(title)

	var close_btn := _make_pill_btn("✕", Color(0.45, 0.14, 0.16), Vector2(40, 32))
	close_btn.pressed.connect(func() -> void: set_backpack_open(false))
	header.add_child(close_btn)

	# 3-Column Body (Stats | 2x3 Equipped | 4x4 Backpack)
	var cols := HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 10)
	main_v.add_child(cols)

	# 1. Left Hero Stats Card (matches frame_01.png!)
	var left_panel := PanelContainer.new()
	left_panel.custom_minimum_size = Vector2(158, 0)
	var lsb := StyleBoxFlat.new()
	lsb.bg_color = Color(0.08, 0.09, 0.13, 0.88)
	lsb.border_color = Color(0.56, 0.48, 0.30, 0.85)
	lsb.set_border_width_all(2)
	lsb.set_corner_radius_all(8)
	lsb.content_margin_left = 8
	lsb.content_margin_right = 8
	lsb.content_margin_top = 8
	lsb.content_margin_bottom = 8
	left_panel.add_theme_stylebox_override("panel", lsb)
	cols.add_child(left_panel)

	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 6)
	left_panel.add_child(lv)

	_bp_gold_lbl = Label.new()
	_bp_gold_lbl.add_theme_font_size_override("font_size", 14)
	_bp_gold_lbl.add_theme_color_override("font_color", Color(1.0, 0.86, 0.34))
	lv.add_child(_bp_gold_lbl)

	_bp_shard_lbl = Label.new()
	_bp_shard_lbl.add_theme_font_size_override("font_size", 14)
	_bp_shard_lbl.add_theme_color_override("font_color", Color(0.64, 0.92, 1.0))
	lv.add_child(_bp_shard_lbl)

	var bp_port := TextureRect.new()
	bp_port.texture = TEX_PORTRAIT
	bp_port.custom_minimum_size = Vector2(74, 74)
	bp_port.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bp_port.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	lv.add_child(bp_port)

	_bp_lv_lbl = Label.new()
	_bp_lv_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bp_lv_lbl.add_theme_font_size_override("font_size", 14)
	_bp_lv_lbl.add_theme_color_override("font_color", Color(1.0, 0.94, 0.78))
	lv.add_child(_bp_lv_lbl)

	_bp_atk_lbl = Label.new()
	_bp_atk_lbl.add_theme_font_size_override("font_size", 14)
	lv.add_child(_bp_atk_lbl)

	_bp_def_lbl = Label.new()
	_bp_def_lbl.add_theme_font_size_override("font_size", 14)
	lv.add_child(_bp_def_lbl)

	_bp_hp_lbl = Label.new()
	_bp_hp_lbl.add_theme_font_size_override("font_size", 14)
	lv.add_child(_bp_hp_lbl)

	var btn_stat_detail := _make_pill_btn("속성 개요", Color(0.24, 0.22, 0.16), Vector2(132, 34))
	btn_stat_detail.pressed.connect(func() -> void: _stat_modal.visible = not _stat_modal.visible)
	lv.add_child(btn_stat_detail)

	# 2. Center 2x3 Equipped Gear Grid
	var eq_grid := GridContainer.new()
	eq_grid.columns = 2
	eq_grid.add_theme_constant_override("h_separation", 8)
	eq_grid.add_theme_constant_override("v_separation", 10)
	cols.add_child(eq_grid)

	for sname in ["armor", "helm", "weapon", "wing", "gloves", "boots"]:
		var slot_box := Control.new()
		slot_box.custom_minimum_size = Vector2(82, 82)
		var bg := TextureRect.new()
		bg.texture = TEX_SLOT
		bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		slot_box.add_child(bg)

		var icon := TextureRect.new()
		icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		icon.offset_left = 8
		icon.offset_top = 8
		icon.offset_right = -8
		icon.offset_bottom = -8
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		slot_box.add_child(icon)

		var tag := Label.new()
		tag.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tag.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		tag.add_theme_font_size_override("font_size", 12)
		tag.add_theme_color_override("font_outline_color", Color.BLACK)
		tag.add_theme_constant_override("outline_size", 4)
		slot_box.add_child(tag)

		eq_grid.add_child(slot_box)
		_eq_slots_ui[sname] = { "bg": bg, "icon": icon, "tag": tag }

	# 3. Right 4x4 Scrollable Backpack Grid
	var right_scroll := ScrollContainer.new()
	right_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_child(right_scroll)

	_bp_grid = GridContainer.new()
	_bp_grid.columns = 4
	_bp_grid.add_theme_constant_override("h_separation", 6)
	_bp_grid.add_theme_constant_override("v_separation", 6)
	right_scroll.add_child(_bp_grid)

	# Bottom Feedback Bar
	_bp_feedback_lbl = Label.new()
	_bp_feedback_lbl.text = "아이템을 클릭/터치하면 즉시 장착하거나 사용합니다! (모험 계속하려면 ✕ 클릭)"
	_bp_feedback_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bp_feedback_lbl.add_theme_font_size_override("font_size", 14)
	_bp_feedback_lbl.add_theme_color_override("font_color", Color(0.95, 0.88, 0.62))
	main_v.add_child(_bp_feedback_lbl)

	# Stat Overview Modal
	_stat_modal = PanelContainer.new()
	_stat_modal.visible = false
	_stat_modal.anchor_left = 0.1
	_stat_modal.anchor_right = 0.9
	_stat_modal.anchor_top = 0.18
	_stat_modal.anchor_bottom = 0.46
	var msb := StyleBoxFlat.new()
	msb.bg_color = Color(0.08, 0.09, 0.14, 0.96)
	msb.border_color = Color(0.92, 0.78, 0.36)
	msb.set_border_width_all(2)
	msb.set_corner_radius_all(12)
	msb.content_margin_left = 18
	msb.content_margin_right = 18
	msb.content_margin_top = 14
	msb.content_margin_bottom = 14
	_stat_modal.add_theme_stylebox_override("panel", msb)
	root.add_child(_stat_modal)

	var mv := VBoxContainer.new()
	_stat_modal.add_child(mv)
	_stat_modal_lbl = Label.new()
	_stat_modal_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stat_modal_lbl.add_theme_font_size_override("font_size", 16)
	mv.add_child(_stat_modal_lbl)
	var mclose := _make_pill_btn("닫기", Color(0.45, 0.16, 0.18), Vector2(100, 34))
	mclose.pressed.connect(func() -> void: _stat_modal.visible = false)
	mv.add_child(mclose)


func _make_pill_btn(txt: String, bg_col: Color, min_sz: Vector2) -> Button:
	var b := Button.new()
	b.text = txt
	b.custom_minimum_size = min_sz
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg_col
	sb.border_color = Color(0.86, 0.74, 0.42, 0.85)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	b.add_theme_stylebox_override("normal", sb)
	var hsb := sb.duplicate() as StyleBoxFlat
	hsb.bg_color = bg_col.lightened(0.18)
	b.add_theme_stylebox_override("hover", hsb)
	b.add_theme_stylebox_override("pressed", hsb)
	b.add_theme_font_size_override("font_size", 14)
	return b


func _make_circle_skill_btn(txt: String, bg_col: Color, sz: Vector2, icon_tex: Texture2D = null) -> Button:
	var b := Button.new()
	b.text = "" if icon_tex != null else txt
	b.custom_minimum_size = sz
	b.size = sz
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(bg_col.r, bg_col.g, bg_col.b, 0.92)
	sb.border_color = Color(0.95, 0.82, 0.42, 0.95)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(int(sz.x * 0.5))
	b.add_theme_stylebox_override("normal", sb)
	var hsb := sb.duplicate() as StyleBoxFlat
	hsb.bg_color = bg_col.lightened(0.22)
	b.add_theme_stylebox_override("hover", hsb)
	b.add_theme_stylebox_override("pressed", hsb)
	b.add_theme_font_size_override("font_size", 15)
	if icon_tex != null:
		var tr := TextureRect.new()
		tr.texture = icon_tex
		tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		tr.offset_left = 10
		tr.offset_top = 8
		tr.offset_right = -10
		tr.offset_bottom = -16
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(tr)
		var sub := Label.new()
		sub.text = txt
		sub.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		sub.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		sub.add_theme_font_size_override("font_size", 12)
		sub.add_theme_color_override("font_outline_color", Color.BLACK)
		sub.add_theme_constant_override("outline_size", 4)
		sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(sub)
	return b


func _attach_cd_overlay(btn: Button) -> Label:
	var lbl := Label.new()
	lbl.visible = false
	lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 18)
	lbl.add_theme_color_override("font_color", Color(1.0, 0.96, 0.72))
	lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	lbl.add_theme_constant_override("outline_size", 5)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(lbl)
	return lbl


func _slot_ko_name(slot: String) -> String:
	match slot:
		"armor": return "갑옷"
		"helm": return "투구"
		"weapon": return "무기"
		"wing": return "날개"
		"gloves": return "장갑"
		"boots": return "부츠"
		_: return ""


func _rarity_color(r: String) -> Color:
	match r:
		"legendary": return Color(1.0, 0.65, 0.16, 0.95)
		"epic": return Color(0.78, 0.36, 0.98, 0.95)
		"rare": return Color(0.32, 0.68, 1.0, 0.92)
		_: return Color(0.68, 0.66, 0.62, 0.85)
