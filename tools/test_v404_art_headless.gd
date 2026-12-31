extends SceneTree

## V4-04 self-test: formal enemy sprite sheets (`goblin.png` / `boss_warden.png`).
## Locks the exported 256x320 RGBA 4x5 sheet contract from the green-screen
## pipeline: Nearest / no-mipmap import, per-frame foot anchor (32, 54), no
## cell-edge clipping, no chroma-green fringe, a flat horizontal death frame,
## and PixelUnitSprite mapping enemy_* -> goblin.png / boss_* -> boss_warden.png
## (including a live BattleScene placement check).

const GOBLIN_PATH := "res://assets/battle/enemies/goblin.png"
const BOSS_PATH := "res://assets/battle/enemies/boss_warden.png"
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
	_test_sheet_contract("goblin", GOBLIN_PATH)
	_test_sheet_contract("boss_warden", BOSS_PATH)
	_test_import_and_sprite_contract()
	await _test_live_battle_sheets()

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
	for pair in [[GOBLIN_PATH, "goblin"], [BOSS_PATH, "boss_warden"]]:
		var import_text := FileAccess.get_file_as_string(String(pair[0]) + ".import")
		_assert_true(import_text.contains("mipmaps/generate=false"),
			"V4-04 %s import disables mipmaps" % String(pair[1]))
		_assert_true(import_text.contains("compress/mode=0"),
			"V4-04 %s import keeps lossless texture compression" % String(pair[1]))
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

	var probe := PixelUnitSprite.new()
	root.add_child(probe)
	probe.set_unit(&"enemy_2", false)
	_assert_true(probe.has_unit_sprite(), "V4-04 PixelUnitSprite loads the goblin sheet for enemy_2")
	var gspr := probe.get_sprite_node()
	_assert_true(gspr.texture != null and gspr.texture.resource_path == GOBLIN_PATH,
		"V4-04 enemy_2 sprite texture is goblin.png")
	_assert_true(gspr.hframes == 4 and gspr.vframes == 5, "V4-04 enemy sprite uses 4x5 frames")
	probe.set_unit(&"boss_abyss_warden", false)
	_assert_true(probe.has_unit_sprite(), "V4-04 PixelUnitSprite loads the boss sheet for boss_abyss_warden")
	_assert_true(probe.get_sprite_node().texture != null
		and probe.get_sprite_node().texture.resource_path == BOSS_PATH,
		"V4-04 boss sprite texture is boss_warden.png")
	probe.play_state(&"attack", true)
	_assert_eq(probe.row_index, 2, "V4-04 formal enemy sheet row 2 is attack/cast")
	probe.play_state(&"hurt-death", true)
	_assert_eq(probe.row_index, 4, "V4-04 formal enemy sheet row 4 is hurt/death")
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

	# Default goblin patrol: every enemy grid cell hosts the formal goblin sheet.
	session.pending_boss_id = &""
	session.pending_encounter_id = &""
	battle.call("reset_battle")
	await process_frame
	var board: GridBoard = battle.get("board")
	var cell_views: Dictionary = battle.get("_cell_views")
	for eid in [&"enemy_1", &"enemy_2", &"enemy_3"]:
		var cell: Vector2i = board.get_unit_cell(eid)
		_assert_true(cell.x >= 0, "V4-04 %s is placed on the board" % str(eid))
		var stage := (cell_views.get(cell) as Control).get("pixel_stage") as PixelUnitSprite
		_assert_true(stage != null and stage.has_unit_sprite()
			and stage.get_sprite_node().texture.resource_path == GOBLIN_PATH,
			"V4-04 live battle %s renders the formal goblin.png sheet" % str(eid))
		_assert_almost(stage.get_foot_anchor().y, 54.0, "V4-04 live battle %s foot anchor y=54" % str(eid))

	# Boss battle: boss + adds all render the formal boss_warden.png sheet.
	session.pending_boss_id = &"boss_abyss_warden"
	session.pending_encounter_id = &""
	battle.call("reset_battle")
	await process_frame
	board = battle.get("board")
	cell_views = battle.get("_cell_views")
	for bid in [&"boss_abyss_warden", &"boss_add_1"]:
		var bcell: Vector2i = board.get_unit_cell(bid)
		_assert_true(bcell.x >= 0, "V4-04 %s is placed on the board" % str(bid))
		var bstage := (cell_views.get(bcell) as Control).get("pixel_stage") as PixelUnitSprite
		_assert_true(bstage != null and bstage.has_unit_sprite()
			and bstage.get_sprite_node().texture.resource_path == BOSS_PATH,
			"V4-04 live battle %s renders the formal boss_warden.png sheet" % str(bid))

	main.queue_free()
	await process_frame
