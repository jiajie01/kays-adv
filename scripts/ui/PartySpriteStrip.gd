class_name PartySpriteStrip
extends HBoxContainer

## V3-04: shared non-grid party strip for camp / dungeon headers.
## (Town switched to clipped portrait frames inside TownNavBar in V4-29.)
## Uses the exact same PixelUnitSprite foot anchor, contact shadow and nearest
## sampling rules as the 7x3 battle grid, with deterministic per-index Z order.

const STRIP_STAGE_SIZE: Vector2 = Vector2(64.0, 64.0)
const STRIP_FOOT_ANCHOR: Vector2 = Vector2(32.0, 54.0)
const HEADER_MARGIN: float = 16.0

var _stages: Dictionary = {}
var _host_ref: WeakRef
var _header_ref: WeakRef


static func attach_to_header(host: Control, header: PanelContainer) -> PartySpriteStrip:
	var strip := PartySpriteStrip.new()
	strip.name = "PartySpriteStrip"
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip.add_theme_constant_override("separation", 2)
	strip.z_index = 5
	strip.custom_minimum_size = Vector2(4.0 * STRIP_STAGE_SIZE.x + 3.0 * 2.0, STRIP_STAGE_SIZE.y)
	host.add_child(strip)
	strip._host_ref = weakref(host)
	strip._header_ref = weakref(header)
	strip.reposition_on_header(host, header)
	host.resized.connect(strip._on_host_resized)
	header.resized.connect(strip._on_host_resized)
	return strip


func _on_host_resized() -> void:
	if _host_ref == null or _header_ref == null:
		return
	var h := _host_ref.get_ref() as Control
	var hd := _header_ref.get_ref() as PanelContainer
	if h != null and hd != null:
		reposition_on_header(h, hd)


func reposition_on_header(host: Control, header: PanelContainer) -> void:
	if not is_instance_valid(host) or not is_instance_valid(header):
		return
	var header_rect := header.get_global_rect()
	var host_origin := host.get_global_rect().position
	var local_top_left: Vector2 = header_rect.position - host_origin
	var local_end: Vector2 = local_top_left + header_rect.size
	# Header rect is unreliable while the screen is still hidden / pre-layout.
	# Fall back to the deterministic right-aligned root margin (16+10 px).
	if header_rect.size.x < 400.0 or local_end.x < 400.0:
		var host_w := host.size.x if host.size.x >= 400.0 else 1280.0
		local_top_left = Vector2(16.0, 12.0)
		local_end = Vector2(host_w - 16.0, 58.0)
	# Align strip to header top edge (independent of per-screen header text height)
	# so foot baselines stay identical across camp / dungeon / town.
	# 64px tall stages with feet at local y=54: lift strip so soles rest on the
	# header bottom border (y ~56) instead of dangling below it.
	var y: float = maxf(0.0, local_top_left.y - 10.0)
	size = Vector2(custom_minimum_size.x, STRIP_STAGE_SIZE.y)
	position = Vector2(local_end.x - custom_minimum_size.x - 14.0, y)


func refresh_from_roster(roster: Array) -> void:
	var seen: Dictionary = {}
	for i in range(roster.size()):
		var hero: Dictionary = roster[i]
		var uid := StringName(str(hero.get("id", "")))
		if uid == &"":
			continue
		seen[uid] = true
		var stage: PixelUnitSprite = _stages.get(uid)
		if stage == null or not is_instance_valid(stage):
			stage = PixelUnitSprite.new()
			stage.name = "Stage_" + String(uid)
			stage.custom_minimum_size = STRIP_STAGE_SIZE
			stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(stage)
			_stages[uid] = stage
		stage.z_index = i
		stage.set_foot_anchor(STRIP_FOOT_ANCHOR)
		stage.set_unit(uid, true, StringName(str(hero.get("job_id", ""))))
		stage.set_flip(false)
		var hp := int(hero.get("hp", 1))
		if hp <= 0:
			if stage.anim_state != &"hurt-death" or not stage.has_unit_sprite():
				stage.play_state(&"hurt-death", true, false)
		elif stage.anim_state == &"hurt-death" or stage.anim_state == &"death":
			stage.play_state(&"idle", true)
		elif stage.anim_state != &"idle" and not stage.has_unit_sprite():
			stage.play_state(&"idle", true)
	for uid in _stages.keys():
		if not seen.has(uid):
			var old: PixelUnitSprite = _stages[uid]
			_stages.erase(uid)
			if is_instance_valid(old):
				old.queue_free()
	custom_minimum_size.x = maxf(0, _stages.size()) * STRIP_STAGE_SIZE.x + maxf(0, _stages.size() - 1) * 2.0
	if _host_ref != null and _header_ref != null:
		var h := _host_ref.get_ref() as Control
		var hd := _header_ref.get_ref() as PanelContainer
		if h != null and hd != null:
			reposition_on_header(h, hd)


func get_stage(unit_id: StringName) -> PixelUnitSprite:
	return _stages.get(unit_id) as PixelUnitSprite
