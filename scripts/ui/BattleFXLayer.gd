class_name BattleFXLayer
extends Control

## V4-07: hitstop / micro-shake / target flash / floating text / banner layer
## extracted from BattleScene. Presentation-only, mounted as BattleScene's
## "FxLayer" child; never touches combat math, board state or ATQueue.

var damage_fx_count: int = 0
var interrupt_fx_count: int = 0
var hitstop_count: int = 0
var shake_count: int = 0
var last_fx_event: Dictionary = {}
# V4-12: typed floating-text palette (colour + base offset per kind) and per-cell stagger slots.
const FLOAT_KINDS: Dictionary = {
	&"damage": {"color": Color(1.0, 0.38, 0.36), "size": 18, "offset": Vector2(-4.0, -2.0)},
	&"crit": {"color": Color(1.0, 0.90, 0.28), "size": 23, "offset": Vector2(22.0, -24.0), "outline": Color(0.45, 0.23, 0.02, 0.96), "outline_size": 6},
	&"back": {"color": Color(1.0, 0.45, 0.16), "size": 16, "offset": Vector2(-28.0, -12.0)},
	&"wall": {"color": Color(0.84, 0.72, 0.42), "size": 16, "offset": Vector2(28.0, -6.0)},
	&"interrupt": {"color": Color(0.90, 0.48, 1.0), "size": 19, "offset": Vector2(-12.0, -20.0), "outline": Color(0.22, 0.05, 0.30, 0.95), "outline_size": 4},
	&"supply": {"color": Color(0.45, 0.88, 1.0), "size": 15, "offset": Vector2(14.0, 14.0)},
	&"heal": {"color": Color(0.48, 0.95, 0.60), "size": 16, "offset": Vector2(-6.0, -22.0), "outline": Color(0.03, 0.20, 0.09, 0.95), "outline_size": 4},
}
const FLOAT_STAGGER: Array[Vector2] = [
	Vector2(0, 0), Vector2(22, -12), Vector2(-20, -8), Vector2(12, 16)
]
var last_float_kind: StringName = &""
var float_kind_counts: Dictionary = {}
var float_lane_last_offset: Vector2 = Vector2.ZERO
var last_float_lane: int = 0
# Hitstop / shake / float-text orchestration state (presentation only)
var hitstop_batch_running: bool = false
var hitstop_active: bool = false
var hitstop_pending_duration: float = 0.0
var hitstop_pending_amplitude: float = 0.0
var last_hitstop_duration: float = 0.0
var paused_fx_tweens: Array[Tween] = []
var flash_overlays: Dictionary = {}
var shake_origin: Vector2 = Vector2.ZERO
var shake_running: bool = false
var shake_tween: Tween
var float_text_spawn_count: int = 0
var last_float_text_cell: Vector2i = Vector2i(-1, -1)
var crit_fx_count: int = 0
var back_attack_fx_count: int = 0
var _wall_pending: Dictionary = {}
# BGM ducking state (logic counters update even in headless / without a BGM player).
var duck_count: int = 0
var last_duck_amount_db: float = 0.0
var is_ducking: bool = false
var _duck_tween: Tween
var _duck_player: AudioStreamPlayer
var _duck_base_db: float = 0.0
var _duck_restore_pending: bool = false
var _duck_seq: int = 0
var last_duck_delegated: bool = false
var _edge_flash_panel: Panel
var _edge_flash_tween: Tween

var _host: Object


func _init(host: Object = null) -> void:
	_host = host
	name = "FxLayer"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 20


func setup(host: Object) -> void:
	_host = host
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


## ---------- host access helpers ----------

func _prop(key: StringName):
	return _host.get(key) if _host != null else null


func _cell_views() -> Dictionary:
	return _prop(&"_cell_views") as Dictionary


func _at_bar() -> Control:
	return _prop(&"_at_bar") as Control


func _preview_label() -> Control:
	return _prop(&"_preview_label") as Control


func _host_position() -> Vector2:
	return _prop(&"position") as Vector2


func _set_host_position(pos: Vector2) -> void:
	if _host != null:
		_host.set("position", pos)


func cancel_transients() -> void:
	if shake_tween != null and shake_tween.is_valid():
		shake_tween.kill()
	shake_tween = null
	if shake_running:
		_set_host_position(shake_origin)
		shake_running = false
	for tw in paused_fx_tweens:
		if tw != null and tw.is_valid():
			tw.kill()
	paused_fx_tweens.clear()
	hitstop_batch_running = false
	hitstop_active = false
	hitstop_pending_duration = 0.0
	hitstop_pending_amplitude = 0.0
	_wall_pending.clear()
	if _edge_flash_tween != null and _edge_flash_tween.is_valid():
		_edge_flash_tween.kill()
	_edge_flash_tween = null
	_edge_flash_panel = null
	_stop_bgm_duck()
	restore_flash_cells()
	for child in get_children():
		child.queue_free()


## ---------- BGM ducking & screen-edge flash (presentation only) ----------

func duck_bgm(duration: float = 0.35, amount_db: float = 10.0) -> void:
	duck_count += 1
	last_duck_amount_db = amount_db
	is_ducking = true
	_duck_seq += 1
	var seq := _duck_seq
	if not is_inside_tree():
		return
	var am := get_node_or_null("/root/AudioManager")
	if am != null and am.has_method("duck_bgm"):
		last_duck_delegated = true
		if _duck_tween != null and _duck_tween.is_valid():
			_duck_tween.kill()
		_duck_tween = null
		_duck_restore_pending = false
		am.call("duck_bgm", duration, amount_db)
		var tree := get_tree()
		if tree != null:
			tree.create_timer(maxf(0.05, duration) + 0.06).timeout.connect(func() -> void:
				if seq == _duck_seq:
					is_ducking = false
			)
		return
	last_duck_delegated = false
	if am == null:
		return
	var player := am.get("_bgm_player") as AudioStreamPlayer
	if player == null or not is_instance_valid(player):
		return
	if _duck_tween != null and _duck_tween.is_valid():
		_duck_tween.kill()
		_duck_tween = null
	if not _duck_restore_pending or _duck_player != player:
		_duck_base_db = player.volume_db
	_duck_player = player
	_duck_restore_pending = true
	player.volume_db = maxf(-60.0, _duck_base_db - absf(amount_db))
	var hold := minf(0.06, maxf(0.05, duration) * 0.2)
	var ramp := maxf(0.05, duration)
	var tw := create_tween()
	_duck_tween = tw
	tw.tween_interval(hold)
	tw.tween_property(player, "volume_db", _duck_base_db, ramp).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func() -> void:
		_duck_restore_pending = false
		is_ducking = false
		_duck_tween = null
	)


func _stop_bgm_duck() -> void:
	_duck_seq += 1
	if _duck_tween != null and _duck_tween.is_valid():
		_duck_tween.kill()
	_duck_tween = null
	if _duck_restore_pending and _duck_player != null and is_instance_valid(_duck_player):
		_duck_player.volume_db = _duck_base_db
	_duck_restore_pending = false
	is_ducking = false
	if is_inside_tree():
		var am := get_node_or_null("/root/AudioManager")
		if am != null and am.has_method("stop_bgm_duck"):
			am.call("stop_bgm_duck")


func get_ducking_state() -> Dictionary:
	return {
		"duck_count": duck_count,
		"last_duck_amount_db": last_duck_amount_db,
		"is_ducking": is_ducking,
	}


func flash_screen_edge(color: Color = Color(1.0, 0.45, 0.3, 0.65), duration: float = 0.3) -> void:
	if not is_inside_tree():
		return
	if _edge_flash_tween != null and _edge_flash_tween.is_valid():
		_edge_flash_tween.kill()
		_edge_flash_tween = null
	if _edge_flash_panel == null or not is_instance_valid(_edge_flash_panel):
		_edge_flash_panel = Panel.new()
		_edge_flash_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0, 0, 0, 0)
		sb.set_border_width_all(5)
		sb.set_content_margin_all(0)
		_edge_flash_panel.add_theme_stylebox_override("panel", sb)
		add_child(_edge_flash_panel)
		_edge_flash_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel_sb := _edge_flash_panel.get_theme_stylebox("panel") as StyleBoxFlat
	if panel_sb != null:
		panel_sb.border_color = color
	_edge_flash_panel.visible = true
	_edge_flash_panel.modulate = Color.WHITE
	_edge_flash_tween = create_tween()
	_edge_flash_tween.tween_property(_edge_flash_panel, "modulate:a", 0.0, maxf(0.08, duration))
	_edge_flash_tween.tween_callback(func() -> void:
		if _edge_flash_panel != null and is_instance_valid(_edge_flash_panel):
			_edge_flash_panel.visible = false
	)


func on_s_craft_burst() -> void:
	duck_bgm(0.45, 12.0)
	flash_screen_edge(Color(0.82, 0.62, 1.0, 0.65), 0.4)


## ---------- P1 T-18: hitstop / micro-shake / floating text / INTERRUPT! ----------

func on_combat_event(ev: Dictionary) -> void:
	last_fx_event = ev
	var ev_type := StringName(str(ev.get("type", "")))
	match ev_type:
		&"displaced":
			# V4-12: remember wall / unit collisions so the follow-up collision damage
			# floats in the dedicated wall colour + offset instead of plain damage red.
			var report: Dictionary = ev.get("report", {})
			if bool(report.get("hit_wall", false)) or StringName(str(report.get("collided_with", ""))) != &"":
				_wall_pending[StringName(str(ev.get("target_id", "")))] = true
		&"damage":
			damage_fx_count += 1
			var dmg_uid := StringName(str(ev.get("unit_id", "")))
			var dmg_cell: Vector2i = ev.get("fx_cell", Vector2i(-1, -1))
			var kind: StringName = &"damage"
			var dmg_text := "-%d" % int(ev.get("amount", 0))
			if _wall_pending.has(dmg_uid):
				_wall_pending.erase(dmg_uid)
				kind = &"wall"
				dmg_text = "撞墙 %s" % dmg_text
			trigger_hitstop(0.06, 3.0)
			flash_target_cell(dmg_cell)
			var style: Dictionary = FLOAT_KINDS[kind]
			spawn_float_text(dmg_cell, dmg_text, style["color"], int(style["size"]), kind)
			if bool(ev.get("back_attack", false)):
				back_attack_fx_count += 1
				var back_style: Dictionary = FLOAT_KINDS[&"back"]
				spawn_float_text(dmg_cell, "背击!", back_style["color"], int(back_style["size"]), &"back")
			if bool(ev.get("crit", false)):
				crit_fx_count += 1
				duck_bgm(0.4, 11.0)
				var crit_style: Dictionary = FLOAT_KINDS[&"crit"]
				spawn_float_text(dmg_cell, "CRIT!", crit_style["color"], int(crit_style["size"]), &"crit")
		&"cast_interrupted":
			interrupt_fx_count += 1
			var int_cell: Vector2i = ev.get("fx_cell", Vector2i(-1, -1))
			trigger_hitstop(0.1, 6.0)
			flash_target_cell(int_cell)
			flash_screen_edge(Color(1.0, 0.42, 0.32, 0.6), 0.32)
			var int_style: Dictionary = FLOAT_KINDS[&"interrupt"]
			spawn_float_text(int_cell, "INTERRUPT!", int_style["color"], int(int_style["size"]), &"interrupt")
			spawn_banner("INTERRUPT!")


## V3-04: lowest local Y that FX labels/banners may occupy without covering AT slots.
func at_safe_bottom_local() -> float:
	var fx_top := get_global_rect().position.y
	var bottom := 0.0
	var bar := _at_bar()
	if bar != null and is_instance_valid(bar):
		bottom = maxf(bottom, bar.get_global_rect().end.y - fx_top)
	var label := _preview_label()
	if label != null and is_instance_valid(label):
		bottom = maxf(bottom, label.get_global_rect().end.y - fx_top)
	return bottom + 4.0


static func lane_offset_for(lane: int) -> Vector2:
	var l := maxi(0, lane)
	var slot := l % FLOAT_STAGGER.size()
	var row := l / FLOAT_STAGGER.size()
	var fan_x := float((l * 2) % 5 - 2) * 6.0
	return FLOAT_STAGGER[slot] + Vector2(fan_x, -16.0 * float(row))


func spawn_float_text(cell: Vector2i, text: String, color: Color, font_size: int, kind: StringName = &"damage") -> void:
	if cell.x < 0 or not is_inside_tree():
		return
	var view: Button = _cell_views().get(cell)
	if view == null:
		return
	if not FLOAT_KINDS.has(kind):
		kind = &"damage"
	last_float_kind = kind
	float_kind_counts[kind] = int(float_kind_counts.get(kind, 0)) + 1
	var kind_style: Dictionary = FLOAT_KINDS[kind]
	var label := Label.new()
	label.text = text
	label.set_meta("float_kind", kind)
	label.set_meta("float_cell", cell)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", kind_style.get("outline", Color(0.0, 0.0, 0.0, 0.92)))
	label.add_theme_constant_override("outline_size", int(kind_style.get("outline_size", 4)))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(label)
	var label_size := label.get_minimum_size()
	label.size = label_size
	# Convert global rect center into FxLayer-local coordinates so float text
	# always lands on the struck tile regardless of panel margins, clamped below AT.
	var cell_origin := view.get_global_rect().position - get_global_rect().position
	# V4-12: per-kind base offset + per-cell lane so simultaneous texts (damage /
	# wall / INTERRUPT! / supply status) never stack on the same spot.
	var lane := 0
	for child in get_children():
		if child is Label and child.has_meta("float_cell") and child.get_meta("float_cell") == cell:
			lane += 1
	var stagger: Vector2 = kind_style["offset"] + lane_offset_for(lane)
	var safe_bottom := at_safe_bottom_local()
	var start := cell_origin + Vector2(28.0 + stagger.x - label_size.x * 0.5, 4.0 + stagger.y)
	start.x = clampf(start.x, 4.0, maxf(4.0, size.x - label_size.x - 4.0))
	start.y = clampf(start.y, safe_bottom, maxf(safe_bottom, size.y - label_size.y - 4.0))
	var others: Array[Control] = []
	for child in get_children():
		if child is Label and child.has_meta("float_kind") and child != label:
			others.append(child as Control)
	for pass_i in range(10):
		var moved := false
		for other in others:
			if not is_instance_valid(other):
				continue
			var a := Rect2(start - Vector2(2, 1), label_size + Vector2(4, 2))
			var b := Rect2(other.position, other.size)
			if a.intersects(b):
				var dir := (a.get_center() - b.get_center())
				if dir.length_squared() < 1.0:
					dir = Vector2(1.0 if (lane + pass_i) % 2 == 0 else -1.0, -0.5)
				dir = dir.normalized()
				start += dir * 18.0
				start.x = clampf(start.x, 4.0, maxf(4.0, size.x - label_size.x - 4.0))
				start.y = clampf(start.y, safe_bottom, maxf(safe_bottom, size.y - label_size.y - 4.0))
				moved = true
		if not moved:
			break
	label.position = start
	label.set_meta("float_lane", lane)
	label.set_meta("float_lane_offset", stagger)
	float_lane_last_offset = stagger
	last_float_lane = lane
	float_text_spawn_count += 1
	last_float_text_cell = cell
	var end_pos := start - Vector2(0.0, minf(30.0, maxf(4.0, start.y - safe_bottom)))
	end_pos.y = maxf(safe_bottom, end_pos.y)
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(label, "position", end_pos, 0.65).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(label, "modulate:a", 0.0, 0.65).set_delay(0.2)
	var label_ref: WeakRef = weakref(label)
	tween.chain().tween_callback(func() -> void:
		var target: Node = label_ref.get_ref() as Node
		if target != null and is_instance_valid(target):
			target.queue_free()
	)
	if hitstop_batch_running:
		# Freeze float animation during hitstop so it bursts together with shake.
		tween.pause()
		paused_fx_tweens.append(tween)


func spawn_banner(text: String) -> void:
	if not is_inside_tree():
		return
	var banner := Label.new()
	banner.text = text
	banner.add_theme_font_size_override("font_size", 28)
	banner.add_theme_color_override("font_color", Color(1.0, 0.72, 0.2))
	banner.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	banner.add_theme_constant_override("outline_size", 4)
	banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	banner.offset_left = -150.0
	banner.offset_right = 150.0
	# Anchor over the middle of the tactical grid (well below the AT bar at y~87..148)
	# so the banner never covers AT slots or the preview line.
	var fx_top := get_global_rect().position.y
	var grid_center_y := fx_top + 200.0
	var views := _cell_views()
	if views.has(Vector2i(0, 1)) and views.has(Vector2i(0, 2)):
		var r1: Rect2 = (views[Vector2i(0, 1)] as Control).get_global_rect()
		var r2: Rect2 = (views[Vector2i(0, 2)] as Control).get_global_rect()
		grid_center_y = (r1.get_center().y + r2.get_center().y) * 0.5 - fx_top
	var banner_top := maxf(at_safe_bottom_local(), grid_center_y - 18.0)
	banner.offset_top = banner_top
	banner.offset_bottom = banner_top + 36.0
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(banner)
	var tween := create_tween()
	tween.tween_property(banner, "modulate:a", 0.0, 0.85).set_delay(0.25)
	var banner_ref: WeakRef = weakref(banner)
	tween.chain().tween_callback(func() -> void:
		var target: Node = banner_ref.get_ref() as Node
		if target != null and is_instance_valid(target):
			target.queue_free()
	)
	if hitstop_batch_running:
		tween.pause()
		paused_fx_tweens.append(tween)


func flash_target_cell(cell: Vector2i) -> void:
	var views := _cell_views()
	if cell.x < 0 or not views.has(cell):
		return
	var view: Button = views[cell]
	if not is_instance_valid(view):
		return
	if flash_overlays.has(cell) and is_instance_valid(flash_overlays[cell]):
		return
	# V3-04: unit-local flash rect (not full-cell, never near AT bar) and does not
	# fight UnitView tint (owned by _refresh_ui / apply_preview).
	var overlay := ColorRect.new()
	overlay.color = Color(1.0, 1.0, 1.0, 0.42)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	view.add_child(overlay)
	var px := view.get("pixel_stage") as PixelUnitSprite
	if px != null and px.has_unit_sprite():
		overlay.position = px.position + px.get_sprite_rect_local().position
		overlay.size = px.get_sprite_rect_local().size
	else:
		overlay.position = Vector2(6.0, 8.0)
		overlay.size = Vector2(maxf(16.0, view.size.x - 12.0), maxf(16.0, view.size.y - 16.0))
	flash_overlays[cell] = overlay


func restore_flash_cells() -> void:
	for cell in flash_overlays.keys():
		var overlay: ColorRect = flash_overlays[cell]
		if overlay != null and is_instance_valid(overlay):
			overlay.queue_free()
	flash_overlays.clear()


## Hitstop: hold visual FX (float tweens paused + target flash held) for `duration`,
## then release queued tweens and micro-shake together in one batch.
func trigger_hitstop(duration: float, amplitude: float) -> void:
	hitstop_count += 1
	shake_count += 1
	last_hitstop_duration = duration
	if amplitude >= 5.0 or duration >= 0.09:
		duck_bgm(0.35, 10.0)
	if not is_inside_tree():
		return
	hitstop_pending_duration = maxf(hitstop_pending_duration, duration)
	hitstop_pending_amplitude = maxf(hitstop_pending_amplitude, amplitude)
	if hitstop_batch_running:
		return
	hitstop_batch_running = true
	hitstop_active = true
	run_hitstop_batch()


func run_hitstop_batch() -> void:
	var wait_sec := maxf(0.01, hitstop_pending_duration)
	hitstop_pending_duration = 0.0
	await get_tree().create_timer(wait_sec).timeout
	if not is_inside_tree():
		return
	hitstop_active = false
	hitstop_batch_running = false
	var amp := maxf(hitstop_pending_amplitude, 0.0)
	hitstop_pending_amplitude = 0.0
	for tw in paused_fx_tweens:
		if tw != null and tw.is_valid():
			tw.play()
	paused_fx_tweens.clear()
	restore_flash_cells()
	start_shake(amp if amp > 0.0 else 3.0)


func start_shake(amplitude: float) -> void:
	if not is_inside_tree():
		return
	if shake_running and shake_tween != null and shake_tween.is_valid():
		shake_tween.kill()
		_set_host_position(shake_origin)
	if not shake_running:
		shake_origin = _host_position()
	shake_running = true
	var origin := shake_origin
	shake_tween = create_tween()
	shake_tween.tween_property(_host, "position", origin + Vector2(amplitude, -amplitude * 0.4), 0.05)
	shake_tween.tween_property(_host, "position", origin + Vector2(-amplitude * 0.8, amplitude * 0.3), 0.05)
	shake_tween.tween_property(_host, "position", origin, 0.06)
	shake_tween.tween_callback(Callable(self, "on_shake_finished"))


func on_shake_finished() -> void:
	_set_host_position(shake_origin)
	shake_running = false


func run_hitstop_shake(duration: float, amplitude: float) -> void:
	# Kept for compatibility: delegates to the batch hitstop scheduler.
	trigger_hitstop(duration, amplitude)
