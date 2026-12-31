extends SceneTree

## V4-04 self-test: formal enemy sprite sheets (`goblin.png` / `boss_warden.png`).
## Locks the exported 256x320 RGBA 4x5 sheet contract from the green-screen
## pipeline: Nearest / no-mipmap import, per-frame foot anchor (32, 54), no
## cell-edge clipping, no chroma-green fringe, a flat horizontal death frame,
## and PixelUnitSprite mapping enemy_* -> goblin.png / boss_* -> boss_warden.png
## (including a live BattleScene placement check).
## V4-10 (O-08b) extends the same contract to the four per-archetype enemy
## sheets (goblin_shield / goblin_slinger / goblin_warlock / goblin_brute) and
## checks that BattleScene picks the sheet from each unit's grid `archetype`.

const GOBLIN_PATH := "res://assets/battle/enemies/goblin.png"
const BOSS_PATH := "res://assets/battle/enemies/boss_warden.png"
const SHIELD_PATH := "res://assets/battle/enemies/goblin_shield.png"
const SLINGER_PATH := "res://assets/battle/enemies/goblin_slinger.png"
const WARLOCK_PATH := "res://assets/battle/enemies/goblin_warlock.png"
const BRUTE_PATH := "res://assets/battle/enemies/goblin_brute.png"
const ALL_SHEETS: Array = [
	["goblin", GOBLIN_PATH],
	["goblin_shield", SHIELD_PATH],
	["goblin_slinger", SLINGER_PATH],
	["goblin_warlock", WARLOCK_PATH],
	["goblin_brute", BRUTE_PATH],
	["boss_warden", BOSS_PATH],
]
const FRAME_W := 64
const FRAME_H := 64
const COLS := 4
const ROWS := 5
const FOOT_Y := 54
const FOOT_X := 32

var _passed: int = 0
var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run_tests")


func _assert_eq(actual, expected, label: String) -> void:
	if actual == expected:
		_passed += 1
	else:
		_failures.append("%s (expected=%s, actual=%s)" % [label, str(expected), str(actual)])


func _assert_true(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
	else:
		_failures.append(label)


func _assert_false(cond: bool, label: String) -> void:
	if not cond:
		_passed += 1
	else:
		_failures.append(label)


func _assert_almost(actual: float, expected: float, label: String) -> void:
	if absf(actual - expected) <= 0.0001:
		_passed += 1
	else:
		_failures.append("%s (expected=%s, actual=%s)" % [label, str(expected), str(actual)])


func _run_tests() -> void:
	for pair in ALL_SHEETS:
		_test_sheet_contract(String(pair[0]), String(pair[1]))
	_test_import_and_sprite_contract()
	await _test_live_battle_sheets()
	await _test_v414_apology_sheet()

	print("=== V4-04 Enemy Art Self-Test Summary ===")
	print("Passed: %d | Failed: %d" % [_passed, _failures.size()])
	for msg in _failures:
		push_error("FAIL: %s" % msg)
	quit(1 if not _failures.is_empty() else 0)


func _sheet_image(path: String) -> Image:
	var tex := load(path) as Texture2D
	if tex != null:
		var img := tex.get_image()
		if img != null:
			return img
	return Image.load_from_file(ProjectSettings.globalize_path(path))


func _frame_stats(img: Image, ri: int, ci: int) -> Dictionary:
	var x0 := ci * FRAME_W
	var y0 := ri * FRAME_H
	var min_x := 9999
	var max_x := -1
	var min_y := 9999
	var max_y := -1
	var count := 0
	for y in range(FRAME_H):
		for x in range(FRAME_W):
			var c := img.get_pixel(x0 + x, y0 + y)
			if c.a > 0.16:
				count += 1
				min_x = mini(min_x, x)
				max_x = maxi(max_x, x)
				min_y = mini(min_y, y)
				max_y = maxi(max_y, y)
	return {"count": count, "min_x": min_x, "max_x": max_x, "min_y": min_y, "max_y": max_y,
		"w": max_x - min_x + 1, "h": max_y - min_y + 1}


func _fringe_count(img: Image) -> int:
	var n := 0
	for y in range(img.get_height()):
		for x in range(img.get_width()):
			var c := img.get_pixel(x, y)
			if c.a <= 0.16:
				continue
			if c.g - maxf(c.r, c.b) > 0.16:
				n += 1
	return n


func _test_sheet_contract(key: String, path: String) -> void:
	_assert_true(FileAccess.file_exists(path), "V4-04 %s sheet file exists" % key)
	var img := _sheet_image(path)
	if img == null:
		_assert_true(false, "V4-04 %s sheet loads as an image" % key)
		return
	_assert_eq(img.get_width(), 256, "V4-04 %s sheet width 256 (4 cols x 64)" % key)
	_assert_eq(img.get_height(), 320, "V4-04 %s sheet height 320 (5 rows x 64)" % key)
	_assert_true(img.detect_alpha() != Image.ALPHA_NONE, "V4-04 %s sheet carries an alpha channel (RGBA)" % key)
	_assert_true(img.get_pixel(0, 0).a < 0.05, "V4-04 %s sheet background is transparent (no green plate)" % key)
	_assert_eq(_fringe_count(img), 0, "V4-04 %s sheet has zero chroma-green fringe pixels (g - max(r,b) <= 0.16)" % key)

	for ri in range(ROWS):
		for ci in range(COLS):
			var s := _frame_stats(img, ri, ci)
			var tag := "%s r%dc%d" % [key, ri, ci]
			_assert_true(int(s["count"]) >= 30, "V4-04 %s frame is non-empty" % tag)
			_assert_true(int(s["min_x"]) >= 1 and int(s["max_x"]) <= FRAME_W - 2,
				"V4-04 %s frame never clips the left/right cell border (x %d..%d)" % [tag, int(s["min_x"]), int(s["max_x"])])
			_assert_true(int(s["min_y"]) >= 1 and int(s["max_y"]) <= FRAME_H - 2,
				"V4-04 %s frame never clips the top/bottom cell border (y %d..%d)" % [tag, int(s["min_y"]), int(s["max_y"])])
			var center := (float(s["min_x"]) + float(s["max_x"])) * 0.5
			_assert_true(absf(center - float(FOOT_X)) <= 3.0,
				"V4-04 %s frame horizontally centred near x=32 (center=%.1f)" % [tag, center])
			if ri <= 3:
				_assert_true(absi(int(s["max_y"]) - FOOT_Y) <= 1,
					"V4-04 %s standing frame feet land on y=54 (max_y=%d)" % [tag, int(s["max_y"])])
			elif ci <= 1:
				_assert_true(absi(int(s["max_y"]) - FOOT_Y) <= 1,
					"V4-04 %s hurt frames 0/1 stay standing on y=54 (max_y=%d)" % [tag, int(s["max_y"])])

	# Row 4 frame 3: completely flat horizontal defeat pose.
	var dead := _frame_stats(img, ROWS - 1, COLS - 1)
	_assert_true(int(dead["w"]) > int(dead["h"]), "V4-04 %s death frame lies horizontally (w > h)" % key)
	_assert_true(int(dead["h"]) <= 30, "V4-04 %s death frame is flat (h <= 30px)" % key)
	_assert_true(int(dead["min_y"]) >= 30, "V4-04 %s death frame rests on the ground line, not floating" % key)


func _test_import_and_sprite_contract() -> void:
	for pair in ALL_SHEETS:
		var import_text := FileAccess.get_file_as_string(String(pair[1]) + ".import")
		_assert_true(import_text.contains("mipmaps/generate=false"),
			"V4-04 %s import disables mipmaps" % String(pair[0]))
		_assert_true(import_text.contains("compress/mode=0"),
			"V4-04 %s import keeps lossless texture compression" % String(pair[0]))
	_assert_eq(int(ProjectSettings.get_setting("rendering/textures/canvas_textures/default_texture_filter", -1)), 0,
		"V4-04 project default texture filter is Nearest (0)")

	_assert_eq(PixelUnitSprite.FRAME_W, 64, "V4-04 PixelUnitSprite frame width 64")
	_assert_eq(PixelUnitSprite.FRAME_H, 64, "V4-04 PixelUnitSprite frame height 64")
	_assert_eq(PixelUnitSprite.COLS, 4, "V4-04 PixelUnitSprite 4 columns")
	_assert_eq(PixelUnitSprite.ROWS, 5, "V4-04 PixelUnitSprite 5 rows")
	_assert_almost(PixelUnitSprite.FOOT_X, 32.0, "V4-04 PixelUnitSprite foot anchor x=32")
	_assert_almost(PixelUnitSprite.FEET_Y, 54.0, "V4-04 PixelUnitSprite foot anchor y=54")

	_assert_eq(PixelUnitSprite.sheet_path_for(&"enemy_1"), GOBLIN_PATH, "V4-04 enemy_1 maps to goblin.png")
	_assert_eq(PixelUnitSprite.sheet_path_for(&"enemy_2"), GOBLIN_PATH, "V4-04 enemy_2 maps to goblin.png")
	_assert_eq(PixelUnitSprite.sheet_path_for(&"enemy_3"), GOBLIN_PATH, "V4-04 enemy_3 maps to goblin.png")
	_assert_eq(PixelUnitSprite.sheet_path_for(&"boss_abyss_warden"), BOSS_PATH, "V4-04 boss_abyss_warden maps to boss_warden.png")
	_assert_eq(PixelUnitSprite.sheet_path_for(&"boss_add_1"), BOSS_PATH, "V4-04 boss_add_1 maps to boss_warden.png")

	# V4-10 (O-08b): per-archetype enemy sheets share the same contract.
	var arch_expect := {
		&"skirmisher": GOBLIN_PATH,
		&"shield": SHIELD_PATH,
		&"ranged": SLINGER_PATH,
		&"caster": WARLOCK_PATH,
		&"bruiser": BRUTE_PATH,
	}
	for arch in arch_expect.keys():
		_assert_eq(PixelUnitSprite.enemy_sheet_path_for(arch), arch_expect[arch],
			"V4-10 archetype %s resolves its dedicated enemy sheet" % String(arch))
		_assert_eq(PixelUnitSprite.sheet_path_for_unit(&"enemy_2", &"", arch), arch_expect[arch],
			"V4-10 sheet_path_for_unit(enemy_2, archetype=%s) maps to the archetype sheet" % String(arch))
	_assert_eq(PixelUnitSprite.enemy_sheet_path_for(&"dragon"), GOBLIN_PATH,
		"V4-10 unknown archetype falls back to goblin.png")
	_assert_eq(PixelUnitSprite.enemy_sheet_path_for(&""), GOBLIN_PATH,
		"V4-10 empty archetype falls back to goblin.png")
	_assert_eq(PixelUnitSprite.sheet_path_for_unit(&"enemy_2", &"", &"shield"), SHIELD_PATH,
		"V4-10 shield archetype overrides the legacy enemy_* -> goblin.png mapping")
	_assert_eq(PixelUnitSprite.sheet_path_for_unit(&"boss_abyss_warden", &"", &"shield"), BOSS_PATH,
		"V4-10 boss_* ignores archetype and keeps boss_warden.png")

	var probe := PixelUnitSprite.new()
	root.add_child(probe)
	probe.set_unit(&"enemy_2", false)
	_assert_true(probe.has_unit_sprite(), "V4-04 PixelUnitSprite loads the goblin sheet for enemy_2")
	var gspr := probe.get_sprite_node()
	_assert_true(gspr.texture != null and gspr.texture.resource_path == GOBLIN_PATH,
		"V4-04 enemy_2 sprite texture is goblin.png")
	_assert_true(gspr.hframes == 4 and gspr.vframes == 5, "V4-04 enemy sprite uses 4x5 frames")
	# V4-10 (O-08b): same unit id + archetype switch must reload the texture.
	probe.set_unit(&"enemy_2", false, &"", &"shield")
	_assert_true(gspr.texture != null and gspr.texture.resource_path == SHIELD_PATH,
		"V4-10 enemy_2 with archetype=shield renders goblin_shield.png")
	_assert_eq(probe.archetype, &"shield", "V4-10 probe records the bound archetype")
	probe.set_unit(&"enemy_2", false, &"", &"bruiser")
	_assert_true(gspr.texture != null and gspr.texture.resource_path == BRUTE_PATH,
		"V4-10 switching archetype on the same unit id reloads goblin_brute.png")
	probe.set_unit(&"enemy_2", false, &"", &"shield")
	_assert_true(gspr.texture != null and gspr.texture.resource_path == SHIELD_PATH,
		"V4-10 switching back reloads goblin_shield.png")
	probe.set_unit(&"enemy_2", false, &"", &"caster")
	_assert_true(gspr.texture != null and gspr.texture.resource_path == WARLOCK_PATH,
		"V4-10 caster archetype renders goblin_warlock.png")
	probe.set_unit(&"enemy_2", false, &"", &"ranged")
	_assert_true(gspr.texture != null and gspr.texture.resource_path == SLINGER_PATH,
		"V4-10 ranged archetype renders goblin_slinger.png")
	probe.set_unit(&"enemy_2", false, &"", &"dragon")
	_assert_true(gspr.texture != null and gspr.texture.resource_path == GOBLIN_PATH,
		"V4-10 unknown archetype on a live unit falls back to goblin.png")
	probe.set_unit(&"boss_abyss_warden", false)
	_assert_true(probe.has_unit_sprite(), "V4-04 PixelUnitSprite loads the boss sheet for boss_abyss_warden")
	_assert_true(probe.get_sprite_node().texture != null
		and probe.get_sprite_node().texture.resource_path == BOSS_PATH,
		"V4-04 boss sprite texture is boss_warden.png")
	probe.queue_free()


func _test_live_battle_sheets() -> void:
	var main: Control = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var session: GameSession = main.get("session")
	var battle: Control = main.get("screens")[&"battle"]
	if session == null or battle == null:
		_assert_true(false, "V4-04 fresh session/battle available")
		main.queue_free()
		await process_frame
		return

	# V4-10 (O-08b): each encounter's enemy sheet is chosen by its archetype.
	var encounter_expect := [
		[&"", {&"enemy_1": GOBLIN_PATH, &"enemy_2": SHIELD_PATH, &"enemy_3": BRUTE_PATH}],
		[&"shield_outpost", {&"enemy_1": SHIELD_PATH, &"enemy_2": SHIELD_PATH, &"enemy_3": SLINGER_PATH}],
		[&"crag_skirmishers", {&"enemy_1": SLINGER_PATH, &"enemy_2": GOBLIN_PATH, &"enemy_3": SLINGER_PATH}],
		[&"abyss_cult", {&"enemy_1": SHIELD_PATH, &"enemy_2": WARLOCK_PATH, &"enemy_3": WARLOCK_PATH}],
	]
	for entry in encounter_expect:
		session.pending_boss_id = &""
		session.pending_encounter_id = entry[0]
		battle.call("reset_battle")
		await process_frame
		var enc_board: GridBoard = battle.get("board")
		var enc_views: Dictionary = battle.get("_cell_views")
		var enc_states: Dictionary = battle.get("unit_states")
		var expect_map: Dictionary = entry[1]
		var enc_tag := "default" if entry[0] == &"" else String(entry[0])
		for eid in [&"enemy_1", &"enemy_2", &"enemy_3"]:
			var ecell: Vector2i = enc_board.get_unit_cell(eid)
			_assert_true(ecell.x >= 0, "V4-04 %s %s is placed on the board" % [enc_tag, str(eid)])
			var estage := (enc_views.get(ecell) as Control).get("pixel_stage") as PixelUnitSprite
			var exp_path := String(expect_map[eid])
			var arch := StringName(str((enc_states.get(eid, {}) as Dictionary).get("archetype", "")))
			_assert_true(estage != null and estage.has_unit_sprite()
				and estage.get_sprite_node().texture.resource_path == exp_path,
				"V4-04 %s %s (%s) renders %s" % [enc_tag, str(eid), String(arch), exp_path.get_file()])
			_assert_almost(estage.get_foot_anchor().y, 54.0,
				"V4-04 %s %s foot anchor y=54" % [enc_tag, str(eid)])

	# Boss battle: boss + adds all render the formal boss_warden.png sheet.
	session.pending_boss_id = &"boss_abyss_warden"
	session.pending_encounter_id = &""
	battle.call("reset_battle")
	await process_frame
	var board: GridBoard = battle.get("board")
	var cell_views: Dictionary = battle.get("_cell_views")
	for bid in [&"boss_abyss_warden", &"boss_add_1"]:
		var bcell: Vector2i = board.get_unit_cell(bid)
		_assert_true(bcell.x >= 0, "V4-04 %s is placed on the board" % str(bid))
		var bstage := (cell_views.get(bcell) as Control).get("pixel_stage") as PixelUnitSprite
		_assert_true(bstage != null and bstage.has_unit_sprite()
			and bstage.get_sprite_node().texture.resource_path == BOSS_PATH,
			"V4-04 live battle %s renders the formal boss_warden.png sheet" % str(bid))

	main.queue_free()
	await process_frame


func _test_v414_apology_sheet() -> void:
	var path := PixelUnitSprite.HERO_2_APOLOGY_SHEET_PATH
	_assert_true(FileAccess.file_exists(path), "V4-14 hero_2_apology.png file exists")
	_assert_true(ResourceLoader.exists(path), "V4-14 hero_2_apology.png is a loadable resource")
	var img := _sheet_image(path)
	if img != null:
		_assert_eq(img.get_width(), 256, "V4-14 apology sheet width 256")
		_assert_eq(img.get_height(), 320, "V4-14 apology sheet height 320")
		_assert_true(img.detect_alpha() != Image.ALPHA_NONE, "V4-14 apology sheet carries alpha")
		for ci in range(COLS):
			var s := _frame_stats(img, 0, ci)
			_assert_true(int(s["count"]) >= 30, "V4-14 apology row0 frame %d non-empty" % ci)
			_assert_true(absi(int(s["max_y"]) - FOOT_Y) <= 1, "V4-14 apology row0 frame %d feet on y=54" % ci)
		var dead := _frame_stats(img, ROWS - 1, COLS - 1)
		_assert_true(int(dead["w"]) > int(dead["h"]), "V4-14 apology death frame lies horizontally")
		_assert_true(int(dead["h"]) <= 30 and int(dead["min_y"]) >= 30, "V4-14 apology death frame is flat on ground")
	else:
		_assert_true(false, "V4-14 hero_2_apology.png loads as an image")

	var import_text := FileAccess.get_file_as_string(path + ".import")
	_assert_true(import_text.contains("compress/mode=0"), "V4-14 apology import uses lossless compress/mode=0")
	_assert_true(import_text.contains("mipmaps/generate=false"), "V4-14 apology import disables mipmaps")

	_assert_eq(PixelUnitSprite.sheet_path_for(&"hero_2"), "res://assets/battle/heroes/hero_2.png",
		"V4-14 sheet_path_for(hero_2) still maps to main hero_2.png")
	_assert_eq(PixelUnitSprite.apology_sheet_for_unit(&"hero_2"), path,
		"V4-14 apology_sheet_for_unit(hero_2) returns apology sheet")
	_assert_eq(PixelUnitSprite.apology_sheet_for_unit(&"hero_1"), "", "V4-14 apology_sheet_for_unit(hero_1) is empty")

	var probe := PixelUnitSprite.new()
	root.add_child(probe)
	probe.set_unit(&"hero_2")
	_assert_true(not probe.apology_mode, "V4-14 default set_unit leaves apology_mode false")
	_assert_true(probe.get_sprite_node().texture != null and probe.get_sprite_node().texture.resource_path == PixelUnitSprite.sheet_path_for(&"hero_2"),
		"V4-14 default set_unit loads main hero_2.png")
	probe.play_state(&"attack", true)
	probe.set_unit(&"hero_2", true, &"", &"", true)
	_assert_true(probe.apology_mode, "V4-14 p_apology=true switches hero_2 into apology_mode")
	_assert_true(probe.get_sprite_node().texture != null and probe.get_sprite_node().texture.resource_path == path,
		"V4-14 apology_mode texture is hero_2_apology.png")
	probe.set_unit(&"hero_2", true, &"", &"", false)
	_assert_true(not probe.apology_mode and probe.get_sprite_node().texture.resource_path == PixelUnitSprite.sheet_path_for(&"hero_2"),
		"V4-14 switching p_apology back to false restores main hero_2.png")
	probe.set_unit(&"hero_1", true, &"", &"", true)
	_assert_true(not probe.apology_mode and probe.get_sprite_node().texture.resource_path == PixelUnitSprite.sheet_path_for(&"hero_1"),
		"V4-14 non-hero_2 ignores p_apology=true")
	probe.queue_free()

	var uview: Button = load("res://scripts/ui/UnitView.gd").new()
	root.add_child(uview)
	uview.setup(Vector2i(0, 0), "溟月", false, true, 1.0, GridBoard.TerrainType.NORMAL, &"hero_2", Vector2i.RIGHT, &"", &"", true)
	var ustage: PixelUnitSprite = uview.get("pixel_stage")
	_assert_true(ustage.apology_mode and ustage.get_sprite_node().texture.resource_path == path,
		"V4-14 UnitView.setup(apology=true) activates apology_mode")
	ustage.play_state(&"defense", true)
	uview.call("sync_unit_sprite", &"hero_2", Vector2i.RIGHT, true, &"", &"", false)
	_assert_true(not ustage.apology_mode and ustage.get_sprite_node().texture.resource_path == PixelUnitSprite.sheet_path_for(&"hero_2"),
		"V4-14 UnitView.sync_unit_sprite(false) restores main sheet")
	_assert_eq(ustage.anim_state, &"idle", "V4-14 UnitView resets animation to idle on variant switch")
	uview.queue_free()

	var main: Control = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var session: GameSession = main.get("session")
	var battle: Control = main.get("screens")[&"battle"]
	if session != null and battle != null:
		session.pending_boss_id = &""
		session.pending_encounter_id = &""
		battle.call("reset_battle")
		await process_frame
		var states: Dictionary = battle.get("unit_states")
		var board: GridBoard = battle.get("board")
		var views: Dictionary = battle.get("_cell_views")
		states["hero_2"]["tide_apology_state"] = true
		battle.call("_refresh_ui")
		await process_frame
		var hcell: Vector2i = board.get_unit_cell(&"hero_2")
		var hview: Control = views.get(hcell) as Control
		var hstage := hview.get("pixel_stage") as PixelUnitSprite if hview != null else null
		_assert_true(hstage != null and hstage.apology_mode and hstage.get_sprite_node().texture.resource_path == path,
			"V4-14 live BattleScene._refresh_ui renders hero_2 apology sheet when tide_apology_state=true")
		states["hero_2"]["tide_apology_state"] = false
		states["hero_2"]["tide_weak_rounds"] = 2
		battle.call("_refresh_ui")
		_assert_true(hstage != null and hstage.apology_mode,
			"V4-14 live BattleScene apology state also triggers on tide_weak_rounds > 0")
		states["hero_2"]["tide_weak_rounds"] = 0
		battle.call("_refresh_ui")
		_assert_true(hstage != null and not hstage.apology_mode and hstage.get_sprite_node().texture.resource_path == PixelUnitSprite.sheet_path_for(&"hero_2"),
			"V4-14 live BattleScene restores hero_2 main sheet after apology ends")
		var lock_btn := battle.get("_scraft_button") as Button
		UiTheme.apply_lock_badge(lock_btn, &"cp")
		lock_btn.size = Vector2(240, 30)
		var badge := lock_btn.get_node_or_null("LockBadge") as Label
		_assert_true(badge != null and badge.visible, "V4-14 LockBadge child exists and is visible")
		if badge != null:
			var brect := badge.get_rect()
			var parent_rect := Rect2(Vector2.ZERO, lock_btn.size)
			_assert_true(parent_rect.encloses(brect), "V4-14 LockBadge rect %s stays inside button rect %s" % [str(brect), str(parent_rect)])
	else:
		_assert_true(false, "V4-14 fresh session/battle available for apology check")
	main.queue_free()
	await process_frame
