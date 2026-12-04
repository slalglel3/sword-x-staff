class_name OpenWorldMap
extends Node3D
## Seamless 160m x 160m connected Open-World terrain + stylized props + Ancient Runic Boss Sanctuary.
## Zero cliff-jumping or disconnected maps: smooth continuous paths link all 5 open-world regions.

signal chest_opened(chest_id: String, world_pos: Vector3, loot_items: Array)
signal shrine_used(world_pos: Vector3)

const WORLD_HALF := 74.0
const BOSS_CENTER := Vector2(0.0, -52.0)
const BOSS_ARENA_RADIUS := 14.5
const START_CAMP := Vector2(0.0, 22.0)
const CRYSTAL_GROVE := Vector2(28.0, -14.0)
const RUIN_OUTPOST := Vector2(-28.0, -18.0)

const TERRAIN_SHADER := preload("res://shaders/terrain_openworld.gdshader")
const TOON_SHADER := preload("res://shared/shaders/toon_cel_outline.gdshader")
const OUTLINE_SHADER := preload("res://shared/shaders/toon_outline_nextpass.gdshader")

var _obstacles: Array[Dictionary] = [] # [{ "pos": Vector2, "r": float }]
var _chests: Array[Dictionary] = []    # [{ "id": String, "pos": Vector3, "node": Node3D, "opened": bool, "loot": Array }]
var _shrine_pos: Vector3 = Vector3(-4.5, 0.0, 20.0)
var _altar_pos: Vector3 = Vector3(0.0, 0.0, -52.0)
var _altar_beacon: MeshInstance3D = null


func build_world() -> void:
	_build_terrain_mesh()
	_build_world_props()
	_build_boss_sanctuary()
	_build_chests_and_shrine()


## Deterministic continuous terrain height across the entire seamless open world.
func get_height(x: float, z: float) -> float:
	var p := Vector2(x, z)
	# Keep Boss Sanctuary flat & crisp for readable telegraphs and stone plaza
	var d_boss := p.distance_to(BOSS_CENTER)
	var boss_flat := 1.0 - smoothstep_f(12.0, 20.0, d_boss)

	# Keep start camp flat
	var d_start := p.distance_to(START_CAMP)
	var start_flat := 1.0 - smoothstep_f(6.0, 14.0, d_start)

	# Gentle scenic rolling meadow elevation + slight northward rise toward Sanctuary
	var north_rise := clampf((-z + 24.0) / 86.0, 0.0, 1.0) * 2.1
	var wave := sin(x * 0.055) * cos(z * 0.055) * 0.75 + sin(x * 0.11 + 1.2) * 0.28

	# Outer forest perimeter rises smoothly into forested hills (natural open-world boundary)
	var edge_dist := maxf(absf(x), absf(z))
	var rim := smoothstep_f(58.0, 76.0, edge_dist) * 6.5

	var h := (north_rise + wave * (1.0 - maxf(boss_flat, start_flat))) + rim
	# Blend boss sanctuary to crisp plateau height 2.05m
	h = lerpf(h, 2.05, boss_flat)
	return h


## Distance to seamless dirt road network (0 = center of dirt road, 1 = grassy meadow).
func get_road_factor(x: float, z: float) -> float:
	var p := Vector2(x, z)
	# Main curving north-south highway from Start (0,24) through Meadow (0,-12) to Boss Sanctuary (0,-52)
	var curve_x := sin((z - 10.0) * 0.085) * 4.2
	if z < -34.0:
		curve_x *= smoothstep_f(-52.0, -34.0, z)
	var d_main := absf(x - curve_x)
	if z > 25.0 or z < -52.0:
		d_main = 999.0

	# East branch road toward Crystal Spirit Grove (28, -14)
	var d_east := _dist_to_segment(p, Vector2(2.0, -2.0), CRYSTAL_GROVE)
	# West branch road toward Mossy Ruin Outpost (-28, -18)
	var d_west := _dist_to_segment(p, Vector2(-3.0, -4.0), RUIN_OUTPOST)

	var min_d := minf(d_main, minf(d_east, d_west))
	return 1.0 - smoothstep_f(2.4, 4.9, min_d)


func get_zone_name(pos: Vector3) -> String:
	var p := Vector2(pos.x, pos.z)
	if p.distance_to(BOSS_CENTER) < 18.0:
		return "고대 룬 결계 투기장"
	if p.distance_to(CRYSTAL_GROVE) < 16.0:
		return "수정 영혼의 숲"
	if p.distance_to(RUIN_OUTPOST) < 16.0:
		return "고대 성소 유적"
	if pos.z > 10.0:
		return "여명의 숲 입구"
	return "햇살 슬라임 초원"


func resolve_world_collision(pos: Vector3, radius: float = 0.55) -> Vector3:
	var p := Vector2(clampf(pos.x, -64.0, 64.0), clampf(pos.z, -66.0, 34.0))
	for ob in _obstacles:
		var op: Vector2 = ob["pos"]
		var min_d: float = float(ob["r"]) + radius
		var delta := p - op
		var d := delta.length()
		if d < min_d and d > 0.0001:
			p = op + (delta / d) * min_d
	return Vector3(p.x, get_height(p.x, p.y), p.y)


func try_interact_nearby(player_pos: Vector3) -> String:
	for ch in _chests:
		if not bool(ch["opened"]):
			var cp: Vector3 = ch["pos"]
			if Vector2(cp.x - player_pos.x, cp.z - player_pos.z).length() <= 3.0:
				ch["opened"] = true
				var node: Node3D = ch["node"]
				# Pop lid visual scale/tilt on open
				var tw := create_tween()
				tw.tween_property(node, "scale", Vector3(1.18, 0.85, 1.18), 0.14)
				tw.tween_property(node, "scale", Vector3.ONE, 0.18)
				chest_opened.emit(str(ch["id"]), cp, ch["loot"])
				return "chest"
	if Vector2(_shrine_pos.x - player_pos.x, _shrine_pos.z - player_pos.z).length() <= 3.2:
		shrine_used.emit(_shrine_pos)
		return "shrine"
	return ""


func get_unopened_chests() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for ch in _chests:
		if not bool(ch["opened"]):
			out.append(ch["pos"])
	return out


func set_boss_altar_active(active: bool) -> void:
	if _altar_beacon != null:
		_altar_beacon.visible = active


func _build_terrain_mesh() -> void:
	var grid := 112
	var span := 152.0
	var half := span * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var verts: Array[Vector3] = []
	var cols: Array[Color] = []
	verts.resize((grid + 1) * (grid + 1))
	cols.resize((grid + 1) * (grid + 1))

	for iz in range(grid + 1):
		for ix in range(grid + 1):
			var x := -half + float(ix) / float(grid) * span
			var z := -half + float(iz) / float(grid) * span
			var y := get_height(x, z)
			var road := get_road_factor(x, z)

			var p := Vector2(x, z)
			var d_boss := p.distance_to(BOSS_CENTER)
			var stone_w := 1.0 - smoothstep_f(BOSS_ARENA_RADIUS - 1.2, BOSS_ARENA_RADIUS + 1.0, d_boss)

			# Inlaid glowing cyan rune ring & diamond inside the stone Boss Sanctuary (matches frame_09.png!)
			var rune_w := 0.0
			if d_boss < BOSS_ARENA_RADIUS:
				var ring1 := 1.0 - smoothstep_f(0.0, 0.45, absf(d_boss - 9.2))
				var ring2 := 1.0 - smoothstep_f(0.0, 0.35, absf(d_boss - 4.4))
				var angle := atan2(z - BOSS_CENTER.y, x - BOSS_CENTER.x)
				var spoke := 1.0 - smoothstep_f(0.0, 0.09, absf(sin(angle * 4.0)))
				var spoke_range := smoothstep_f(4.2, 4.8, d_boss) * (1.0 - smoothstep_f(9.5, 13.5, d_boss))
				var center_diamond := 1.0 - smoothstep_f(1.2, 1.8, absf(x - BOSS_CENTER.x) + absf(z - (BOSS_CENTER.y + 8.6)))
				rune_w = clampf(maxf(maxf(ring1, ring2), maxf(spoke * spoke_range, center_diamond)), 0.0, 1.0)

			var idx := iz * (grid + 1) + ix
			verts[idx] = Vector3(x, y, z)
			cols[idx] = Color(road * (1.0 - stone_w), stone_w, rune_w, 1.0)

	for iz in range(grid):
		for ix in range(grid):
			var i00 := iz * (grid + 1) + ix
			var i10 := i00 + 1
			var i01 := i00 + (grid + 1)
			var i11 := i01 + 1
			for tri in [[i00, i10, i11], [i00, i11, i01]]:
				for vi in tri:
					st.set_color(cols[vi])
					st.add_vertex(verts[vi])

	st.generate_normals()
	var mesh := st.commit()
	var mi := MeshInstance3D.new()
	mi.name = "OpenWorldTerrain"
	mi.mesh = mesh
	var sm := ShaderMaterial.new()
	sm.shader = TERRAIN_SHADER
	mi.material_override = sm
	add_child(mi)


func _build_world_props() -> void:
	var pine_scene := load("res://assets/models/props/pine_tree.glb") as PackedScene
	var lamp_scene := load("res://assets/models/props/lantern_post.glb") as PackedScene
	var wall_scene := load("res://assets/models/props/stone_wall.glb") as PackedScene
	var mush_scene := load("res://assets/models/props/mushroom_red.glb") as PackedScene
	var flower_scene := load("res://assets/models/props/crystal_flower.glb") as PackedScene
	var rock_scene := load("res://assets/models/props/boulder_moss.glb") as PackedScene

	var rng := RandomNumberGenerator.new()
	rng.seed = 20261204

	# Dense stylized conifer forest framing trails & clearing borders
	for i in range(110):
		var px := rng.randf_range(-62.0, 62.0)
		var pz := rng.randf_range(-68.0, 36.0)
		if get_road_factor(px, pz) > 0.16:
			continue
		var p2 := Vector2(px, pz)
		if p2.distance_to(BOSS_CENTER) < 17.5 or p2.distance_to(START_CAMP) < 9.0:
			continue
		if p2.distance_to(CRYSTAL_GROVE) < 8.5 or p2.distance_to(RUIN_OUTPOST) < 8.5:
			continue
		var tree := _spawn_prop(pine_scene, Vector3(px, get_height(px, pz) - 0.15, pz), rng.randf_range(0.88, 1.38), rng.randf_range(0.0, TAU), false)
		if tree != null:
			_obstacles.append({ "pos": p2, "r": 0.72 })

	# Curated scenic trail-border pine clusters so forest canopy & long shadows frame every trail & boss vista!
	var scenic_pines := [
		Vector2(-7.8, 19.5), Vector2(7.6, 17.0), Vector2(-8.6, 11.5), Vector2(8.4, 8.5),
		Vector2(-7.4, 2.0), Vector2(8.0, -3.5), Vector2(-8.5, -10.5), Vector2(8.8, -16.0),
		Vector2(-7.6, -24.0), Vector2(8.2, -29.0), Vector2(-9.2, -37.0), Vector2(9.4, -39.0),
		Vector2(-15.8, -46.0), Vector2(15.8, -46.0), Vector2(-13.5, -63.0), Vector2(13.5, -63.0),
		Vector2(0.0, -68.5), Vector2(-6.5, -67.0), Vector2(6.5, -67.0),
	]
	for sp in scenic_pines:
		var tnode := _spawn_prop(pine_scene, Vector3(sp.x, get_height(sp.x, sp.y) - 0.15, sp.y), rng.randf_range(1.02, 1.34), rng.randf_range(0.0, TAU), false)
		if tnode != null:
			_obstacles.append({ "pos": sp, "r": 0.72 })

	# Curated trailside lanterns (with warm OmniLight3D pools matching video!)
	var lantern_spots := [
		Vector2(4.2, 18.0),
		Vector2(-3.8, 3.5),
		Vector2(4.8, -14.0),
		Vector2(-4.2, -31.0),
		Vector2(18.0, -10.5),
		Vector2(-18.5, -13.0),
	]
	for idx in range(lantern_spots.size()):
		var lp: Vector2 = lantern_spots[idx]
		var y := get_height(lp.x, lp.y)
		var lnode := _spawn_prop(lamp_scene, Vector3(lp.x, y, lp.y), 1.0, (-0.35 if lp.x > 0 else 2.8), false)
		if lnode != null:
			var light := OmniLight3D.new()
			light.light_color = Color(1.0, 0.84, 0.44)
			light.light_energy = 1.6
			light.omni_range = 7.5
			light.position = Vector3(0.0, 1.9, 0.0)
			lnode.add_child(light)
			_obstacles.append({ "pos": lp, "r": 0.45 })

	# Mossy stone ruin walls along the trail and ruin outpost
	var wall_specs := [
		{ "pos": Vector2(-5.8, 12.0), "rot": 0.42 },
		{ "pos": Vector2(6.5, -24.0), "rot": -0.36 },
		{ "pos": Vector2(-24.0, -14.0), "rot": 0.85 },
		{ "pos": Vector2(-31.0, -21.0), "rot": -0.42 },
	]
	for ws in wall_specs:
		var wp: Vector2 = ws["pos"]
		_spawn_prop(wall_scene, Vector3(wp.x, get_height(wp.x, wp.y) - 0.08, wp.y), 1.15, float(ws["rot"]), true)
		_obstacles.append({ "pos": wp, "r": 1.35 })

	# Mossy boulders scattered organically
	var rock_spots := [
		Vector2(-6.5, 22.0), Vector2(7.8, 7.0), Vector2(-9.5, -6.0),
		Vector2(11.2, -28.0), Vector2(23.0, -19.0), Vector2(-21.0, -24.0),
	]
	for rp in rock_spots:
		_spawn_prop(rock_scene, Vector3(rp.x, get_height(rp.x, rp.y) - 0.1, rp.y), rng.randf_range(0.85, 1.25), rng.randf_range(0.0, TAU), true)
		_obstacles.append({ "pos": rp, "r": 1.2 })

	# Red spotted mushrooms & luminous cyan spirit flowers along grass borders
	for i in range(36):
		var fx := rng.randf_range(-42.0, 42.0)
		var fz := rng.randf_range(-46.0, 28.0)
		if get_road_factor(fx, fz) > 0.55 or Vector2(fx, fz).distance_to(BOSS_CENTER) < 15.0:
			continue
		var sc := mush_scene if (i % 3 == 0) else flower_scene
		_spawn_prop(sc, Vector3(fx, get_height(fx, fz) - 0.03, fz), rng.randf_range(0.85, 1.35), rng.randf_range(0.0, TAU), false)


func _build_boss_sanctuary() -> void:
	var mono_scene := load("res://assets/models/props/ruin_monolith.glb") as PackedScene
	var ring_count := 8
	for i in range(ring_count):
		var ang := float(i) / float(ring_count) * TAU + 0.38
		# Leave south entrance gap open so player walks straight in up the dirt road!
		if absf(ang - PI * 0.5) < 0.46:
			continue
		var px := BOSS_CENTER.x + cos(ang) * (BOSS_ARENA_RADIUS + 0.6)
		var pz := BOSS_CENTER.y + sin(ang) * (BOSS_ARENA_RADIUS + 0.6)
		var face_rot := atan2(BOSS_CENTER.x - px, BOSS_CENTER.y - pz)
		_spawn_prop(mono_scene, Vector3(px, get_height(px, pz) - 0.1, pz), 1.32, face_rot, true)
		_obstacles.append({ "pos": Vector2(px, pz), "r": 0.95 })

	# Re-summon altar crystal (hidden while boss is alive, glows cyan after clear!)
	var altar := MeshInstance3D.new()
	var oct := SphereMesh.new()
	oct.radius = 0.55
	oct.height = 1.4
	oct.radial_segments = 6
	oct.rings = 2
	altar.mesh = oct
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.32, 0.95, 1.0)
	mat.emission_enabled = true
	mat.emission = Color(0.28, 0.92, 1.0)
	mat.emission_energy_multiplier = 3.2
	altar.material_override = mat
	altar.position = Vector3(BOSS_CENTER.x, get_height(BOSS_CENTER.x, BOSS_CENTER.y) + 1.3, BOSS_CENTER.y)
	altar.visible = false
	add_child(altar)
	_altar_beacon = altar


func _build_chests_and_shrine() -> void:
	var chest_scene := load("res://assets/models/props/treasure_chest.glb") as PackedScene
	var chest_defs := [
		{ "id": "chest_crystal_grove", "pos": Vector2(CRYSTAL_GROVE.x, CRYSTAL_GROVE.y), "loot": ["staff_azure", "mana_gem", "apple_heal"] },
		{ "id": "chest_ruin_outpost", "pos": Vector2(RUIN_OUTPOST.x, RUIN_OUTPOST.y), "loot": ["sword_astral", "wings_seraph", "mana_gem"] },
	]
	for cd in chest_defs:
		var cp2: Vector2 = cd["pos"]
		var pos3 := Vector3(cp2.x, get_height(cp2.x, cp2.y), cp2.y)
		var node := _spawn_prop(chest_scene, pos3, 1.25, 0.25, true)
		if node != null:
			var glow := OmniLight3D.new()
			glow.light_color = Color(1.0, 0.85, 0.35)
			glow.light_energy = 1.8
			glow.omni_range = 5.5
			glow.position = Vector3(0.0, 1.1, 0.0)
			node.add_child(glow)
			_chests.append({
				"id": cd["id"],
				"pos": pos3,
				"node": node,
				"opened": false,
				"loot": cd["loot"],
			})

	# Start Camp Healing Waystone Shrine
	var mono_scene := load("res://assets/models/props/ruin_monolith.glb") as PackedScene
	_shrine_pos = Vector3(-4.5, get_height(-4.5, 20.0), 20.0)
	var shrine := _spawn_prop(mono_scene, _shrine_pos, 0.82, 0.55, true)
	if shrine != null:
		var s_light := OmniLight3D.new()
		s_light.light_color = Color(0.35, 1.0, 0.85)
		s_light.light_energy = 2.2
		s_light.omni_range = 6.0
		s_light.position = Vector3(0.0, 1.8, 0.0)
		shrine.add_child(s_light)
		_obstacles.append({ "pos": Vector2(_shrine_pos.x, _shrine_pos.z), "r": 0.75 })


func _spawn_prop(scene: PackedScene, pos: Vector3, sc: float, rot_y: float, add_outline: bool) -> Node3D:
	if scene == null:
		return null
	var inst := scene.instantiate() as Node3D
	inst.position = pos
	inst.scale = Vector3.ONE * sc
	inst.rotation.y = rot_y
	add_child(inst)
	_apply_cel_recursive(inst, add_outline)
	return inst


func _apply_cel_recursive(node: Node, add_outline: bool) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			for s in range(mi.mesh.get_surface_count()):
				var orig := mi.get_active_material(s)
				var sm := ShaderMaterial.new()
				sm.shader = TOON_SHADER
				sm.set_shader_parameter("shadow_tint", Color(0.22, 0.30, 0.44, 1.0))
				sm.set_shader_parameter("rim_strength", 0.18)
				var is_emissive := false
				if orig is BaseMaterial3D:
					var bm := orig as BaseMaterial3D
					sm.set_shader_parameter("albedo_color", bm.albedo_color)
					if bm.albedo_texture != null:
						sm.set_shader_parameter("albedo_tex", bm.albedo_texture)
						sm.set_shader_parameter("use_albedo_tex", true)
					if bm.emission_enabled and bm.emission_energy_multiplier > 0.1:
						sm.set_shader_parameter("emission_color", bm.emission)
						sm.set_shader_parameter("emission_strength", bm.emission_energy_multiplier)
						is_emissive = true
				if add_outline and not is_emissive:
					var om := ShaderMaterial.new()
					om.shader = OUTLINE_SHADER
					om.set_shader_parameter("outline_width", 0.014)
					sm.next_pass = om
				mi.set_surface_override_material(s, sm)
	for c in node.get_children():
		_apply_cel_recursive(c, add_outline)


func _dist_to_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var denom := maxf(ab.length_squared(), 0.0001)
	var t := clampf((p - a).dot(ab) / denom, 0.0, 1.0)
	return p.distance_to(a + ab * t)


func smoothstep_f(edge0: float, edge1: float, x: float) -> float:
	var t := clampf((x - edge0) / maxf(edge1 - edge0, 0.0001), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)
