class_name DungeonStage
extends Control

## V4-37 (dungeon forest scroll): clipped, layered side-scrolling exploration stage.
## Presentation only — reads roster / route nodes / current node and renders a
## seamless multi-layer scroll of forest / ruins / cave / swamp plates, a
## continuing ground strip, standing party sprites with foot dust and the forward
## encounter silhouette. Directional input (←/→ and A/D) moves the *presentation*
## scroll only: it never touches the session node, day, supplies or route graph.
## `DungeonMap` owns every business transition, listens to `encounter_reached` and
## calls `move_to_waypoint()` once it has committed one.

## The only business signal this stage emits: the forward hostile encounter point
## was reached by presentation scrolling.
signal encounter_reached(node_index: int)
## V4-52: emitted once when the party walks up to a明牌斥候/路边伏击 node's
## scout tripwire (SCOUT_STOP_DISTANCE before the anchor). The stage halts and
## waits for the map to pick 先手接触 or 绕草丛避战 via release_scout_hold().
signal scout_detected(node_index: int, hint: String)

## --- art hooks (existing dungeon art only; every load fails soft) ---
const BG_DIR: String = "res://assets/dungeon/backgrounds/"
const ENEMY_DIR: String = "res://assets/battle/enemies/"
const FRAME_RECT: Rect2 = Rect2(0, 0, 64, 64)
const DEFAULT_BG_KEY: String = "bg_forest_1"
## V4-39: the far layer uses the dedicated 3:1 parallax plate (zero vertical
## stretch on the ~3:1 stage), falling back to the old 4:1 forest board.
const FAR_PLATE_KEY: String = "par_far_1"
## V4-39: foreground occlusion layer (fastest parallax, alpha-keyed silhouette).
const FRONT_PLATE_KEY: String = "par_front_1"
## V4-39: hand-painted ground strip; ground_strip_texture() prefers it and
## falls back to the procedural strip when the file is missing.
const GROUND_PLATE_KEY: String = "par_ground_1"
## Kind -> plate used when a route node carries no explicit bg_key (seed 0 keeps
## the bare RouteTemplates nodes, whose scenery key is empty).
const KIND_BG_KEYS: Dictionary = {
	&"town": "bg_crossroad", &"battle": "bg_forest_1", &"crossroad": "bg_crossroad",
	&"camp": "bg_forest_2", &"treasure": "bg_ruins_1", &"shrine": "bg_ruins_2",
	&"boss": "bg_cave", &"exit": "bg_forest_4",
}
## Fixed biome loop mixed into every route strip so the scroll always carries
## forest + ruins + cave + swamp plates, whatever the current route looks like.
const BIOME_CYCLE: Array[String] = [
	"bg_forest_1", "bg_forest_3", "bg_ruins_1", "bg_swamp_1", "bg_forest_2",
	"bg_cave", "bg_cave_2", "bg_ruins_2", "bg_crossroad", "bg_forest_4",
]
const HOSTILE_KINDS: Array[StringName] = [&"battle", &"boss"]
const ENEMY_FILES: Dictionary = {
	&"battle": "goblin.png",
	&"boss": "boss_warden.png",
}
## V4-38: every encounter archetype paints its own enemy sheet; the skirmisher
## has no bespoke art yet and shares the baseline goblin frame.
const ARCHETYPE_FILES: Dictionary = {
	"shield": "goblin_shield.png",
	"ranged": "goblin_slinger.png",
	"caster": "goblin_warlock.png",
	"bruiser": "goblin_brute.png",
	"skirmisher": "goblin.png",
}
const MINION_FILES: Array[String] = ["goblin_slinger.png", "goblin_shield.png"]

## --- scroll geometry (world pixels) ---
const MIN_VIEW_SIZE: Vector2 = Vector2(64.0, 64.0)
## World distance between two route node anchors; the camera converges on them.
## V4-47: doubled the walkable area. NODE_SPACING doubles the inter-node world
## stretch (and the total map length); WALK_RANGE doubles the free-roam window
## around each camera rest. Encounter triggering is measured from the camera
## rest (ENCOUNTER_TRIGGER_DISTANCE) so battle pacing is unchanged.
const NODE_SPACING: float = 840.0
const WORLD_MARGIN: float = 520.0
## Presentation scroll travelled by one ←/→ (A/D) press, and how far the party
## may walk away from the node anchor before the stage clamps it.
const WALK_STEP: float = 40.0
const WALK_RANGE: float = 440.0
## Forward distance from the node anchor that marks the hostile encounter point,
## plus the distance at which the enemy silhouettes start to glow.
const ENCOUNTER_TRIGGER_DISTANCE: float = 200.0
const ENCOUNTER_HIGHLIGHT_RANGE: float = 120.0
## V4-52: forest scout/tripwire stop distance — lighter and earlier than the
## fixed ambush trigger so the party can choose first contact or a grass bypass.
const SCOUT_STOP_DISTANCE: float = 120.0
const SCROLL_SPEED: float = 240.0
const SCROLL_SETTLE_SPEED: float = 520.0
const WALK_HOLD: float = 0.18
const PARTY_LANE_RATIO: float = 0.28
const PARTY_DRIFT: float = 0.22
## V4-48: at the world ends the camera pins but the party keeps walking across
## the screen (edge drift) instead of stopping at an invisible wall mid-lane.
## This margin keeps the first/last sprite fully on-screen while edge walking.
const EDGE_SCREEN_MARGIN: float = 24.0
## V4-48: auto map-change curtain — fade out, jump the scroll behind the veil,
## fade back in. Replaces the whole on-screen NODE_SPACING glide.
const TRANSITION_FADE_OUT: float = 0.28
const TRANSITION_FADE_IN: float = 0.34
## V4-49: how long the curtain may sit undriven before the watchdog finishes it.
const CURTAIN_STALL_LIMIT: float = 0.3

## --- layer composition: five depth bands (V4-54) ---
## V4-54: five planes instead of four. The far fog forest barely moves (0.18), the
## mid giant trees / lamp posts hold the 0.50 plane, the new blend band of ferns,
## vines, roots and rubble rides 0.75 just in front of them, the road is
## camera-true at 1.0 and the low foreground thicket rushes past at 1.30. A
## monotone ladder (far < mid < blend < ground < front) is what reads as depth.
const FAR_PARALLAX: float = 0.18
const MID_PARALLAX: float = 0.50
const BLEND_PARALLAX: float = 0.75
const GROUND_PARALLAX: float = 1.0
## V4-39: foreground occlusion scrolls faster than the camera (rushes past).
const FRONT_PARALLAX: float = 1.30
## V4-53: one horizon for every plate. `PLATE_ROOT_RATIO` is the fractional
## height of a 3:1 parallax plate where its tree roots / road verge sit; scaling
## each plate so that line lands on `_horizon_y()` (which is also the ground
## band's top edge) keeps the far wall, the mid wall and the foreground roots on
## one ground plane instead of painting a second horizon at the frame bottom.
const PLATE_ROOT_RATIO: float = 0.88
const HORIZON_MIN_RATIO: float = 0.45
## V4-53: fog band straddling the horizon. It rides the ground rig (rate 1.0),
## so the树根/地面 junction stays locked to the camera and the horizontal shear
## against the slower mid plates is masked by a gradient instead of a hard cut.
const SEAM_MIST_HEIGHT_RATIO: float = 0.15
const SEAM_MIST_ABOVE: float = 0.45
const SEAM_MIST_ALPHA: float = 0.72
## V4-53: the retired dungeon vignette art now closes the four stage edges.
const EDGE_VIGNETTE_PATH: String = "res://assets/dungeon/lighting/darkness_vignette.png"
const EDGE_VIGNETTE_ALPHA: float = 0.62
## V4-53: enemy silhouettes join the same foot-line family as the party. The
## 64x64 enemy frame keeps its feet at 54/64 of the frame height, so the rect is
## lifted by that ratio instead of sitting bottom-aligned (which floated them).
const ENEMY_FOOT_RATIO: float = 0.84375
const ENEMY_BASELINE_LIFT: float = 0.050
## --- V4-54 five-layer depth ---
## Layer 3: the blend band straddles the horizon (62% of it above the line) and
## carries ferns / vines / roots / rubble, so the mid plate's root line never
## meets the road verge as a straight cut.
const BLEND_BAND_HEIGHT_RATIO: float = 0.24
const BLEND_BAND_ABOVE: float = 0.62
const BLEND_BAND_MIN_HEIGHT: float = 40.0
const BLEND_TINT: Color = Color(0.88, 0.96, 0.92, 1.0)
## Layer 2 base: root fans + moss + rubble hugging the mid trees' roots.
const MID_ROOT_HEIGHT_RATIO: float = 0.18
const MID_ROOT_MIN_HEIGHT: float = 34.0
const MID_ROOT_ALPHA: float = 0.88
## Layer 2 base haze: the 48-64px cool gradient that ties the trees into the road.
const MID_FOG_HEIGHT_RATIO: float = 0.14
const MID_FOG_MIN_HEIGHT: float = 48.0
const MID_FOG_MAX_HEIGHT: float = 64.0
const MID_FOG_ALPHA: float = 0.55
## Layer 5: low dark thicket along the frame bottom, hiding the road's lowest edge.
const FRONT_FRINGE_HEIGHT_RATIO: float = 0.16
const FRONT_FRINGE_MIN_HEIGHT: float = 28.0
const FRONT_FRINGE_ALPHA: float = 0.92
## The road verge is carved with a periodic (tile-safe) profile, so its top edge
## undulates instead of reading as one straight horizontal cut.
const GROUND_VERGE_BASE: float = 6.0
const GROUND_VERGE_AMPLITUDE: float = 12.0
const GROUND_VERGE_FREQS: Array[int] = [1, 3, 7, 11]
const GROUND_VERGE_PHASES: Array[float] = [0.42, 1.18, 2.73, 4.05]
const GROUND_VERGE_AMPS: Array[float] = [5.0, 3.2, 2.4, 1.4]
const GROUND_VERGE_SOFT: float = 3.0
## Far rows of the baked road plate cool down and lose contrast, near rows keep it.
const GROUND_FAR_DARKEN: float = 0.82

const FAR_TINT: Color = Color(0.13, 0.21, 0.26, 1.0)
const MID_TINT: Color = Color(0.74, 0.80, 0.86, 1.0)
const GROUND_TINT: Color = Color(1.0, 1.0, 1.0, 1.0)
const FRONT_TINT: Color = Color(1.0, 1.0, 1.0, 1.0)
const BACKDROP_TINT: Color = Color(0.20, 0.30, 0.34, 1.0)
const MIST_ALPHA: float = 0.12

## --- encounter cue ---
const SILHOUETTE_ON: Color = Color(0.14, 0.20, 0.24, 0.92)
const SILHOUETTE_HIGHLIGHT: Color = Color(0.95, 0.62, 0.22, 1.0)
const SILHOUETTE_FOG: Color = Color(0.20, 0.24, 0.30, 0.34)
const HINT_COLOR: Color = Color("#D9A441")
const BADGE_BG: Color = Color("#13222A")
const BADGE_BORDER: Color = Color("#D9A441")

## --- party standing sprites ---
const SPRITE_SCALE: float = 2.0
const SPRITE_PITCH: float = 84.0
## V4-54: feet sit just below the middle of the ground band (GROUND_FOOT_SINK of
## the band depth), which leaves a longer stretch of near road in front of them.
const PARTY_BASELINE_RATIO: float = 0.80
## V4-45: depth of the foot line inside the ground band (0 = band top edge,
## 1 = stage bottom).
## V4-54: 0.52 puts the feet slightly BELOW the middle of the band, so the party
## stands deeper in the road and more near road reads in front of them (0.42 kept
## them above the middle and flattened the depth).
const GROUND_FOOT_SINK: float = 0.52
## V4-54: the foot anchor sinks 3px into the dirt, so the contact shadow overlaps
## the road instead of the sprite hovering above it.
const FOOT_CONTACT_SINK: float = 3.0
const RUN_STATE: StringName = &"run"
const IDLE_STATE: StringName = &"idle"

## --- foot dust ---
const DUST_POOL: int = 16
const DUST_LIFETIME: float = 0.38
const DUST_INTERVAL: float = 0.06
const DUST_SIZE: Vector2 = Vector2(14.0, 10.0)
const DUST_COLOR: Color = Color(0.68, 0.62, 0.50, 0.55)

## Any tile whose `world_slot` still equals this sentinel has never been drawn.
const SLOT_SENTINEL: int = -2147483648

var _roster: Array = []
var _nodes: Array[Dictionary] = []
var _encounter_text: String = ""
var _strip_keys: Array[String] = []
var _waypoint_index: int = -1
var _party_facing: int = 1
var _party_state: StringName = IDLE_STATE
var _scroll_x: float = 0.0
var _target_scroll_x: float = 0.0
var _animating: bool = false
var _walk_hold: float = 0.0
var _encounter_hostile: bool = false
var _encounter_latched: bool = false
## V4-52:明牌斥候 stop state — latched once the party reaches the scout
## tripwire; hold stays true until the map answers with a choice.
var _scout_hold: bool = false
var _scout_latched: bool = false
var _scout_consumed: Dictionary = {}
var _scout_supplies: int = -1
var _scout_hint: String = ""
var _scout_marker: PanelContainer = null
var _scout_marker_label: Label = null
var _held_dirs: Dictionary = {}
## V4-48: screen-space walk offset past a pinned world bound (px). 0 while the
## camera moves freely; grows only when the scroll is clamped at scroll 0 or
## the world maximum, and unwinds before the camera moves again.
var _edge_drift: float = 0.0
## V4-48: auto map-change curtain state (0 = idle, 1 = fading out, 2 = fading in).
var _transitioning: bool = false
var _transition_phase: int = 0
var _transition_timer: float = 0.0
var _transition_target: int = -1
var _fade_alpha: float = 0.0
## V4-49: seconds the curtain has sat past its timer with nothing advancing it.
var _curtain_stall: float = 0.0

var _base_backdrop: TextureRect = null
var _rig_nodes: Dictionary = {}
var _mist_overlay: TextureRect = null
## V4-53: gradient band + edge vignette that close the parallax seams.
var _seam_mist: Sprite2D = null
var _edge_vignette: TextureRect = null
## V4-54: band sprites (short scrolling fringes) kept out of the plate tile pools.
var _mid_root_band: Array = []
var _mid_fog_band: Array = []
var _front_fringe: Array = []
var _fade_overlay: ColorRect = null
var _party_rig: Control = null
var _foot_dust: Control = null
var _encounter_layer: Control = null
var _encounter_mist: TextureRect = null
var _encounter_group: Control = null
var _encounter_silhouette: TextureRect = null
var _encounter_minion_left: TextureRect = null
var _encounter_minion_right: TextureRect = null
var _encounter_badge: PanelContainer = null
var _encounter_hint: Label = null
var _party_sprites: Array[PixelUnitSprite] = []
var _plate_cache: Dictionary = {}
var _enemy_cache: Dictionary = {}
var _dust_particles: Array[TextureRect] = []
var _dust_life: PackedFloat32Array = PackedFloat32Array()
var _dust_velocity: Array[Vector2] = []
var _dust_time: float = 0.0
var _dust_time_reported: bool = false
var _dust_cursor: int = 0
var _dust_rng: RandomNumberGenerator = RandomNumberGenerator.new()

static var _ground_strip_cache: Texture2D = null
static var _dust_texture_cache: Texture2D = null
static var _mist_texture_cache: Texture2D = null
static var _seam_mist_texture_cache: Texture2D = null
static var _edge_vignette_cache: Texture2D = null
static var _encounter_mist_texture_cache: Texture2D = null
static var _fog_texture_cache: Texture2D = null
static var _blend_strip_cache: Texture2D = null
static var _mid_root_cache: Texture2D = null
static var _mid_fog_cache: Texture2D = null
static var _front_fringe_cache: Texture2D = null


func _ready() -> void:
	_build_skeleton()
	_dust_rng.seed = 0x44554455
	_apply_presentation()


func _process(delta: float) -> void:
	if _animating:
		advance_scroll(delta)
		_curtain_watchdog(delta)
		return
	if is_visible_in_tree() and not _held_dirs.is_empty() and not _transitioning:
		var net := _net_held_direction()
		if net != 0:
			advance_directional_scroll(net, delta)
	advance_transition(delta)
	_curtain_watchdog(delta)
	_tick_effects(delta)


## V4-49: the curtain swallows every walk input while it is up, so it must never
## stay stuck. `advance_transition()` either finishes or keeps a positive timer;
## a timer parked well below zero means nothing is driving it any more (for
## example the `_animating` early return above kept stealing the frame).
func _curtain_watchdog(delta: float) -> void:
	if not _transitioning or _transition_phase == 0:
		_curtain_stall = 0.0
		return
	if _transition_timer < -0.05:
		_curtain_stall += delta
		if _curtain_stall > CURTAIN_STALL_LIMIT:
			print("[march] curtain watchdog: force finish (waypoint=%d phase=%d)" % [_waypoint_index, _transition_phase])
			_finish_transition()
	else:
		_curtain_stall = 0.0


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_RESIZED:
			if _party_rig == null or not is_instance_valid(_party_rig):
				return
			_apply_presentation()
		NOTIFICATION_VISIBILITY_CHANGED:
			if _rig_nodes.is_empty():
				return
			if not is_visible_in_tree():
				_release_held_dirs()
			_apply_presentation()
		NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_FOCUS_OUT:
			if _rig_nodes.is_empty():
				return
			_release_held_dirs()


## ---------- public interface ----------


## Bind the stage to a freshly entered exploration state; snaps to `current_node`.
func setup(roster: Array, nodes: Array[Dictionary], current_node: int, encounter_text: String) -> void:
	_bind_state(roster, nodes, current_node, encounter_text)


## Re-anchor from session state after a route change, battle return or splice.
## The party always re-enters facing right so setup/refresh stay consistent.
func refresh_stage(roster: Array, nodes: Array[Dictionary], current_node: int, encounter_text: String) -> void:
	_bind_state(roster, nodes, current_node, encounter_text)


## Update the forward cue without touching the scroll, waypoint or anchor.
func set_encounter_text(text: String) -> void:
	_encounter_text = text
	_refresh_encounter()


## V4-52: the map feeds the current supplies count (for the Mingyue / low-food
## hint), the node ids already bypassed or cleared this run (their scout stops
## never fire again) and the hint line for the next scout node.
func set_scout_context(supplies: int, consumed_ids: Array, hint_text: String = "") -> void:
	_scout_supplies = supplies
	_scout_consumed.clear()
	for raw_id in consumed_ids:
		_scout_consumed[str(raw_id)] = true
	_scout_hint = hint_text
	if _scout_hold and not _next_node_is_scout():
		_scout_hold = false
	_refresh_encounter()


## V4-52: the map answered the scout stop (first contact or grass bypass);
## the next committed march step owns the scroll again.
func release_scout_hold() -> void:
	_scout_hold = false
	_release_held_dirs()
	_refresh_encounter()


func is_scout_hold() -> bool:
	return _scout_hold


## Animate the scroll onto the node anchor after the business step committed.
## Never swaps whole background plates: the current scroll stays exactly where the
## party stood and only the target moves, so the layers glide over the whole
## `NODE_SPACING` instead of teleporting into the new walk window.
## While `animating` the scroll slides off the old position and may sit outside the
## new anchor's `[scroll_min, scroll_max]` band until it lands; do not call
## `step_direction`/`advance_directional_scroll` from outside during the glide
## (they cancel it and clamp at once) — feed direction input through the stage.
func move_to_waypoint(index: int, immediate: bool = false) -> void:
	_build_skeleton()
	_waypoint_index = clampi(index, 0, maxi(0, _nodes.size() - 1))
	_encounter_latched = false
	_scout_latched = false
	_scout_hold = false
	_edge_drift = 0.0
	_refresh_encounter()
	_target_scroll_x = clampf(_camera_rest(), _scroll_min(), _scroll_max())
	_walk_hold = WALK_HOLD
	_set_party_state(RUN_STATE, _party_state != RUN_STATE)
	if immediate or not is_inside_tree():
		_scroll_x = _target_scroll_x
		_animating = false
	else:
		_animating = true
	_apply_presentation()


## Deterministic stepper for the waypoint animation (also driven by `_process`).
## The settle itself never emits `encounter_reached`: it converges onto the node
## anchor, which sits below the encounter trigger distance by construction.
func advance_scroll(delta: float) -> void:
	if delta <= 0.0:
		return
	if _animating:
		var before := _scroll_x
		var step := SCROLL_SETTLE_SPEED * delta
		var gap := _target_scroll_x - _scroll_x
		if absf(gap) <= step:
			_scroll_x = _target_scroll_x
			_animating = false
			_walk_hold = 0.0
			_set_party_state(IDLE_STATE, _party_state != IDLE_STATE)
		else:
			_scroll_x += signf(gap) * step
		_report_walk_time(absf(_scroll_x - before) / SCROLL_SETTLE_SPEED)
		_update_encounter_latch(0, _scroll_x - before)
		_apply_presentation()
	_tick_effects(delta)


## Presentation-only directional step (-1 left, +1 right). Returns false for 0.
func step_direction(direction: int) -> bool:
	if direction == 0:
		return false
	if _transitioning:
		# V4-48: the curtain owns the scroll until it clears (same contract as
		# the waypoint glide) — consume the step without walking.
		return true
	_animating = false
	_party_facing = 1 if direction > 0 else -1
	_apply_party_facing()
	var before := _scroll_x
	var walked := _consume_walk(direction, WALK_STEP)
	var moved := _scroll_x - before
	_walk_hold = WALK_HOLD
	_set_party_state(RUN_STATE, _party_state != RUN_STATE)
	_report_walk_time(walked / SCROLL_SPEED)
	_update_encounter_latch(signi(direction), moved)
	_apply_presentation()
	return true


## Held-key continuous scroll: same facing / walk state / dust / encounter rules
## as `step_direction`, with speed-proportional displacement.
func advance_directional_scroll(direction: int, delta: float) -> bool:
	if direction == 0:
		return false
	if _transitioning:
		return true
	var dir := 1 if direction > 0 else -1
	_animating = false
	_party_facing = dir
	_apply_party_facing()
	var before := _scroll_x
	var walked := _consume_walk(dir, SCROLL_SPEED * maxf(0.0, delta))
	var moved := _scroll_x - before
	_walk_hold = WALK_HOLD
	_set_party_state(RUN_STATE, _party_state != RUN_STATE)
	_report_walk_time(walked / SCROLL_SPEED)
	_update_encounter_latch(dir, moved)
	_apply_presentation()
	return true


## ---------- V4-48 walk displacement + world-edge drift ----------


## Shared displacement for presses and held-key scrolling. The scroll obeys the
## walk-window bounds; when a step is pinned at a WORLD end (scroll 0 or the
## world maximum) the leftover distance turns into screen-space edge drift, so
## the party keeps walking across the screen instead of hitting an invisible
## wall. Walking back unwinds the edge drift before the camera moves again.
## Mid-map soft bounds (encounter windows) still stop hard. Returns the walked
## distance (unwound drift + scroll movement + leftover) for walk-time stats.
func _consume_walk(direction: int, distance: float) -> float:
	var dir := 1 if direction > 0 else -1
	var walked := 0.0
	var remaining := maxf(0.0, distance)
	if _edge_drift != 0.0 and float(dir) * _edge_drift < 0.0:
		# Walking back from an edge: rewind the on-screen offset first.
		var unwind := minf(absf(_edge_drift), remaining)
		_edge_drift += float(dir) * unwind
		walked += unwind
		remaining -= unwind
	if remaining <= 0.0:
		return walked
	var before := _scroll_x
	var desired := _scroll_x + float(dir) * remaining
	_scroll_x = clampf(desired, _scroll_min(), _scroll_max())
	walked += absf(_scroll_x - before)
	var leftover := desired - _scroll_x
	if absf(leftover) > 0.001 and _pinned_at_world_edge(dir):
		_edge_drift += leftover
		walked += absf(leftover)
		_clamp_edge_drift()
	return walked


## True when `direction` pushes past an actual world end (not a mid-map soft
## bound): the left world edge pins at scroll 0, the right one at the maximum.
func _pinned_at_world_edge(direction: int) -> bool:
	if direction < 0:
		return _scroll_min() <= 0.001
	return _scroll_max() >= _world_scroll_max() - 0.001


## Keeps the edge drift inside the on-screen sprite span for the current drift.
func _clamp_edge_drift() -> void:
	var view := _view_size()
	var half_w := sprite_size().x * 0.5
	var span := float(maxi(0, _party_sprites.size() - 1)) * SPRITE_PITCH
	var lane := _party_lane()
	var drift := (_scroll_x - _camera_rest()) * PARTY_DRIFT
	var lo := half_w + EDGE_SCREEN_MARGIN - lane - drift
	var hi := view.x - half_w - EDGE_SCREEN_MARGIN - span - lane - drift
	_edge_drift = clampf(_edge_drift, lo, hi)


## ---------- V4-48 auto map-change curtain ----------


## Fade out -> jump the scroll onto the target anchor behind the black veil ->
## fade back in. Replaces the on-screen NODE_SPACING glide for committed march
## steps, so the doubled map change reads as a scene cut instead of a long run.
func transition_to_waypoint(index: int) -> void:
	_build_skeleton()
	if _transitioning:
		print("[march] curtain ignored: already transitioning (phase=%d)" % _transition_phase)
		return
	var target := clampi(index, 0, maxi(0, _nodes.size() - 1))
	if _nodes.is_empty() or target == _waypoint_index:
		move_to_waypoint(target, true)
		return
	_transitioning = true
	_transition_phase = 1
	_transition_timer = TRANSITION_FADE_OUT
	_transition_target = target
	_curtain_stall = 0.0
	_held_dirs.clear()
	_animating = false
	_set_fade_alpha(0.0)
	print("[march] curtain start: %d -> %d" % [_waypoint_index, target])


## Deterministic curtain driver (also fed by `_process`) so headless tests can
## step the fade without waiting on scene-tree frames.
func advance_transition(delta: float) -> void:
	if not _transitioning:
		return
	_transition_timer -= maxf(0.0, delta)
	if _transition_phase == 1:
		_set_fade_alpha(clampf(1.0 - _transition_timer / TRANSITION_FADE_OUT, 0.0, 1.0))
		if _transition_timer <= 0.0:
			move_to_waypoint(_transition_target, true)
			_set_party_state(IDLE_STATE, true)
			_walk_hold = 0.0
			_clear_dust()
			_transition_phase = 2
			_transition_timer = TRANSITION_FADE_IN
			_apply_presentation()
			print("[march] curtain jump: waypoint=%d" % _waypoint_index)
	else:
		_set_fade_alpha(clampf(_transition_timer / TRANSITION_FADE_IN, 0.0, 1.0))
		if _transition_timer <= 0.0:
			_finish_transition()
			print("[march] curtain done: waypoint=%d" % _waypoint_index)


func _finish_transition() -> void:
	_set_fade_alpha(0.0)
	_transition_phase = 0
	_transitioning = false
	_transition_target = -1
	_curtain_stall = 0.0


func _set_fade_alpha(alpha: float) -> void:
	_fade_alpha = clampf(alpha, 0.0, 1.0)
	if _fade_overlay != null and is_instance_valid(_fade_overlay):
		var color := _fade_overlay.color
		color.a = _fade_alpha
		_fade_overlay.color = color


func stage_state() -> Dictionary:
	var view := _view_size()
	var feet: Array[Vector2] = []
	for sprite in _party_sprites:
		if is_instance_valid(sprite):
			# PartyStageRig sits at (0,0) inside GroundScrollRig, so sprite-local
			# foot points already are stage-local coordinates.
			feet.append(sprite.position + sprite.get_foot_anchor())
	return {
		"scroll_x": _scroll_x,
		"scroll_min": _scroll_min(),
		"scroll_max": _scroll_max(),
		"scroll_rest": _camera_rest(),
		"target_scroll_x": _target_scroll_x,
		"animating": _animating,
		"waypoint_index": _waypoint_index,
		"party_facing": _party_facing,
		"party_count": _party_sprites.size(),
		"node_count": _nodes.size(),
		"next_node_index": _next_node_index(),
		"view_size": view,
		"layer_offsets": {
			"far": _layer_offset(&"far"),
			"mid": _layer_offset(&"mid"),
			"blend": _layer_offset(&"blend"),
			"ground": _layer_offset(&"ground"),
			"front": _layer_offset(&"front"),
		},
		"party_foot_positions": feet,
		"party_baseline_y": _party_baseline(view),
		# V4-53 seams/anchors contract.
		"horizon_y": _horizon_y(view),
		"ground_band_top_y": _tile_y(&"ground", view, _party_baseline(view)),
		"plate_root_ratio": PLATE_ROOT_RATIO,
		"parallax_rates": {
			"far": FAR_PARALLAX,
			"mid": MID_PARALLAX,
			"blend": BLEND_PARALLAX,
			"ground": GROUND_PARALLAX,
			"front": FRONT_PARALLAX,
		},
		"seam_mist_rect": _seam_mist_rect(view),
		"seam_mist_visible": _seam_mist != null and is_instance_valid(_seam_mist),
		"edge_vignette_visible": _edge_vignette != null and is_instance_valid(_edge_vignette),
		"enemy_foot_y": _enemy_baseline(view),
		# V4-54 five-layer depth contract.
		"blend_band_rect": _blend_band_rect(view),
		"mid_root_rect": _mid_root_rect(view),
		"mid_fog_rect": _mid_fog_rect(view),
		"front_fringe_rect": _front_fringe_rect(view),
		"foot_contact_sink": FOOT_CONTACT_SINK,
		"ground_verge_amplitude": GROUND_VERGE_AMPLITUDE,
		"sampling": {
			"far": _rig_sampling_name(&"far"),
			"mid": _rig_sampling_name(&"mid"),
			"blend": _rig_sampling_name(&"blend"),
			"ground": _rig_sampling_name(&"ground"),
			"front": _rig_sampling_name(&"front"),
		},
		"encounter_text": _encounter_text,
		"encounter_hostile": _has_hostile_ahead(),
		"encounter_highlight": _encounter_highlight(),
		"encounter_remaining": _encounter_remaining(),
		"dust_active": _dust_active(),
		"mid_bg_key": _mid_center_key(),
		"strip_keys": _strip_keys,
		"party_state": String(_party_state),
		"transitioning": _transitioning,
		"fade_alpha": _fade_alpha,
		"edge_drift": _edge_drift,
		"scout_marker_visible": _next_node_is_scout(),
		"scout_marker_text": _scout_marker_text() if _next_node_is_scout() else "",
		"scout_hold": _scout_hold,
		"scout_latched": _scout_latched,
		"scout_stop_distance": SCOUT_STOP_DISTANCE,
		"scout_hint": _scout_hint_text(),
	}


## ---------- keyboard input (presentation only) ----------


func _input(event: InputEvent) -> void:
	if not _can_accept_input():
		return
	if not _handle_direction_event(event):
		return
	var viewport := get_viewport()
	if viewport != null:
		# Stop the GUI focus navigation from eating ←/→ (and from re-dispatching
		# the same key into `_unhandled_key_input`, which would step twice).
		viewport.set_input_as_handled()


func _unhandled_key_input(event: InputEvent) -> void:
	if not _can_accept_input():
		return
	if not _handle_direction_event(event):
		return
	var viewport := get_viewport()
	if viewport != null:
		viewport.set_input_as_handled()


func _can_accept_input() -> bool:
	if not is_inside_tree() or not is_visible_in_tree():
		return false
	var viewport := get_viewport()
	if viewport == null:
		return false
	var focus := viewport.gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit:
		return false
	return true


## Maps the event onto a directional walk; returns true when it was consumed.
func _handle_direction_event(event: InputEvent) -> bool:
	var key_event := event as InputEventKey
	if key_event != null:
		var direction := direction_for_key(key_event)
		if direction == 0:
			if key_event.is_action(&"ui_left"):
				direction = -1
			elif key_event.is_action(&"ui_right"):
				direction = 1
		if direction == 0:
			return false
		var hold_key := "k:%d" % _key_identity(key_event)
		if key_event.pressed and not key_event.echo:
			if _glide_owns_keys():
				# Consume without walking: an unconsumed press would reach GUI focus
				# navigation and move the keyboard focus off the focused button.
				return true
			_held_dirs[hold_key] = direction
			step_direction(direction)
		elif not key_event.pressed:
			_held_dirs.erase(hold_key)
		return true
	var action_event := event as InputEventAction
	if action_event != null:
		var action_dir := 0
		if action_event.action == &"ui_left":
			action_dir = -1
		elif action_event.action == &"ui_right":
			action_dir = 1
		if action_dir == 0:
			return false
		var action_key := "a:%s" % String(action_event.action)
		if action_event.pressed:
			if _glide_owns_keys():
				# Same contract as the key path: consume the press, never navigate.
				return true
			_held_dirs[action_key] = action_dir
			step_direction(action_dir)
		else:
			_held_dirs.erase(action_key)
		return true
	return false


## A walk cancels the waypoint glide and would clamp the scroll mid-flight, leaving
## the party parked off its anchor, so the glide owns new presses until it lands.
## Presses are consumed rather than ignored so GUI focus navigation never sees them;
## releases still fall through so a key held across the commit is never stuck.
func _glide_owns_keys() -> bool:
	return _animating or _transitioning


## Shared key -> direction table (←/→ arrows plus A/D).
static func direction_for_key(event: InputEventKey) -> int:
	for code in [event.keycode, event.physical_keycode]:
		match int(code):
			KEY_LEFT, KEY_A:
				return -1
			KEY_RIGHT, KEY_D:
				return 1
	return 0


func _key_identity(event: InputEventKey) -> int:
	return int(event.physical_keycode) if int(event.physical_keycode) != 0 else int(event.keycode)


func _net_held_direction() -> int:
	var sum := 0
	for key in _held_dirs:
		sum += int(_held_dirs[key])
	if sum > 0:
		return 1
	if sum < 0:
		return -1
	return 0


func _release_held_dirs() -> void:
	_held_dirs.clear()
	if _party_state != IDLE_STATE:
		_set_party_state(IDLE_STATE, true)


## ---------- state binding ----------


func _bind_state(roster: Array, nodes: Array[Dictionary], current_node: int, encounter_text: String) -> void:
	_build_skeleton()
	_dust_rng.seed = 0x44554455
	_roster = roster.duplicate()
	_nodes = nodes.duplicate()
	_waypoint_index = -1 if _nodes.is_empty() else clampi(current_node, -1, _nodes.size() - 1)
	_encounter_text = encounter_text
	_encounter_latched = false
	_scout_latched = false
	_scout_hold = false
	_held_dirs.clear()
	var previous_strip := _strip_keys
	_build_strip_keys()
	if previous_strip != _strip_keys:
		_invalidate_plate_slots()
	_rebuild_party()
	_refresh_encounter()
	_party_facing = 1
	_apply_party_facing()
	_animating = false
	_walk_hold = 0.0
	_edge_drift = 0.0
	_transitioning = false
	_transition_phase = 0
	_transition_target = -1
	_curtain_stall = 0.0
	_set_fade_alpha(0.0)
	_scroll_x = clampf(_camera_rest(), _scroll_min(), _scroll_max())
	_target_scroll_x = _scroll_x
	_clear_dust()
	_set_party_state(IDLE_STATE, true)
	_apply_presentation()


## ---------- skeleton ----------


func _build_skeleton() -> void:
	_sync_root_flags()
	if _base_backdrop != null and is_instance_valid(_base_backdrop):
		return
	var view := _view_size()
	_base_backdrop = TextureRect.new()
	_base_backdrop.name = "StageBaseBackdrop"
	_base_backdrop.texture = _backdrop_texture()
	_base_backdrop.modulate = BACKDROP_TINT
	_base_backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	# V4-42: cover instead of stretch — the 4:1 plate on a ~3:1 view used to
	# squash vertically and read as stretched trees behind the rigs.
	_base_backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_base_backdrop.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_base_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_base_backdrop.position = Vector2.ZERO
	_base_backdrop.size = view
	add_child(_base_backdrop)

	# V4-54: five depth planes, each built in painter's order.
	_build_rig(&"far", "FarScrollRig", FAR_PARALLAX)
	_build_rig(&"mid", "MidScrollRig", MID_PARALLAX)
	_build_mid_bands()
	_build_rig(&"blend", "BlendScrollRig", BLEND_PARALLAX)
	_build_mist_overlay()
	_build_rig(&"ground", "GroundScrollRig", GROUND_PARALLAX)
	_build_seam_mist()
	# V4-39: the occlusion layer must paint over the party rig (which lives
	# inside GroundScrollRig) but under the encounter UI layer built next.
	_build_rig(&"front", "FrontScrollRig", FRONT_PARALLAX)
	_build_front_fringe()
	_build_edge_vignette()
	_build_party_rig()
	_build_encounter_layer()
	_build_fade_overlay()
	_refresh_encounter()


func _sync_root_flags() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR


func _build_rig(kind: StringName, rig_name: String, rate: float) -> void:
	var rig := Control.new()
	rig.name = rig_name
	rig.position = Vector2.ZERO
	rig.size = _view_size()
	rig.clip_contents = true
	rig.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rig.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	rig.set_meta("parallax_rate", rate)
	rig.set_meta("tile_serial", 0)
	add_child(rig)
	_rig_nodes[kind] = rig


func _build_mist_overlay() -> void:
	_mist_overlay = TextureRect.new()
	_mist_overlay.name = "StageMistOverlay"
	_mist_overlay.texture = _mist_overlay_texture()
	_mist_overlay.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_mist_overlay.stretch_mode = TextureRect.STRETCH_SCALE
	_mist_overlay.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_mist_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mist_overlay.modulate = Color(1.0, 1.0, 1.0, MIST_ALPHA)
	_mist_overlay.position = Vector2.ZERO
	_mist_overlay.size = _view_size()
	add_child(_mist_overlay)


## V4-53: gradient fog band over the树根/地面 junction. It lives inside the
## ground rig (so it scrolls at the camera-true rate) but is re-ordered right
## before PartyStageRig, so it covers the ground's top edge and never the party.
func _build_seam_mist() -> void:
	var ground := _rig_nodes.get(&"ground") as Control
	if ground == null or not is_instance_valid(ground):
		return
	# A Sprite2D (not a TextureRect) so the band never joins the ground rig's
	# tile pool: the recycling audit and the tiling contract stay untouched.
	_seam_mist = Sprite2D.new()
	_seam_mist.name = "GroundSeamMist"
	_seam_mist.texture = _seam_mist_texture()
	_seam_mist.centered = false
	_seam_mist.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_seam_mist.modulate = Color(1.0, 1.0, 1.0, SEAM_MIST_ALPHA)
	_seam_mist.position = Vector2.ZERO
	ground.add_child(_seam_mist)
	var party := ground.get_node_or_null("PartyStageRig")
	if party != null:
		ground.move_child(_seam_mist, party.get_index())


## V4-53: the retired darkness_vignette art closes all four stage edges so the
## clipped plates never end on a raw cut. Painted over the front rig and under
## the encounter UI, and it stays purely presentational (no light rule).
func _build_edge_vignette() -> void:
	_edge_vignette = TextureRect.new()
	_edge_vignette.name = "StageEdgeVignette"
	_edge_vignette.texture = _edge_vignette_texture()
	_edge_vignette.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_edge_vignette.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_edge_vignette.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_edge_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_edge_vignette.modulate = Color(1.0, 1.0, 1.0, EDGE_VIGNETTE_ALPHA)
	_edge_vignette.position = Vector2.ZERO
	_edge_vignette.size = _view_size()
	add_child(_edge_vignette)


## V4-48: topmost black curtain for the auto map-change fade. Alpha stays 0
## outside transitions, so it never touches normal presentation.
func _build_fade_overlay() -> void:
	_fade_overlay = ColorRect.new()
	_fade_overlay.name = "StageFadeCurtain"
	_fade_overlay.color = Color(0.0, 0.0, 0.0, 0.0)
	_fade_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade_overlay.position = Vector2.ZERO
	_fade_overlay.size = _view_size()
	add_child(_fade_overlay)


func _build_party_rig() -> void:
	var ground := _rig_nodes.get(&"ground") as Control
	_party_rig = Control.new()
	_party_rig.name = "PartyStageRig"
	_party_rig.position = Vector2.ZERO
	_party_rig.size = _view_size()
	_party_rig.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if ground != null:
		ground.add_child(_party_rig)
	else:
		add_child(_party_rig)
	_foot_dust = Control.new()
	_foot_dust.name = "FootDustLayer"
	_foot_dust.position = Vector2.ZERO
	_foot_dust.size = _view_size()
	_foot_dust.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_party_rig.add_child(_foot_dust)
	_build_dust_pool()


func _build_dust_pool() -> void:
	_dust_particles.clear()
	_dust_velocity.clear()
	_dust_life = PackedFloat32Array()
	_dust_life.resize(DUST_POOL)
	_dust_life.fill(0.0)
	var tex := dust_texture()
	for i in range(DUST_POOL):
		var particle := TextureRect.new()
		particle.name = "Dust_%d" % i
		particle.texture = tex
		particle.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		particle.stretch_mode = TextureRect.STRETCH_SCALE
		particle.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		particle.mouse_filter = Control.MOUSE_FILTER_IGNORE
		particle.size = DUST_SIZE
		particle.position = Vector2.ZERO
		particle.visible = false
		particle.modulate = Color(DUST_COLOR.r, DUST_COLOR.g, DUST_COLOR.b, 0.0)
		_foot_dust.add_child(particle)
		_dust_particles.append(particle)
		_dust_velocity.append(Vector2.ZERO)
	_dust_cursor = 0


func _build_encounter_layer() -> void:
	var view := _view_size()
	_encounter_layer = Control.new()
	_encounter_layer.name = "StageEncounterLayer"
	_encounter_layer.position = Vector2.ZERO
	_encounter_layer.size = view
	_encounter_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_encounter_layer)

	# A soft cool haze sits under the silhouettes so the enemy group keeps its
	# shape against the dark forest.
	_encounter_mist = TextureRect.new()
	_encounter_mist.name = "EncounterMist"
	_encounter_mist.texture = _encounter_mist_texture()
	_encounter_mist.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_encounter_mist.stretch_mode = TextureRect.STRETCH_SCALE
	_encounter_mist.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_encounter_mist.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_encounter_layer.add_child(_encounter_mist)

	_encounter_group = Control.new()
	_encounter_group.name = "EncounterGroup"
	_encounter_group.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_encounter_layer.add_child(_encounter_group)

	_encounter_silhouette = _make_silhouette("EncounterSilhouette", str(ENEMY_FILES[&"battle"]))
	_encounter_minion_left = _make_silhouette("EncounterMinionLeft", MINION_FILES[0])
	_encounter_minion_right = _make_silhouette("EncounterMinionRight", MINION_FILES[1])
	_encounter_group.add_child(_encounter_silhouette)
	_encounter_group.add_child(_encounter_minion_left)
	_encounter_group.add_child(_encounter_minion_right)

	_encounter_badge = PanelContainer.new()
	_encounter_badge.name = "EncounterBadge"
	_encounter_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = BADGE_BG
	style.border_color = BADGE_BORDER
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = 6.0
	style.content_margin_right = 6.0
	style.content_margin_top = 6.0
	style.content_margin_bottom = 6.0
	_encounter_badge.add_theme_stylebox_override("panel", style)
	_encounter_layer.add_child(_encounter_badge)

	_encounter_hint = Label.new()
	_encounter_hint.name = "EncounterHint"
	_encounter_hint.text = _encounter_text
	_encounter_hint.add_theme_font_size_override("font_size", 12)
	_encounter_hint.add_theme_color_override("font_color", HINT_COLOR)
	_encounter_hint.autowrap_mode = TextServer.AUTOWRAP_OFF
	_encounter_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_encounter_hint.clip_text = true
	_encounter_hint.max_lines_visible = 1
	_encounter_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_encounter_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_encounter_badge.add_child(_encounter_hint)

	# V4-52:明牌斥候/绊线 marker hovering ahead of the party in forest legs.
	_scout_marker = PanelContainer.new()
	_scout_marker.name = "ScoutMarker"
	_scout_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scout_marker.visible = false
	var scout_style := StyleBoxFlat.new()
	scout_style.bg_color = BADGE_BG
	scout_style.border_color = HINT_COLOR
	scout_style.set_border_width_all(1)
	scout_style.set_corner_radius_all(6)
	scout_style.content_margin_left = 6.0
	scout_style.content_margin_right = 6.0
	scout_style.content_margin_top = 2.0
	scout_style.content_margin_bottom = 2.0
	_scout_marker.add_theme_stylebox_override("panel", scout_style)
	_encounter_layer.add_child(_scout_marker)
	_scout_marker_label = Label.new()
	_scout_marker_label.name = "ScoutMarkerLabel"
	_scout_marker_label.text = "⚑ 斥候绊线"
	_scout_marker_label.add_theme_font_size_override("font_size", 11)
	_scout_marker_label.add_theme_color_override("font_color", HINT_COLOR)
	_scout_marker_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_scout_marker_label.clip_text = true
	_scout_marker_label.max_lines_visible = 1
	_scout_marker_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scout_marker.add_child(_scout_marker_label)


func _make_silhouette(node_name: String, file: String) -> TextureRect:
	var rect := TextureRect.new()
	rect.name = node_name
	rect.texture = _enemy_frame(file)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	# V4-53: the enemy silhouettes are pixel art like the party, so they keep the
	# same Nearest-Neighbour sampling (LINEAR used to smear the 64px frames).
	rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.modulate = SILHOUETTE_ON
	return rect


## ---------- scenery strips ----------


## Route scene keys interleaved with the fixed biome loop: the strip always spans
## forest, ruins, cave and swamp plates, so scrolling never repeats one plate.
func _build_strip_keys() -> void:
	var route_keys: Array[String] = []
	for node in _nodes:
		var key := _bg_key_for_node(node)
		if not key.is_empty() and not route_keys.has(key):
			route_keys.append(key)
	var out: Array[String] = []
	var count := maxi(route_keys.size(), BIOME_CYCLE.size())
	for i in range(count):
		if i < route_keys.size():
			out.append(route_keys[i])
		out.append(BIOME_CYCLE[i % BIOME_CYCLE.size()])
	for key in BIOME_CYCLE:
		if not out.has(key):
			out.append(key)
	_strip_keys = out


func _bg_key_for_node(node: Dictionary) -> String:
	if node.is_empty():
		return ""
	var kind := _node_kind(node)
	var raw_bg := str(node.get("bg_key", node.get("bg", "")))
	# Town interiors and lighting art stay out of the scrolling biome strip, so
	# town nodes fall back to their kind plate (bg_crossroad).
	if kind == &"town" or raw_bg.begins_with("bg_town") or raw_bg.contains("lighting"):
		raw_bg = ""
	if not raw_bg.is_empty() and ResourceLoader.exists(BG_DIR + raw_bg + ".png"):
		return raw_bg
	var mapped := str(KIND_BG_KEYS.get(kind, DEFAULT_BG_KEY))
	if not ResourceLoader.exists(BG_DIR + mapped + ".png"):
		return DEFAULT_BG_KEY
	return mapped


## Pure function of the world slot: identical slots must always resolve to the
## same plate, so the strip loops seamlessly in both directions.
func _plate_key_for_slot(slot: int) -> String:
	if _strip_keys.is_empty():
		return DEFAULT_BG_KEY
	return _strip_keys[posmod(slot, _strip_keys.size())]


func _texture_for_slot(kind: StringName, slot: int) -> Texture2D:
	match kind:
		&"ground":
			return ground_strip_texture()
		&"far":
			return _plate_texture(FAR_PLATE_KEY)
		&"front":
			return _plate_texture(FRONT_PLATE_KEY)
		&"blend":
			return blend_strip_texture()
		_:
			return _plate_texture(_plate_key_for_slot(slot))


func _slot_plate_key(kind: StringName, slot: int) -> String:
	match kind:
		&"ground":
			return "ground_strip"
		&"far":
			return FAR_PLATE_KEY
		&"front":
			return FRONT_PLATE_KEY
		&"blend":
			return "blend_strip"
		_:
			return _plate_key_for_slot(slot)


func _plate_texture(key: String) -> Texture2D:
	if _plate_cache.has(key):
		return _plate_cache[key] as Texture2D
	var texture: Texture2D = null
	var path := BG_DIR + key + ".png"
	if not key.is_empty() and ResourceLoader.exists(path):
		texture = load(path) as Texture2D
	if texture == null:
		texture = _fog_texture()
	_plate_cache[key] = texture
	return texture


func _backdrop_texture() -> Texture2D:
	var path := BG_DIR + DEFAULT_BG_KEY + ".png"
	if ResourceLoader.exists(path):
		var texture := load(path) as Texture2D
		if texture != null:
			return texture
	return _fog_texture()


## ---------- parallax tile pool ----------


func _tile_width(kind: StringName, tile_h: float) -> float:
	# V4-42: tiles keep the plate's native aspect so hand-drawn art is scaled
	# uniformly and never stretched over the band. The old rig squeezed 4:1
	# bg plates into a ~1.8:1 tile, stretching trees ~2.3x vertically.
	var floor_w := 180.0 if kind == &"ground" else 360.0
	return maxf(floor_w, tile_h * _rig_plate_aspect(kind))


## Aspect (w/h) of the plate a rig tiles. Falls back to 4.0, matching the
## 480x120 bg pool contract, when a plate cannot be loaded.
func _rig_plate_aspect(kind: StringName) -> float:
	var tex: Texture2D = null
	match kind:
		&"ground":
			tex = ground_strip_texture()
		&"far":
			tex = _plate_texture(FAR_PLATE_KEY)
		&"front":
			tex = _plate_texture(FRONT_PLATE_KEY)
		&"blend":
			tex = blend_strip_texture()
		_:
			tex = _plate_texture(_plate_key_for_slot(0))
	if tex != null and tex.get_height() > 0:
		return float(tex.get_width()) / float(tex.get_height())
	return 4.0


func _tile_y(kind: StringName, view: Vector2, baseline: float) -> float:
	match kind:
		&"far", &"front", &"mid":
			return 0.0
		&"blend":
			return _blend_band_rect(view).position.y
		_:
			# V4-45/V4-53: the band top IS the shared horizon. It rises above the
			# foot line so units sink GROUND_FOOT_SINK into the ground plate; the
			# plate's dark mossy top edge then reads as the road's far verge
			# BEHIND the party, and feet land on the lit dirt.
			return _horizon_y(view)


func _tile_height(kind: StringName, view: Vector2, baseline: float, tile_y: float) -> float:
	match kind:
		&"far", &"mid", &"front":
			# V4-53: scale the plate so its own root line (PLATE_ROOT_RATIO of
			# the plate height) lands exactly on the horizon. The overhang below
			# is hidden by the ground band and the seam mist, so no plate paints
			# a competing horizon at the frame bottom any more.
			return maxf(32.0, _horizon_y(view) / PLATE_ROOT_RATIO)
		&"blend":
			return _blend_band_rect(view).size.y
		_:
			return maxf(32.0, view.y - tile_y)


func _rig_tint(kind: StringName) -> Color:
	match kind:
		&"far":
			return FAR_TINT
		&"mid":
			return MID_TINT
		&"front":
			return FRONT_TINT
		&"blend":
			return BLEND_TINT
		_:
			return GROUND_TINT


## Fixed pool + off-screen recycling. The pool only grows/shrinks when the view
## size changes the required tile count; scrolling never rebuilds the layer.
## Tiles whose world slot is still inside the desired window keep their texture
## and simply slide; only tiles leaving the window pick up a new plate, and they
## do so while both their old and new rects sit outside the viewport.
func _layout_rig(kind: StringName, rig: Control, rate: float) -> void:
	if rig == null or not is_instance_valid(rig):
		return
	var view := _view_size()
	var baseline := _party_baseline(view)
	var tile_y := _tile_y(kind, view, baseline)
	var tile_h := _tile_height(kind, view, baseline, tile_y)
	var tile_w := _tile_width(kind, tile_h)
	var cam := _scroll_x * rate
	var min_slot := int(floor(cam / tile_w)) - 1
	var max_slot := int(ceil((cam + view.x) / tile_w)) + 1
	var pool := int(ceil(view.x / tile_w)) + 4
	_ensure_tile_pool(rig, pool, tile_w, tile_h, tile_y)

	var kept: Array = []
	var claimed: Dictionary = {}
	for child in rig.get_children():
		var tile := child as TextureRect
		if tile == null:
			continue
		var slot := int(tile.get_meta("world_slot", SLOT_SENTINEL))
		if slot >= min_slot and slot <= max_slot and not claimed.has(slot):
			claimed[slot] = tile
			kept.append(tile)

	var free_slots: Array[int] = []
	for slot in range(min_slot, max_slot + 1):
		if not claimed.has(slot):
			free_slots.append(slot)
	free_slots.sort()

	var free_tiles: Array = []
	for child in rig.get_children():
		var tile := child as TextureRect
		if tile == null:
			continue
		if not kept.has(tile):
			free_tiles.append(tile)
	free_tiles.sort_custom(_sort_tiles_by_x)

	var last_cam := float(rig.get_meta("last_cam", cam))
	var forward := cam >= last_cam
	var pairs := mini(free_tiles.size(), free_slots.size())
	for i in range(pairs):
		var target := free_slots[i]
		if forward:
			# Tiles sliding out on the left travel to the right-most free slots,
			# tiles sliding out on the right travel to the left-most ones.
			target = free_slots[free_slots.size() - 1 - i]
		_place_tile(kind, free_tiles[i] as TextureRect, target, tile_w, tile_h, tile_y, cam)
	for i in range(pairs, free_tiles.size()):
		# Pool slack stays parked just left of the window, outside the viewport.
		_place_tile(kind, free_tiles[i] as TextureRect, min_slot - 1 - (i - pairs), tile_w, tile_h, tile_y, cam)

	for child in kept:
		var tile := child as TextureRect
		var slot := int(tile.get_meta("world_slot", SLOT_SENTINEL))
		_slide_tile(kind, tile, slot, tile_w, tile_h, tile_y, cam)
	_apply_sampling_filter(kind, rig)
	rig.set_meta("last_cam", cam)


func _ensure_tile_pool(rig: Control, pool: int, tile_w: float, tile_h: float, tile_y: float) -> void:
	var current := _tile_count(rig)
	while current < pool:
		var serial := int(rig.get_meta("tile_serial", 0))
		var tile := TextureRect.new()
		tile.name = "Tile_%d" % serial
		rig.set_meta("tile_serial", serial + 1)
		tile.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		tile.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tile.stretch_mode = TextureRect.STRETCH_SCALE
		tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.set_meta("world_slot", SLOT_SENTINEL)
		tile.position = Vector2(-100000.0, tile_y)
		tile.size = Vector2(tile_w, tile_h)
		tile.modulate = Color(1.0, 1.0, 1.0, 0.0)
		rig.add_child(tile)
		var party := rig.get_node_or_null("PartyStageRig")
		if party != null:
			rig.move_child(tile, party.get_index())
		current += 1
	while current > pool:
		var victim: Node = null
		for child in rig.get_children():
			if child is TextureRect:
				victim = child
		if victim == null:
			break
		rig.remove_child(victim)
		victim.queue_free()
		current -= 1


func _tile_count(rig: Control) -> int:
	var count := 0
	for child in rig.get_children():
		if child is TextureRect:
			count += 1
	return count


## A route change rebuilds the strip; the live tiles must forget their slots so
## the next layout re-tints/re-textures them against the new plate sequence.
func _invalidate_plate_slots() -> void:
	for kind in _rig_nodes:
		var rig := _rig_nodes[kind] as Control
		if rig == null or not is_instance_valid(rig):
			continue
		for child in rig.get_children():
			var tile := child as TextureRect
			if tile != null:
				tile.set_meta("world_slot", SLOT_SENTINEL)
		# A route change is a re-anchor, so the recycling direction restarts flat.
		rig.set_meta("last_cam", _scroll_x * float(rig.get_meta("parallax_rate", 1.0)))


func _sort_tiles_by_x(a: Variant, b: Variant) -> bool:
	var left := a as Control
	var right := b as Control
	if left == null or right == null:
		return false
	return left.position.x < right.position.x


func _place_tile(kind: StringName, tile: TextureRect, slot: int, tile_w: float,
		tile_h: float, tile_y: float, cam: float) -> void:
	if tile == null:
		return
	var previous := int(tile.get_meta("world_slot", SLOT_SENTINEL))
	tile.set_meta("world_slot", slot)
	if previous != slot:
		tile.texture = _texture_for_slot(kind, slot)
		tile.set_meta("plate_key", _slot_plate_key(kind, slot))
	_slide_tile(kind, tile, slot, tile_w, tile_h, tile_y, cam)


func _slide_tile(kind: StringName, tile: TextureRect, slot: int, tile_w: float,
		tile_h: float, tile_y: float, cam: float) -> void:
	# +1px width hides LINEAR sampling seams between neighbouring tiles; the rig
	# clip_contents crops the overhang.
	tile.position = Vector2(float(slot) * tile_w - cam, tile_y)
	tile.size = Vector2(tile_w + 1.0, tile_h)
	tile.modulate = _rig_tint(kind)


func _apply_presentation() -> void:
	if _base_backdrop == null or not is_instance_valid(_base_backdrop):
		_build_skeleton()
	var view := _view_size()
	_base_backdrop.position = Vector2.ZERO
	_base_backdrop.size = view
	for kind in [&"far", &"mid", &"blend", &"ground", &"front"]:
		var rig := _rig_nodes.get(kind) as Control
		if rig == null or not is_instance_valid(rig):
			continue
		rig.position = Vector2.ZERO
		rig.size = view
		_layout_rig(kind, rig, float(rig.get_meta("parallax_rate", 1.0)))
	if _mist_overlay != null and is_instance_valid(_mist_overlay):
		_mist_overlay.position = Vector2.ZERO
		_mist_overlay.size = view
	# V4-54: the short fringes are re-ordered above the tiles they just re-pooled.
	_sync_mid_bands(view)
	_sync_seam_mist(view)
	_sync_front_fringe(view)
	_sync_edge_vignette(view)
	if _fade_overlay != null and is_instance_valid(_fade_overlay):
		_fade_overlay.position = Vector2.ZERO
		_fade_overlay.size = view
	_apply_party_layout()
	_apply_encounter_layout()
	_update_encounter_visuals()


## V4-53: the seam band's rect, shared by layout and stage_state.
func _seam_mist_rect(view: Vector2) -> Rect2:
	var height := maxf(24.0, view.y * SEAM_MIST_HEIGHT_RATIO)
	return Rect2(Vector2(0.0, _horizon_y(view) - height * SEAM_MIST_ABOVE),
		Vector2(view.x, height))


func _sync_seam_mist(view: Vector2) -> void:
	if _seam_mist == null or not is_instance_valid(_seam_mist):
		return
	var ground := _rig_nodes.get(&"ground") as Control
	if ground == null or not is_instance_valid(ground):
		return
	var rect := _seam_mist_rect(view)
	var tex := _seam_mist.texture
	var tex_size := Vector2(64.0, 64.0)
	if tex != null and tex.get_width() > 0 and tex.get_height() > 0:
		tex_size = Vector2(float(tex.get_width()), float(tex.get_height()))
	_seam_mist.position = rect.position
	_seam_mist.scale = Vector2(rect.size.x / tex_size.x, rect.size.y / tex_size.y)
	var party := ground.get_node_or_null("PartyStageRig")
	if party != null:
		ground.move_child(_seam_mist, party.get_index())


func _sync_edge_vignette(view: Vector2) -> void:
	if _edge_vignette == null or not is_instance_valid(_edge_vignette):
		return
	_edge_vignette.position = Vector2.ZERO
	_edge_vignette.size = view


func _layer_offset(kind: StringName) -> float:
	var rig := _rig_nodes.get(kind) as Control
	if rig == null or not is_instance_valid(rig):
		return 0.0
	var rate := float(rig.get_meta("parallax_rate", 1.0))
	var view := _view_size()
	var baseline := _party_baseline(view)
	var tile_y := _tile_y(kind, view, baseline)
	var tile_h := _tile_height(kind, view, baseline, tile_y)
	var tile_w := _tile_width(kind, tile_h)
	if tile_w <= 0.0:
		return 0.0
	return fposmod(_scroll_x * rate, tile_w)


func _mid_center_key() -> String:
	var mid := _rig_nodes.get(&"mid") as Control
	var center := _view_size().x * 0.5
	if mid != null and is_instance_valid(mid):
		for child in mid.get_children():
			var tile := child as TextureRect
			if tile == null:
				continue
			if tile.position.x <= center and tile.position.x + tile.size.x >= center:
				var key := str(tile.get_meta("plate_key", ""))
				if not key.is_empty():
					return key
	return _plate_key_for_slot(0)


## ---------- party sprites ----------


func _rebuild_party() -> void:
	if _party_rig == null or not is_instance_valid(_party_rig):
		return
	_drop_party_sprites()
	_party_sprites.clear()
	for hero in _roster:
		if not (hero is Dictionary):
			continue
		var entry := hero as Dictionary
		var uid := StringName(str(entry.get("id", "")))
		if uid == &"":
			continue
		var sprite := PixelUnitSprite.new()
		sprite.name = "PartySprite_%s" % String(uid)
		sprite.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sprite.pixel_scale = SPRITE_SCALE
		sprite.custom_minimum_size = sprite_size()
		sprite.size = sprite_size()
		_party_rig.add_child(sprite)
		sprite.set_foot_anchor(foot_local())
		sprite.set_unit(uid, bool(entry.get("is_player", true)),
			StringName(str(entry.get("job_id", ""))), &"", bool(entry.get("apology", false)))
		sprite.play_state(_party_state if _party_state != &"" else IDLE_STATE, true)
		_party_sprites.append(sprite)
	_apply_party_facing()


func _drop_party_sprites() -> void:
	if _party_rig == null or not is_instance_valid(_party_rig):
		return
	for child in _party_rig.get_children():
		if child is PixelUnitSprite:
			_party_rig.remove_child(child)
			child.queue_free()


## Foot anchors stay on one baseline; sprite rects are clamped inside the stage
## rect wherever it is tall enough, and the root clip hides the overflow when it
## is not.
func _apply_party_layout() -> void:
	if _party_rig == null or not is_instance_valid(_party_rig):
		return
	var view := _view_size()
	_party_rig.position = Vector2.ZERO
	_party_rig.size = view
	if _foot_dust != null and is_instance_valid(_foot_dust):
		_foot_dust.position = Vector2.ZERO
		_foot_dust.size = view
	var extent := sprite_size()
	var foot := foot_local()
	var half_w := extent.x * 0.5
	var baseline := _party_baseline(view)
	var max_origin_y := _party_max_origin_y(view)
	var lane := _party_lane()
	var drift := (_scroll_x - _camera_rest()) * PARTY_DRIFT
	# V4-48: edge walking offset past a pinned world bound; re-clamped here so a
	# resize can never park the party off-screen.
	_clamp_edge_drift()
	drift += _edge_drift
	var span := float(maxi(0, _party_sprites.size() - 1)) * SPRITE_PITCH
	var first_x := clampf(lane + drift, half_w, maxf(half_w, view.x - half_w - span))
	for i in range(_party_sprites.size()):
		var sprite := _party_sprites[i]
		if not is_instance_valid(sprite):
			continue
		if sprite.size != extent:
			sprite.size = extent
			sprite.set_foot_anchor(foot)
		var foot_point := Vector2(first_x + float(i) * SPRITE_PITCH, baseline)
		var origin := foot_point - foot
		origin.x = clampf(origin.x, 0.0, maxf(0.0, view.x - extent.x))
		origin.y = clampf(origin.y, 0.0, max_origin_y)
		sprite.position = origin


## Highest legal sprite origin: the rect reaches the stage bottom here.
func _party_max_origin_y(view: Vector2) -> float:
	return maxf(0.0, view.y - sprite_size().y)


## V4-53: the single screen-space horizon every parallax plate anchors to. It is
## exactly the ground band's top edge, so mid/far plate root lines, the ground
## strip and the foreground roots all meet on one line whatever the stage size.
func _horizon_y(view: Vector2) -> float:
	var baseline := _party_baseline(view)
	var raw := (baseline - GROUND_FOOT_SINK * view.y) / (1.0 - GROUND_FOOT_SINK)
	return clampf(raw, view.y * HORIZON_MIN_RATIO, view.y)


## V4-53: enemy feet sit a hair behind the party lane on the same ground band.
func _enemy_baseline(view: Vector2) -> float:
	return _party_baseline(view) - view.y * ENEMY_BASELINE_LIFT


## The baseline is expressed in stage space but derived from the sprite origin
## bound, so `origin.y = baseline - foot_local().y` always holds and the drawn
## foot anchor lands exactly on the reported baseline.
func _party_baseline(view: Vector2) -> float:
	var foot := foot_local()
	var lower := foot.y
	var upper := _party_max_origin_y(view) + foot.y
	if upper <= lower:
		return lower
	# V4-54: the nominal lane sits just below the ground band's middle and the
	# contact sink pushes the feet 3px into the dirt, so the road reads as depth
	# the party stands IN rather than a line the party floats above.
	var raw := view.y * PARTY_BASELINE_RATIO - FOOT_CONTACT_SINK
	return clampf(raw, lower, upper)


func _party_lane() -> float:
	var view := _view_size()
	var half_w := sprite_size().x * 0.5
	return clampf(view.x * PARTY_LANE_RATIO, half_w + 6.0, maxf(half_w + 6.0, view.x - half_w - 6.0))


func _set_party_state(state: StringName, force_restart: bool) -> void:
	_party_state = state
	for sprite in _party_sprites:
		if is_instance_valid(sprite):
			sprite.play_state(state, force_restart)


func _apply_party_facing() -> void:
	for sprite in _party_sprites:
		if is_instance_valid(sprite):
			sprite.set_flip(_party_facing < 0)


## ---------- foot dust ----------


func _tick_effects(delta: float) -> void:
	var moving := _walk_hold > 0.0 or _animating or not _held_dirs.is_empty()
	if delta > 0.0 and _walk_hold > 0.0:
		_walk_hold = maxf(0.0, _walk_hold - delta)
		if _walk_hold <= 0.0 and not _animating and _held_dirs.is_empty() and _party_state != IDLE_STATE:
			_set_party_state(IDLE_STATE, true)
	# A scroll update that already reported the walking time it stands for owns
	# this tick's dust; otherwise the gait clock keeps ticking through the hold.
	if not _dust_time_reported and moving and delta > 0.0:
		_dust_time += delta
	_dust_time_reported = false
	_drain_dust_time()
	_advance_dust(delta)


## Reports the walking time a displacement stands for, so every scroll path
## (step, held key or waypoint settle) kicks up dust even when `_process` is off.
func _report_walk_time(seconds: float) -> void:
	if seconds <= 0.0:
		return
	_dust_time += seconds
	_dust_time_reported = true
	_drain_dust_time()


func _drain_dust_time() -> void:
	var budget := 0
	while _dust_time >= DUST_INTERVAL and budget < 8:
		_dust_time -= DUST_INTERVAL
		_spawn_dust(2)
		budget += 1
	if _dust_time >= DUST_INTERVAL:
		_dust_time = DUST_INTERVAL - 0.01


func _spawn_dust(count: int) -> void:
	if _dust_particles.is_empty():
		return
	var view := _view_size()
	var anchor := _dust_anchor()
	var base := anchor + Vector2(-float(_party_facing) * 12.0, -3.0)
	for i in range(count):
		var index := _dust_cursor
		_dust_cursor = (_dust_cursor + 1) % _dust_particles.size()
		var particle := _dust_particles[index]
		if not is_instance_valid(particle):
			continue
		var jitter := Vector2(_dust_rng.randf_range(-10.0, 10.0), _dust_rng.randf_range(-2.0, 2.0))
		var position := base + jitter
		particle.size = DUST_SIZE
		position.x = clampf(position.x, 2.0, maxf(2.0, view.x - DUST_SIZE.x - 2.0))
		position.y = clampf(position.y, 0.0, maxf(0.0, view.y - DUST_SIZE.y - 1.0))
		particle.position = position
		particle.visible = true
		particle.modulate = DUST_COLOR
		_dust_life[index] = DUST_LIFETIME
		_dust_velocity[index] = Vector2(-float(_party_facing) * 26.0, -7.0)


func _advance_dust(delta: float) -> void:
	var view := _view_size()
	for i in range(_dust_particles.size()):
		if _dust_life[i] <= 0.0:
			continue
		var particle := _dust_particles[i]
		if not is_instance_valid(particle):
			_dust_life[i] = 0.0
			continue
		_dust_life[i] = maxf(0.0, _dust_life[i] - delta)
		var age := 1.0 - _dust_life[i] / DUST_LIFETIME
		particle.position += _dust_velocity[i] * delta
		particle.size = DUST_SIZE * (1.0 + age * 0.6)
		var alpha := DUST_COLOR.a * maxf(0.0, 1.0 - age)
		particle.modulate = Color(DUST_COLOR.r, DUST_COLOR.g, DUST_COLOR.b, alpha)
		particle.position.x = clampf(particle.position.x, 0.0, maxf(0.0, view.x - particle.size.x))
		particle.position.y = clampf(particle.position.y, 0.0, maxf(0.0, view.y - particle.size.y))
		particle.visible = _dust_life[i] > 0.0 and alpha > 0.01


func _clear_dust() -> void:
	_dust_time = 0.0
	_dust_time_reported = false
	for i in range(_dust_life.size()):
		_dust_life[i] = 0.0
	for particle in _dust_particles:
		if is_instance_valid(particle):
			particle.visible = false
			particle.modulate = Color(DUST_COLOR.r, DUST_COLOR.g, DUST_COLOR.b, 0.0)


func _dust_active() -> int:
	var active := 0
	for particle in _dust_particles:
		if is_instance_valid(particle) and particle.visible and particle.modulate.a > 0.01:
			active += 1
	return active


func _dust_anchor() -> Vector2:
	if not _party_sprites.is_empty():
		var sprite := _party_sprites[0]
		if is_instance_valid(sprite):
			return sprite.position + sprite.get_foot_anchor()
	var view := _view_size()
	return Vector2(_party_lane(), _party_baseline(view))


## ---------- encounter cue ----------


func _apply_encounter_layout() -> void:
	if _encounter_layer == null or not is_instance_valid(_encounter_layer):
		return
	var view := _view_size()
	_encounter_layer.position = Vector2.ZERO
	_encounter_layer.size = view
	var group_w := minf(196.0, view.x * 0.5)
	var group_h := minf(112.0, maxf(48.0, view.y * 0.6))
	var group_x := maxf(0.0, view.x - group_w - 20.0)
	# V4-53: the enemy group stands on its own foot line just behind the party
	# lane, so the silhouettes contact the ground band instead of floating.
	var enemy_foot := _enemy_baseline(view)
	var group_y := clampf(enemy_foot - group_h, 0.0, maxf(0.0, view.y - group_h - 4.0))
	if _encounter_group != null and is_instance_valid(_encounter_group):
		_encounter_group.position = Vector2(group_x, group_y)
		_encounter_group.size = Vector2(group_w, group_h)
		var main_size := minf(96.0, minf(group_w * 0.55, group_h))
		var minion_size := main_size * 0.68
		# V4-53: every slot is placed by its own foot line (54/64 of the frame),
		# not by its bottom edge, so all three silhouettes share one ground line.
		_place_silhouette(_encounter_silhouette,
			Vector2(group_w - main_size, group_h - main_size * ENEMY_FOOT_RATIO),
			Vector2(main_size, main_size), Vector2(group_w, group_h))
		_place_silhouette(_encounter_minion_left,
			Vector2(maxf(0.0, group_w - main_size - minion_size * 0.7),
				group_h - minion_size * ENEMY_FOOT_RATIO),
			Vector2(minion_size, minion_size), Vector2(group_w, group_h))
		_place_silhouette(_encounter_minion_right,
			Vector2(maxf(0.0, group_w - minion_size), group_h - minion_size * ENEMY_FOOT_RATIO),
			Vector2(minion_size, minion_size), Vector2(group_w, group_h))
	if _encounter_badge != null and is_instance_valid(_encounter_badge):
		var badge_w := minf(300.0, view.x * 0.32)
		# 16px label + 6px content margins + 1px border on each side.
		var badge_h := 30.0
		if _encounter_hint != null and is_instance_valid(_encounter_hint):
			_encounter_hint.custom_minimum_size = Vector2(maxf(0.0, badge_w - 12.0), 16.0)
		_encounter_badge.size = Vector2(badge_w, badge_h)
		_encounter_badge.position = Vector2(
			clampf(view.x - badge_w - 12.0, 0.0, maxf(0.0, view.x - badge_w)),
			clampf(12.0, 0.0, maxf(0.0, view.y - badge_h)))
	if _encounter_mist != null and is_instance_valid(_encounter_mist):
		var mist_w := minf(view.x, group_w * 1.25 + 24.0)
		var mist_h := minf(view.y, group_h * 1.55 + 16.0)
		_encounter_mist.size = Vector2(mist_w, mist_h)
		var centre := Vector2(group_x + group_w * 0.5, group_y + group_h * 0.5)
		_encounter_mist.position = Vector2(
			clampf(centre.x - mist_w * 0.5, 0.0, maxf(0.0, view.x - mist_w)),
			clampf(centre.y - mist_h * 0.5, 0.0, maxf(0.0, view.y - mist_h)))
	if _scout_marker != null and is_instance_valid(_scout_marker):
		var marker_w := minf(220.0, maxf(96.0, view.x * 0.34))
		_scout_marker.size = Vector2(marker_w, 24.0)
		_scout_marker.position = Vector2(
			clampf(view.x * 0.56, 0.0, maxf(0.0, view.x - marker_w)),
			clampf(view.y * 0.30, 0.0, maxf(0.0, view.y - 24.0)))


func _place_silhouette(rect: TextureRect, position: Vector2, size: Vector2, bounds: Vector2) -> void:
	if rect == null or not is_instance_valid(rect):
		return
	rect.size = Vector2(minf(size.x, bounds.x), minf(size.y, bounds.y))
	# V4-53: the y box is the group's foot line, not its bottom-aligned top. A
	# foot-anchored rect legitimately hangs `size.y * (1 - ENEMY_FOOT_RATIO)`
	# past the group's bottom edge, so clamping to bounds.y - size.y would shove
	# the silhouettes back into the bottom-aligned pose this fix exists to undo.
	rect.position = Vector2(
		clampf(position.x, 0.0, maxf(0.0, bounds.x - rect.size.x)),
		clampf(position.y, 0.0, bounds.y))


func _refresh_encounter() -> void:
	_encounter_hostile = _has_hostile_ahead()
	_update_encounter_visuals()


func _update_encounter_visuals() -> void:
	if _encounter_group == null or not is_instance_valid(_encounter_group):
		return
	var next := _next_node_index()
	if next < 0:
		_encounter_group.visible = false
	else:
		_encounter_group.visible = true
		var hostile := _has_hostile_ahead()
		var node := _node_at(next)
		var kind := _node_kind(node)
		var silhouettes: Array[TextureRect] = [
			_encounter_silhouette, _encounter_minion_left, _encounter_minion_right,
		]
		var files := _silhouette_files(kind, node)
		for slot in range(silhouettes.size()):
			var slot_rect := silhouettes[slot]
			if slot_rect == null or not is_instance_valid(slot_rect):
				continue
			var file := "" if slot >= files.size() else files[slot]
			slot_rect.visible = not file.is_empty()
			if not file.is_empty():
				slot_rect.texture = _enemy_frame(file)
		var tint := SILHOUETTE_FOG
		if hostile:
			tint = SILHOUETTE_HIGHLIGHT if _encounter_highlight() else SILHOUETTE_ON
		for rect in silhouettes:
			var silhouette := rect as TextureRect
			if silhouette != null and is_instance_valid(silhouette):
				silhouette.modulate = tint
	if _encounter_mist != null and is_instance_valid(_encounter_mist):
		_encounter_mist.visible = _encounter_group.visible
	if _encounter_hint != null and is_instance_valid(_encounter_hint):
		_encounter_hint.text = _encounter_text
		_encounter_hint.add_theme_color_override("font_color", HINT_COLOR)
	_update_scout_marker_visual()


func _update_scout_marker_visual() -> void:
	if _scout_marker == null or not is_instance_valid(_scout_marker):
		return
	var scout := _next_node_is_scout()
	_scout_marker.visible = scout
	if scout and _scout_marker_label != null and is_instance_valid(_scout_marker_label):
		_scout_marker_label.text = _scout_marker_text()


## V4-38: the three cue slots read as the encounter's own line-up. Battle nodes
## with an `encounter_id` take the encounter table's unit archetypes; bosses and
## every other kind keep the kind plate plus the legacy minion pair.
func _silhouette_files(kind: StringName, node: Dictionary) -> Array[String]:
	var out: Array[String] = [
		str(ENEMY_FILES.get(kind, "goblin.png")),
		MINION_FILES[0],
		MINION_FILES[1],
	]
	if kind != &"battle":
		return out
	var encounter_id := StringName(str(node.get("encounter_id", "")))
	if encounter_id == &"":
		return out
	var units := _encounter_units(encounter_id)
	for slot in range(out.size()):
		if slot >= units.size():
			out[slot] = ""
		else:
			out[slot] = str(ARCHETYPE_FILES.get(_unit_archetype(units[slot]), "goblin.png"))
	return out


func _encounter_units(encounter_id: StringName) -> Array:
	var encounter := EncounterTable.get_encounter(encounter_id)
	var units: Variant = encounter.get("units", [])
	if units is Array:
		return units as Array
	return []


func _unit_archetype(unit: Variant) -> String:
	if unit is Dictionary:
		return str((unit as Dictionary).get("archetype", ""))
	return ""


func _enemy_frame(file: String) -> Texture2D:
	if _enemy_cache.has(file):
		return _enemy_cache[file] as Texture2D
	var texture: Texture2D = null
	var path := ENEMY_DIR + file
	if ResourceLoader.exists(path):
		var sheet := load(path) as Texture2D
		if sheet != null:
			var atlas := AtlasTexture.new()
			atlas.atlas = sheet
			atlas.region = FRAME_RECT
			texture = atlas
	_enemy_cache[file] = texture
	return texture


## ---------- node / scroll helpers ----------


func _node_kind(node: Dictionary) -> StringName:
	if node.is_empty():
		return &""
	return StringName(str(node.get("kind", node.get("type", ""))))


func _node_at(index: int) -> Dictionary:
	if index < 0 or index >= _nodes.size():
		return {}
	var node = _nodes[index]
	if node is Dictionary:
		return node
	return {}


func _next_node_index() -> int:
	var index := 0 if _waypoint_index < 0 else _waypoint_index + 1
	if index >= _nodes.size() or _nodes.is_empty():
		return -1
	return index


func _has_hostile_ahead() -> bool:
	var next := _next_node_index()
	if next < 0:
		return false
	return HOSTILE_KINDS.has(_node_kind(_node_at(next)))


## V4-52: the forward node is a明牌斥候/路边伏击 node the party may still
## bypass (mode scout_optional, can_bypass, not already bypassed/cleared).
func _next_node_is_scout() -> bool:
	var next := _next_node_index()
	if next < 0:
		return false
	var node := _node_at(next)
	if node.is_empty():
		return false
	if str(node.get("encounter_mode", "")) != "scout_optional":
		return false
	if not bool(node.get("can_bypass", false)):
		return false
	var nid := str(node.get("id", ""))
	if not nid.is_empty() and _scout_consumed.has(nid):
		return false
	return true


func _scout_hint_text() -> String:
	if not _scout_hint.is_empty():
		return _scout_hint
	return RouteTemplates.scout_hint_for_supplies(_scout_supplies)


func _scout_marker_text() -> String:
	var head := "⚑ 斥候绊线"
	if _scout_hold:
		return head + " · 停步：先手接触或绕草丛"
	if _scout_supplies >= RouteTemplates.SCOUT_SUPPLY_COMFORT:
		return head + "（溟月已标出）"
	if _scout_supplies == 0:
		return head + "（缺粮：留意伏击）"
	return head + " · 可绕行"


func _encounter_remaining() -> float:
	if not _has_hostile_ahead():
		return INF
	return maxf(0.0, ENCOUNTER_TRIGGER_DISTANCE - (_scroll_x - _camera_rest()))


func _encounter_highlight() -> bool:
	if not _has_hostile_ahead() or _encounter_latched:
		return false
	if _animating:
		# Mid-glide the scroll sits far off the new anchor, so `_encounter_remaining`
		# clamps to 0 and would keep the cue lit for the whole flight.
		return false
	return _encounter_remaining() <= ENCOUNTER_HIGHLIGHT_RANGE + 0.01


## Forward distance from the camera rest at which a forward walk hands over to
## the next node. Hostile nodes ambush the party on the road before the node
## (ENCOUNTER_TRIGGER_DISTANCE); any other forward node (camp / crossroad /
## treasure / shrine / exit ...) is reached at the far end of the roam window
## (WALK_RANGE) instead of leaving the party at an invisible dead stop. The last
## node has no forward node, so its roam window runs into the world edge and
## V4-48 edge drift takes over.
func _forward_walk_limit() -> float:
	if _next_node_index() < 0:
		return WALK_RANGE
	if _next_node_is_scout():
		return SCOUT_STOP_DISTANCE
	return ENCOUNTER_TRIGGER_DISTANCE if _has_hostile_ahead() else WALK_RANGE


## Keeps the encounter latch honest after any scroll update. Disarming depends on
## position alone, so backing off past half the trigger distance re-arms the cue
## whatever the heading; firing still needs a real forward walk onto the trigger
## point, so waypoint settles never emit. V4-50: the trigger point exists for
## every forward node — hostile encounters at 200px, non-hostile arrivals at the
## end of the walk range — so walking right always leads somewhere.
func _update_encounter_latch(direction: int, moved: float) -> void:
	var next := _next_node_index()
	if next < 0:
		_encounter_latched = false
		_scout_latched = false
		_scout_hold = false
		return
	var scout := _next_node_is_scout()
	var limit := _forward_walk_limit()
	var forward := _scroll_x - _camera_rest()
	if forward < limit * 0.5:
		_encounter_latched = false
		if scout:
			_scout_latched = false
			_scout_hold = false
	if direction <= 0 or absf(moved) <= 0.01 or forward < limit - 0.01:
		return
	if scout:
		# V4-52: light stop at the tripwire — no battle triggered here; the map
		# offers 先手接触 (enter battle) or 绕草丛避战 (bypass) and calls back.
		if not _scout_latched:
			_scout_latched = true
			_scout_hold = true
			_encounter_latched = true
			_release_held_dirs()
			_set_party_state(IDLE_STATE, true)
			scout_detected.emit(next, _scout_hint_text())
			_refresh_encounter()
		return
	if not _encounter_latched:
		_encounter_latched = true
		encounter_reached.emit(next)


func _anchor_x(index: int) -> float:
	var clamped := clampi(index, 0, maxi(0, _nodes.size() - 1))
	return WORLD_MARGIN + float(clamped) * NODE_SPACING


## The world reaches one full walk range past the last node rest, so the clamp
## keeps that node's camera rest intact and the waypoint glide travels exactly
## one NODE_SPACING.
func _world_scroll_max() -> float:
	var lane := _party_lane()
	var natural_last_rest := _anchor_x(maxi(0, _nodes.size() - 1)) - lane
	return maxf(WALK_RANGE * 2.0, natural_last_rest + WALK_RANGE)


func _camera_rest() -> float:
	if _nodes.is_empty():
		return 0.0
	return clampf(_anchor_x(maxi(_waypoint_index, 0)) - _party_lane(), 0.0, _world_scroll_max())


func _scroll_bounds() -> Vector2:
	var rest := _camera_rest()
	var world := _world_scroll_max()
	var forward := _forward_walk_limit()
	var lo := maxf(0.0, rest - WALK_RANGE)
	var hi := minf(world, rest + forward)
	if hi < lo:
		var pin := clampf(rest, 0.0, world)
		return Vector2(pin, pin)
	return Vector2(lo, hi)


func _scroll_min() -> float:
	return _scroll_bounds().x


func _scroll_max() -> float:
	return _scroll_bounds().y


func _view_size() -> Vector2:
	return Vector2(maxf(size.x, MIN_VIEW_SIZE.x), maxf(size.y, MIN_VIEW_SIZE.y))


static func sprite_size() -> Vector2:
	return Vector2(PixelUnitSprite.FRAME_W * SPRITE_SCALE, PixelUnitSprite.FRAME_H * SPRITE_SCALE)


static func foot_local() -> Vector2:
	return Vector2(PixelUnitSprite.FRAME_W * 0.5 * SPRITE_SCALE, PixelUnitSprite.FEET_Y * SPRITE_SCALE)


## ---------- generated fallbacks ----------


static func _gradient_texture(width: int, height: int, offsets: PackedFloat32Array,
		colors: PackedColorArray, fill: int, from: Vector2, to: Vector2) -> GradientTexture2D:
	var gradient := Gradient.new()
	gradient.offsets = offsets
	gradient.colors = colors
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.width = width
	texture.height = height
	texture.fill = fill
	texture.fill_from = from
	texture.fill_to = to
	return texture


static func _fog_texture() -> Texture2D:
	if _fog_texture_cache != null:
		return _fog_texture_cache
	_fog_texture_cache = _gradient_texture(64, 32,
		PackedFloat32Array([0.0, 0.45, 1.0]),
		PackedColorArray([
			Color(0.075, 0.10, 0.14, 1.0),
			Color(0.10, 0.135, 0.175, 1.0),
			Color(0.055, 0.075, 0.10, 1.0),
		]), GradientTexture2D.FILL_LINEAR, Vector2(0, 0), Vector2(0, 1))
	return _fog_texture_cache


## Thin horizontal mist band laid between the mid plates and the ground. Explicit
## offsets/colors keep it from turning into a white wash; alpha stays <= 0.18 and
## the edges never darken (no vignette).
static func _mist_overlay_texture() -> Texture2D:
	if _mist_texture_cache != null:
		return _mist_texture_cache
	_mist_texture_cache = _gradient_texture(64, 64,
		PackedFloat32Array([0.0, 0.35, 0.72, 1.0]),
		PackedColorArray([
			Color(0.42, 0.56, 0.58, 0.0),
			Color(0.46, 0.60, 0.62, 0.55),
			Color(0.40, 0.54, 0.56, 0.30),
			Color(0.34, 0.46, 0.48, 0.0),
		]), GradientTexture2D.FILL_LINEAR, Vector2(0, 0), Vector2(0, 1))
	return _mist_texture_cache


## V4-53: fog gradient closing the树根/地面 junction. Transparent at both ends and
## strongest right on the horizon, so it reads as ground haze and never as a cut.
static func _seam_mist_texture() -> Texture2D:
	if _seam_mist_texture_cache != null:
		return _seam_mist_texture_cache
	_seam_mist_texture_cache = _gradient_texture(64, 64,
		PackedFloat32Array([0.0, 0.30, 0.52, 0.78, 1.0]),
		PackedColorArray([
			Color(0.30, 0.40, 0.43, 0.0),
			Color(0.34, 0.44, 0.47, 0.28),
			Color(0.38, 0.47, 0.49, 0.62),
			Color(0.30, 0.37, 0.37, 0.24),
			Color(0.22, 0.26, 0.24, 0.0),
		]), GradientTexture2D.FILL_LINEAR, Vector2(0, 0), Vector2(0, 1))
	return _seam_mist_texture_cache


## V4-53: the retired vignette art, resolved once and reused as the edge closure.
static func _edge_vignette_texture() -> Texture2D:
	if _edge_vignette_cache != null:
		return _edge_vignette_cache
	if ResourceLoader.exists(EDGE_VIGNETTE_PATH):
		_edge_vignette_cache = load(EDGE_VIGNETTE_PATH) as Texture2D
	if _edge_vignette_cache == null:
		_edge_vignette_cache = _fog_texture()
	return _edge_vignette_cache


## Soft radial haze used as the backing plate of the encounter cue.
static func _encounter_mist_texture() -> Texture2D:
	if _encounter_mist_texture_cache != null:
		return _encounter_mist_texture_cache
	_encounter_mist_texture_cache = _gradient_texture(64, 64,
		PackedFloat32Array([0.0, 0.5, 1.0]),
		PackedColorArray([
			Color(0.48, 0.66, 0.68, 0.55),
			Color(0.44, 0.60, 0.64, 0.28),
			Color(0.40, 0.56, 0.60, 0.0),
		]), GradientTexture2D.FILL_RADIAL, Vector2(0.5, 0.5), Vector2(1.0, 0.5))
	return _encounter_mist_texture_cache


## Soft round foot-dust puff: radial gradient with an explicit warm grey centre.
static func dust_texture() -> Texture2D:
	if _dust_texture_cache != null:
		return _dust_texture_cache
	_dust_texture_cache = _gradient_texture(16, 12,
		PackedFloat32Array([0.0, 0.55, 1.0]),
		PackedColorArray([
			Color(0.68, 0.62, 0.50, 0.55),
			Color(0.66, 0.60, 0.48, 0.28),
			Color(0.62, 0.56, 0.44, 0.0),
		]), GradientTexture2D.FILL_RADIAL, Vector2(0.5, 0.5), Vector2(1.0, 0.5))
	return _dust_texture_cache


## Continuous mud/moss ground strip. The horizontal noise is built from integer
## sine harmonics over the tile width, so column 0 and column w line up exactly
## and the strip tiles left-right without a seam. Leaf litter and moss dots are
## wrapped across the tile edges for the same reason.
static func ground_strip_texture() -> Texture2D:
	if _ground_strip_cache != null:
		return _ground_strip_cache
	# V4-39: prefer the hand-painted ground plate; bake it into an ImageTexture
	# so callers (and tests) keep working against a single cached instance.
	var plate_path := "res://assets/dungeon/backgrounds/%s.png" % GROUND_PLATE_KEY
	if ResourceLoader.exists(plate_path):
		var plate := load(plate_path) as Texture2D
		if plate != null:
			var img := plate.get_image()
			if img != null:
				if img.get_format() != Image.FORMAT_RGBA8:
					img.convert(Image.FORMAT_RGBA8)
				# V4-54: carve the verge + paint the far-to-near light ramp before baking.
				_decorate_ground_strip(img)
				_ground_strip_cache = ImageTexture.create_from_image(img)
				return _ground_strip_cache
	var w := 128
	var h := 32
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	var phases := PackedFloat32Array([0.13, 0.61, 0.37, 0.88])
	var freqs := PackedInt32Array([1, 2, 3, 6])
	var amps := PackedFloat32Array([0.030, 0.022, 0.016, 0.010])
	for x in range(w):
		var noise := 0.0
		for k in range(4):
			noise += sin(TAU * float(freqs[k]) * float(x) / float(w) + phases[k]) * amps[k]
		var moss := maxf(0.0, sin(TAU * 3.0 * float(x) / float(w) + 1.1)) * 0.045
		for y in range(h):
			var t := float(y) / float(maxi(1, h - 1))
			# The strip fades in from a transparent top edge, so the cut against the
			# mid plates reads as mist.
			var c := Color(0.13, 0.14, 0.10, 1.0).lerp(Color(0.19, 0.16, 0.11, 1.0), t)
			var moss_term := moss * (1.0 - t) if y < 9 else 0.0
			c.r = clampf(c.r + noise + moss_term, 0.0, 1.0)
			c.g = clampf(c.g + noise + moss_term * 1.4, 0.0, 1.0)
			c.b = clampf(c.b + noise * 0.8, 0.0, 1.0)
			c.a = pow(t, 1.35) * 0.66
			img.set_pixel(x, y, c)
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x5F0E57
	for i in range(30):
		var lx := rng.randi_range(0, w - 1)
		var ly := rng.randi_range(0, 6)
		# The litter specks only thicken the strip, keeping their colour inside
		# the fading band.
		_boost_ground_dot(img, lx, ly, 0.05, w)
		_boost_ground_dot(img, lx + 1, ly, 0.05, w)
	_strip_pixel(img, w - 1, 0, img.get_pixel(0, 0), w)
	_ground_strip_cache = ImageTexture.create_from_image(img)
	return _ground_strip_cache


## Writes a pixel with horizontal wrap so decorations never cut at the seam.
static func _strip_pixel(img: Image, x: int, y: int, color: Color, width: int) -> void:
	if y < 0 or y >= img.get_height():
		return
	img.set_pixel(posmod(x, width), y, color)


## Thickens a ground speck in place. Only the alpha moves, so the dust reads as
## part of the same fading band.
static func _boost_ground_dot(img: Image, x: int, y: int, boost: float, width: int) -> void:
	if y < 0 or y >= img.get_height():
		return
	var pixel := img.get_pixel(posmod(x, width), y)
	pixel.a = minf(0.95, pixel.a + boost)
	img.set_pixel(posmod(x, width), y, pixel)

## ---------- V4-54 five-layer depth ----------


## Layer 3 band: straddles the horizon so the ferns / vines / roots hide the
## junction between the mid trees and the road verge. Its own alpha fades at both
## edges, so even the sliver that shows through the carved verge has no hard cut.
func _blend_band_rect(view: Vector2) -> Rect2:
	var height := clampf(view.y * BLEND_BAND_HEIGHT_RATIO, BLEND_BAND_MIN_HEIGHT, view.y)
	var top := _horizon_y(view) - height * BLEND_BAND_ABOVE
	return Rect2(Vector2(0.0, top), Vector2(view.x, height))


## Layer 2 base: roots / moss / rubble hanging off the mid plate's root line.
func _mid_root_rect(view: Vector2) -> Rect2:
	var height := clampf(view.y * MID_ROOT_HEIGHT_RATIO, MID_ROOT_MIN_HEIGHT, view.y)
	var top := _horizon_y(view) - height * 0.78
	return Rect2(Vector2(0.0, top), Vector2(view.x, height))


## Layer 2 haze: the 48-64px cool gradient band under the trees.
func _mid_fog_rect(view: Vector2) -> Rect2:
	var height := clampf(view.y * MID_FOG_HEIGHT_RATIO, MID_FOG_MIN_HEIGHT, MID_FOG_MAX_HEIGHT)
	var top := _horizon_y(view) - height * 0.55
	return Rect2(Vector2(0.0, top), Vector2(view.x, height))


## Layer 5 band: low thicket along the frame bottom, hiding the road's lower edge.
func _front_fringe_rect(view: Vector2) -> Rect2:
	var height := clampf(view.y * FRONT_FRINGE_HEIGHT_RATIO, FRONT_FRINGE_MIN_HEIGHT, view.y)
	return Rect2(Vector2(0.0, view.y - height), Vector2(view.x, height))


func _build_mid_bands() -> void:
	var mid := _rig_nodes.get(&"mid") as Control
	if mid == null or not is_instance_valid(mid):
		return
	_mid_root_band = _make_band(mid, "MidRootBand", mid_root_texture(), MID_ROOT_ALPHA)
	_mid_fog_band = _make_band(mid, "MidGroundFog", mid_fog_texture(), MID_FOG_ALPHA)


func _build_front_fringe() -> void:
	var front := _rig_nodes.get(&"front") as Control
	if front == null or not is_instance_valid(front):
		return
	_front_fringe = _make_band(front, "FrontBottomFringe", front_fringe_texture(),
		FRONT_FRINGE_ALPHA)


## A band is a short fringe scrolled by hand instead of a plate tile: it never
## joins the rig's tile pool, so the recycling audit and the plate-tiling
## contract stay untouched (the same rule the V4-53 seam mist follows).
func _make_band(parent: Control, band_name: String, texture: Texture2D, alpha: float) -> Array:
	return [_make_band_sprite(parent, band_name, texture, alpha, 0)]


func _make_band_sprite(parent: Control, band_name: String, texture: Texture2D, alpha: float,
		index: int) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.name = band_name if index <= 0 else "%s_%d" % [band_name, index]
	sprite.texture = texture
	sprite.centered = false
	# V4-54: fringes are hand-drawn silhouettes, so they keep the same Nearest
	# sampling rule as the pixel-art characters and never smear into a blur.
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.modulate = Color(1.0, 1.0, 1.0, clampf(alpha, 0.0, 1.0))
	parent.add_child(sprite)
	return sprite


## Copies a band across the view at the texture's own aspect (never stretched),
## offsetting every copy by the layer's parallax rate.
func _sync_band(sprites: Array, parent: Control, rect: Rect2, rate: float) -> void:
	if parent == null or not is_instance_valid(parent) or sprites.is_empty():
		return
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return
	var first := sprites[0] as Sprite2D
	if first == null or not is_instance_valid(first):
		return
	var tex := first.texture
	if tex == null or tex.get_width() <= 0 or tex.get_height() <= 0:
		return
	var tex_size := Vector2(float(tex.get_width()), float(tex.get_height()))
	var copy_w := maxf(32.0, rect.size.y * (tex_size.x / tex_size.y))
	var copies := int(ceil((rect.size.x + copy_w) / copy_w)) + 1
	while sprites.size() < copies:
		sprites.append(_make_band_sprite(parent, str(first.name), tex, first.modulate.a,
			sprites.size()))
	var band_scale := Vector2(copy_w / tex_size.x, rect.size.y / tex_size.y)
	var off := fposmod(_scroll_x * rate, copy_w)
	for i in range(sprites.size()):
		var sprite := sprites[i] as Sprite2D
		if sprite == null or not is_instance_valid(sprite):
			continue
		sprite.visible = i < copies
		sprite.position = Vector2(rect.position.x - off + float(i) * copy_w, rect.position.y)
		sprite.scale = band_scale
	_raise_bands(sprites, parent)


## Pool growth appends fresh plate tiles to the rig, so the fringes are bounced
## back to the top of the draw list right after each layout pass.
func _raise_bands(sprites: Array, parent: Control) -> void:
	for entry in sprites:
		var band := entry as Sprite2D
		if band == null or not is_instance_valid(band) or band.get_parent() != parent:
			continue
		if band.get_index() != parent.get_child_count() - 1:
			parent.move_child(band, parent.get_child_count() - 1)


func _sync_mid_bands(view: Vector2) -> void:
	var mid := _rig_nodes.get(&"mid") as Control
	if mid == null or not is_instance_valid(mid):
		return
	_sync_band(_mid_root_band, mid, _mid_root_rect(view), MID_PARALLAX)
	_sync_band(_mid_fog_band, mid, _mid_fog_rect(view), MID_PARALLAX)


func _sync_front_fringe(view: Vector2) -> void:
	var front := _rig_nodes.get(&"front") as Control
	if front == null or not is_instance_valid(front):
		return
	_sync_band(_front_fringe, front, _front_fringe_rect(view), FRONT_PARALLAX)


## V4-54 sampling contract: hand-painted plates switch to Nearest only when the
## plate is scaled by a whole factor (1x, 2x, 3x …), where nearest sampling is
## lossless and crisp; a fractional scale stays LINEAR so the paintings do not
## alias. Pixel-art sprites (party, enemies, fringes) are Nearest everywhere.
func _rig_sampling_filter(kind: StringName) -> int:
	var view := _view_size()
	var baseline := _party_baseline(view)
	var tile_h := _tile_height(kind, view, baseline, _tile_y(kind, view, baseline))
	var plate_h := _rig_plate_height(kind)
	if tile_h <= 0.0 or plate_h <= 0.0:
		return CanvasItem.TEXTURE_FILTER_LINEAR
	var ratio := plate_h / tile_h
	var snapped := roundf(ratio)
	if snapped >= 1.0 and absf(ratio - snapped) <= 0.02 * snapped:
		return CanvasItem.TEXTURE_FILTER_NEAREST
	return CanvasItem.TEXTURE_FILTER_LINEAR


func _rig_sampling_name(kind: StringName) -> String:
	return "nearest" if _rig_sampling_filter(kind) == CanvasItem.TEXTURE_FILTER_NEAREST else "linear"


func _rig_plate_height(kind: StringName) -> float:
	var tex: Texture2D = null
	match kind:
		&"ground":
			tex = ground_strip_texture()
		&"far":
			tex = _plate_texture(FAR_PLATE_KEY)
		&"front":
			tex = _plate_texture(FRONT_PLATE_KEY)
		&"blend":
			tex = blend_strip_texture()
		_:
			tex = _plate_texture(_plate_key_for_slot(0))
	if tex != null and tex.get_height() > 0:
		return float(tex.get_height())
	return 0.0


func _apply_sampling_filter(kind: StringName, rig: Control) -> void:
	if rig == null or not is_instance_valid(rig):
		return
	var filter := _rig_sampling_filter(kind)
	for child in rig.get_children():
		var tile := child as TextureRect
		if tile == null:
			continue
		if tile.texture_filter != filter:
			tile.texture_filter = filter


## ---------- V4-54 procedural fringes ----------


## Alpha-blended write with horizontal wrap, so every fringe tiles seamlessly.
static func _band_blend_pixel(img: Image, x: int, y: int, src: Color) -> void:
	if img == null or src.a <= 0.0:
		return
	var height := img.get_height()
	if y < 0 or y >= height:
		return
	var width := img.get_width()
	if width <= 0:
		return
	var cx := posmod(x, width)
	var px := img.get_pixel(cx, y)
	var out_a := src.a + px.a * (1.0 - src.a)
	if out_a <= 0.001:
		img.set_pixel(cx, y, Color(0.0, 0.0, 0.0, 0.0))
		return
	var r := (src.r * src.a + px.r * px.a * (1.0 - src.a)) / out_a
	var g := (src.g * src.a + px.g * px.a * (1.0 - src.a)) / out_a
	var b := (src.b * src.a + px.b * px.a * (1.0 - src.a)) / out_a
	img.set_pixel(cx, y, Color(clampf(r, 0.0, 1.0), clampf(g, 0.0, 1.0), clampf(b, 0.0, 1.0),
		clampf(out_a, 0.0, 1.0)))


static func _band_stroke(img: Image, x0: int, y0: int, x1: int, y1: int, color: Color,
		thickness: int = 1) -> void:
	var steps := maxi(absi(x1 - x0), absi(y1 - y0))
	if steps <= 0:
		_band_blend_pixel(img, x0, y0, color)
		return
	for s in range(steps + 1):
		var t := float(s) / float(steps)
		var x := int(round(lerpf(float(x0), float(x1), t)))
		var y := int(round(lerpf(float(y0), float(y1), t)))
		for k in range(maxi(1, thickness)):
			_band_blend_pixel(img, x, y + k, color)


## One fern blade: outward and slightly bowed, so fronds fan out of the stem.
static func _band_blade(img: Image, x: int, y: int, dir: int, span: int, color: Color) -> void:
	for i in range(span + 1):
		var dx: int = dir * i
		var dy: int = -int(round(0.5 * float(i))) + int(round(0.05 * float(i * i)))
		_band_blend_pixel(img, x + dx, y + dy, color)


static func _band_ellipse(img: Image, cx: int, cy: int, rx: int, ry: int, color: Color) -> void:
	if img == null:
		return
	var rx_f := maxf(0.5, float(rx))
	var ry_f := maxf(0.5, float(ry))
	for dy in range(-ry, ry + 1):
		var ratio := float(dy) / ry_f
		var half := int(round(rx_f * sqrt(maxf(0.0, 1.0 - ratio * ratio))))
		for dx in range(-half, half + 1):
			_band_blend_pixel(img, cx + dx, cy + dy, color)


## Layer 3 texture: cool moss haze + fern stems with fronds + hanging vines +
## spreading surface roots + rubble, 512x128, transparent at both vertical edges.
static func blend_strip_texture() -> Texture2D:
	if _blend_strip_cache != null:
		return _blend_strip_cache
	var w := 512
	var h := 128
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x54B1E3
	# cool moss haze, strongest in the band's lower half and gone at both edges
	for x in range(w):
		var wave := 0.5 + 0.5 * sin(TAU * 5.0 * float(x) / float(w) + 0.6)
		for y in range(h):
			var t := float(y) / float(maxi(1, h - 1))
			var haze := pow(sin(PI * t), 1.15) * (0.14 + 0.20 * wave)
			_band_blend_pixel(img, x, y, Color(0.22, 0.31, 0.27, haze))
	for i in range(9):
		var stem_x := int((float(i) + 0.5) * float(w) / 9.0) + rng.randi_range(-8, 8)
		var stem_h := rng.randi_range(54, 108)
		var lean := rng.randi_range(-16, 16)
		_band_stroke(img, stem_x, h - 1, stem_x + lean, h - 1 - stem_h,
			Color(0.055, 0.11, 0.085, 0.86), 2)
		for b in range(rng.randi_range(5, 8)):
			var bt := (float(b) + 0.5) / 8.0
			var blade_y := h - 1 - int(float(stem_h) * bt)
			var blade_x := stem_x + int(float(lean) * bt)
			var span := int(round(11.0 * (1.0 - 0.55 * bt)))
			_band_blade(img, blade_x, blade_y, -1, span, Color(0.06, 0.12, 0.09, 0.78))
			_band_blade(img, blade_x, blade_y, 1, span, Color(0.06, 0.12, 0.09, 0.78))
	for v in range(3):
		var vine_y := int(float(h) * (0.30 + 0.17 * float(v)))
		var amp := rng.randf_range(3.0, 6.0)
		var phase := rng.randf_range(0.0, TAU)
		for x in range(w):
			var dy := int(round(amp * sin(TAU * 3.0 * float(x) / float(w) + phase)))
			_band_blend_pixel(img, x, vine_y + dy, Color(0.05, 0.10, 0.08, 0.52))
			_band_blend_pixel(img, x, vine_y + dy + 1, Color(0.05, 0.10, 0.08, 0.32))
	for r in range(4):
		var root_y := int(float(h) * rng.randf_range(0.72, 0.94))
		var root_x := rng.randi_range(0, w - 1)
		_band_stroke(img, root_x, root_y, root_x + rng.randi_range(80, 200),
			root_y + rng.randi_range(-6, 6), Color(0.10, 0.10, 0.07, 0.68), 2)
	for p in range(26):
		var pebble_x := rng.randi_range(0, w - 1)
		var pebble_y := int(float(h) * rng.randf_range(0.62, 0.98))
		var pebble_r := rng.randi_range(1, 3)
		_band_ellipse(img, pebble_x, pebble_y, pebble_r, maxi(1, pebble_r - 1),
			Color(0.20, 0.21, 0.19, 0.66))
	_blend_strip_cache = ImageTexture.create_from_image(img)
	return _blend_strip_cache


## Layer 2 texture: root fans hanging from the trees' base, moss clumps and
## rubble, with a vertical envelope so it never starts or stops on a hard line.
static func mid_root_texture() -> Texture2D:
	if _mid_root_cache != null:
		return _mid_root_cache
	var w := 256
	var h := 128
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x54C0DE
	for i in range(7):
		var root_x := int((float(i) + 0.5) * float(w) / 7.0) + rng.randi_range(-9, 9)
		var depth := rng.randi_range(46, 104)
		_band_stroke(img, root_x, 0, root_x + rng.randi_range(-24, 24), depth,
			Color(0.10, 0.12, 0.09, 0.82), 2)
		for b in range(rng.randi_range(3, 5)):
			_band_stroke(img, root_x, int(float(depth) * 0.45),
				root_x + rng.randi_range(-30, 30), depth + rng.randi_range(-10, 16),
				Color(0.11, 0.13, 0.10, 0.66), 1)
	for m in range(22):
		var moss_x := rng.randi_range(0, w - 1)
		var moss_y := int(float(h) * rng.randf_range(0.55, 0.98))
		var moss_r := rng.randi_range(3, 8)
		_band_ellipse(img, moss_x, moss_y, moss_r, maxi(2, moss_r - 2),
			Color(0.13, 0.20, 0.14, 0.55))
	for p in range(30):
		var pebble_x := rng.randi_range(0, w - 1)
		var pebble_y := int(float(h) * rng.randf_range(0.70, 1.0))
		var pebble_r := rng.randi_range(1, 3)
		_band_ellipse(img, pebble_x, pebble_y, pebble_r, maxi(1, pebble_r - 1),
			Color(0.22, 0.23, 0.21, 0.60))
	for x in range(w):
		for y in range(h):
			var t := float(y) / float(maxi(1, h - 1))
			var env := minf(smoothstep(0.0, 0.18, t), 1.0 - smoothstep(0.82, 1.0, t))
			var px := img.get_pixel(x, y)
			px.a *= env
			img.set_pixel(x, y, px)
	_mid_root_cache = ImageTexture.create_from_image(img)
	return _mid_root_cache


## Layer 2 haze: the 48-64px cool gradient that melts the mid plate's base into
## the road. Both ends stay transparent so the band has no visible border.
static func mid_fog_texture() -> Texture2D:
	if _mid_fog_cache != null:
		return _mid_fog_cache
	_mid_fog_cache = _gradient_texture(64, 64,
		PackedFloat32Array([0.0, 0.22, 0.55, 0.84, 1.0]),
		PackedColorArray([
			Color(0.29, 0.39, 0.35, 0.0),
			Color(0.32, 0.43, 0.38, 0.30),
			Color(0.35, 0.46, 0.41, 0.46),
			Color(0.30, 0.40, 0.36, 0.20),
			Color(0.25, 0.32, 0.29, 0.0),
		]), GradientTexture2D.FILL_LINEAR, Vector2(0, 0), Vector2(0, 1))
	return _mid_fog_cache


## Layer 5 texture: a dark base lip along the frame bottom, bush clusters and their
## fronds, so the road's lowest edge is wrapped in thicket instead of ending flat.
static func front_fringe_texture() -> Texture2D:
	if _front_fringe_cache != null:
		return _front_fringe_cache
	var w := 512
	var h := 96
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x54F2AE
	for x in range(w):
		var lip := 0.5 + 0.5 * sin(TAU * 7.0 * float(x) / float(w) + 0.9)
		for y in range(int(float(h) * 0.72), h):
			_band_blend_pixel(img, x, y, Color(0.035, 0.06, 0.05, 0.62 + 0.22 * lip))
	for c in range(11):
		var cx := int((float(c) + 0.35) * float(w) / 11.0) + rng.randi_range(-10, 10)
		var cr := rng.randi_range(14, 30)
		_band_ellipse(img, cx, h - int(float(cr) * 0.45), cr, int(float(cr) * 0.9),
			Color(0.04, 0.07, 0.055, 0.86))
		for f in range(rng.randi_range(2, 4)):
			_band_blade(img, cx + rng.randi_range(-4, 4), h - cr, -1 if f % 2 == 0 else 1,
				rng.randi_range(6, 14), Color(0.05, 0.09, 0.07, 0.75))
	_front_fringe_cache = ImageTexture.create_from_image(img)
	return _front_fringe_cache


## V4-54: the baked road plate gets a far-to-near light ramp (distant rows cool
## down, near rows keep their contrast) plus a periodic carved verge with grass
## tufts, so its top edge undulates instead of reading as a straight cut. Both the
## ramp and the profile are tile-periodic, so the strip still wraps seamlessly.
static func _decorate_ground_strip(img: Image) -> void:
	if img == null:
		return
	var w := img.get_width()
	var h := img.get_height()
	if w <= 0 or h <= 0:
		return
	var verge := PackedFloat32Array()
	verge.resize(w)
	for x in range(w):
		var edge := 0.0
		for k in range(4):
			edge += sin(TAU * float(GROUND_VERGE_FREQS[k]) * float(x) / float(w)
				+ GROUND_VERGE_PHASES[k]) * GROUND_VERGE_AMPS[k]
		verge[x] = clampf(GROUND_VERGE_BASE + edge, 0.0, float(h - 4))
	for y in range(h):
		var t := float(y) / float(maxi(1, h - 1))
		var dim := GROUND_FAR_DARKEN + (1.0 - GROUND_FAR_DARKEN) * smoothstep(0.0, 0.6, t)
		for x in range(w):
			var px := img.get_pixel(x, y)
			px.r = clampf(px.r * dim, 0.0, 1.0)
			px.g = clampf(px.g * dim * 1.02, 0.0, 1.0)
			px.b = clampf(px.b * dim + 0.02 * (1.0 - t), 0.0, 1.0)
			var top: float = verge[x]
			if float(y) < top:
				px.a = 0.0
			elif float(y) < top + GROUND_VERGE_SOFT:
				px.a *= (float(y) - top) / GROUND_VERGE_SOFT
			img.set_pixel(x, y, px)
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x6D2F19
	for i in range(40):
		var tuft_x := rng.randi_range(0, w - 1)
		var top_y := int(round(verge[tuft_x]))
		for b in range(rng.randi_range(2, 4)):
			var offset := rng.randi_range(-2, 2)
			for s in range(rng.randi_range(2, 5)):
				_band_blend_pixel(img, tuft_x + offset + int(float(s) / 2.5), top_y - 1 - s,
					Color(0.15, 0.19, 0.12, 0.50))
