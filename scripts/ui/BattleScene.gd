extends Control

signal navigate(screen_id: StringName)

const SKILL_CATALOG_DIR := "res://data/skills"
const SLOT_SCRAFT: int = -2
const SLOT_BASIC: int = -1
const HOVER_NONE: int = -99
const BASIC_ATTACK: Dictionary = {
	"cp_cost": 0,
	"cp_gain_on_hit": 15,
	"damage_ratio": 1.0,
	"stress_delta": 0,
	"overload_stress": 0,
	"shape": &"single",
	"radius": 1,
	"push_distance": 0,
	"delay_at": 0.0,
	"stun": false,
	"friendly_fire": false,
}

var session: GameSession
var board: GridBoard
var at_queue: ATQueue
var resolver: CombatResolver
var unit_states: Dictionary = {}
var skills: Array[Dictionary] = []
var s_craft: Dictionary = {}
var _skill_catalog: Dictionary = {}
var selected_skill_index: int = SLOT_BASIC  # -2 = S-Craft, -1 = basic attack, >=0 = battle skill
var active_actor: StringName = &""
var finished: bool = false
var battle_result: Dictionary = {}

var _banner_label: Label
var _status_label: Label
var _at_label: Label
var _at_bar: ATBar
var _roster_box: VBoxContainer
var _roster_rows: Dictionary = {}
var _skill_box: HBoxContainer
var _attack_button: Button
var _skill_buttons: Array[Button] = []
var _guard_button: Button
var _scraft_button: Button
## V4-49: test-only shortcut button (debug builds only) that wipes the enemy side.
var _debug_kill_button: Button
var _cell_views: Dictionary = {}
var _log_text: String = ""
var _log_label: Label
var _log_toggle: Button

## V4-19 batch2 art wiring: current-actor halfbody portrait (soft load by actor/job/apology state).
const HALFBODY_DIR := "res://assets/battle/halfbody/"
var _halfbody_rect: TextureRect
var _preview_label: Label
var _rng: RandomNumberGenerator

# V4-07: hover preview + combat FX moved into dedicated presentation modules.
# Legacy underscore properties remain readable/writable via _get/_set delegation
# so existing integration tests keep their exact contract.
var _preview: BattlePreviewController
var _fx: BattleFXLayer
var _fx_layer: Control

# O-03: round tracking. A round ends once every alive unit has completed one
# counted AT turn; S-Craft follow-up turns popped from the interrupt queue are
# extra actions and do not shorten the round.
var _round_acted: Dictionary = {}
var _active_turn_counts_in_round: bool = true

# T-20: final boss encounter state (null / empty for regular battles)
var boss_phase: BossPhaseController = null
var boss_id: StringName = &""
var _boss_counter_turn: bool = false

# V4-02: data-driven normal encounter currently loaded (empty during boss battles)
var encounter_id: StringName = &""
var _encounter_name: String = ""

# O-04: light-derived combat environment (dungeon light modifiers snapshot)
var _light_modifiers: Dictionary = {}


func _ready() -> void:
	_rng = RandomNumberGenerator.new()
	_rng.randomize()
	_preview = BattlePreviewController.new(self)
	if not EventBus.is_connected("combat_event", Callable(self, "_on_combat_event")):
		EventBus.combat_event.connect(Callable(self, "_on_combat_event"))
	_setup_combat()
	_build_ui()
	_begin_turn()
	_clear_target_preview()
	if not visibility_changed.is_connected(Callable(self, "_on_visibility_changed")):
		visibility_changed.connect(Callable(self, "_on_visibility_changed"))


## V4-07: legacy underscore state properties are delegated to the extracted
## preview/FX modules so existing tests and callers keep their exact contract.
const PREVIEW_PROPS := [
	"hovered_skill_index", "last_hovered_skill_index", "hovered_cell", "hover_at_tags",
	"preview_aoe_cells", "preview_range_cells", "preview_arrow", "preview_wall_damage", "preview_destination",
]
const FX_PROPS := [
	"damage_fx_count", "interrupt_fx_count", "hitstop_count", "shake_count", "last_fx_event",
	"hitstop_batch_running", "hitstop_active", "hitstop_pending_duration", "hitstop_pending_amplitude",
	"last_hitstop_duration", "paused_fx_tweens", "flash_overlays", "shake_origin", "shake_running",
	"shake_tween", "float_text_spawn_count", "last_float_text_cell", "crit_fx_count", "back_attack_fx_count",
	"duck_count", "last_duck_amount_db", "is_ducking",
]


func _get(property: StringName) -> Variant:
	var key := String(property).trim_prefix("_")
	if _preview != null and PREVIEW_PROPS.has(key):
		return _preview.get(key)
	if _fx != null and FX_PROPS.has(key):
		return _fx.get(key)
	return null


func _set(property: StringName, value: Variant) -> bool:
	var key := String(property).trim_prefix("_")
	if _preview != null and PREVIEW_PROPS.has(key):
		_preview.set(key, value)
		return true
	if _fx != null and FX_PROPS.has(key):
		_fx.set(key, value)
		return true
	return false



func reset_battle() -> void:
	_cancel_feedback_transients()
	for cell in _cell_views:
		(_cell_views[cell] as Button).reset_unit_visual()
	selected_skill_index = SLOT_BASIC
	_preview.reset_hover()
	active_actor = &""
	finished = false
	battle_result = {}
	_log_text = ""
	_setup_combat()
	_begin_turn()
	_clear_target_preview()
	_refresh_ui()


func _cancel_feedback_transients() -> void:
	if _fx != null:
		_fx.cancel_transients()


func _setup_combat() -> void:
	board = GridBoard.new(7, 3)
	at_queue = ATQueue.new()
	resolver = CombatResolver.new()
	unit_states.clear()
	skills.clear()
	s_craft = {}
	_round_acted.clear()
	_active_turn_counts_in_round = true
	boss_phase = null
	boss_id = &""
	encounter_id = &""
	_encounter_name = ""
	_boss_counter_turn = false
	_light_modifiers = {}
	if session != null and session.light_system != null:
		_light_modifiers = session.light_system.get_modifiers().duplicate()
	_load_skill_catalog()

	# O-04: forge facility adds party ATK (baseline Lv.1 = +0).
	var forge_atk := int(FacilitySystem.get_effects(GameState.get_cycle_state()).get("forge_atk_bonus", 0))
	if session != null:
		session.apply_job_talents(GameState.get_cycle_state(), false)
	for hero in session.roster:
		var copy := hero.duplicate()
		copy["atk"] = int(copy.get("atk", 10)) + forge_atk
		unit_states[copy["id"]] = copy

	# Dynamic party placement from actual roster: supports solo Kai or any future companions.
	# V4-03P (V4-03 residual #2): role-aware formation - the frontline hero takes the
	# centre front cell (1,1) and backline casters (e.g. Mingyue) start one tile behind
	# on (0,1), so the enemy "nearest target" AI hits the tank first instead of the
	# fragile caster. Pure logic lives in PartyFormation (RefCounted, no combat math).
	var preferred_cells: Dictionary = PartyFormation.assign_cells(session.roster)
	var used_cells: Dictionary = {}
	var placed_players: Array[StringName] = []
	for hero in session.roster:
		var uid := StringName(str(hero.get("id", "")))
		if uid == &"" or not unit_states.has(uid) or placed_players.has(uid):
			continue
		# V4-03P: a hero who fell in the previous battle must not stand on the board
		# as a corpse: enemies would waste attacks on an un-hittable nearest target
		# while the living ally is ignored. Downed heroes stay in unit_states (for
		# the dashboard / post-battle sync) but are neither placed nor queued.
		if int(unit_states[uid].get("hp", 0)) <= 0:
			continue
		var chosen := Vector2i(-1, -1)
		if preferred_cells.has(uid):
			var preferred: Vector2i = preferred_cells[uid]
			if not used_cells.has(preferred) and board.place_unit(uid, preferred):
				chosen = preferred
		if chosen.x < 0:
			for y in range(board.height):
				if chosen.x >= 0:
					break
				for x in range(mini(3, board.width)):
					var fallback_cell := Vector2i(x, y)
					if not used_cells.has(fallback_cell) and board.place_unit(uid, fallback_cell):
						chosen = fallback_cell
						break
		if chosen.x >= 0:
			used_cells[chosen] = true
			placed_players.append(uid)
	for uid in placed_players:
		at_queue.register_unit(uid, true, float(unit_states[uid]["speed"]))

	var pending_boss: StringName = session.pending_boss_id if session != null else &""
	if pending_boss != &"" and not BossPhaseController.get_boss_definition(pending_boss).is_empty():
		_setup_boss_encounter(pending_boss)
	else:
		_setup_normal_encounter()


## V4-02: normal encounters (enemies + terrain) come from data/encounters/encounters.json.
## `session.pending_encounter_id` selects the entry; empty/unknown falls back to the default
## baseline (`goblin_patrol`), which mirrors the legacy hard-coded encounter exactly.
## V4-03: units are scaled by party size (solo tier in `party_scaling`; 2-hero baseline = x1).
func _setup_normal_encounter() -> void:
	var pending := StringName(str(session.pending_encounter_id)) if session != null else &""
	var enc: Dictionary = EncounterTable.get_encounter(pending if pending != &"" else EncounterTable.default_id())
	encounter_id = StringName(str(enc.get("id", "")))
	_encounter_name = str(enc.get("name", ""))
	var party_size := session.roster.size() if session != null else 1
	for t in enc.get("terrain", []):
		board.set_terrain(t["cell"], int(t["type"]))
	for unit_def in EncounterTable.apply_scaling_to_units(enc.get("units", []), party_size):
		var uid := StringName(str(unit_def["id"]))
		var cell: Vector2i = unit_def["cell"]
		var state: Dictionary = unit_def.duplicate(true)
		state.erase("cell")
		unit_states[uid] = state
		board.place_unit(uid, cell)
		at_queue.register_unit(uid, false, float(state["speed"]))


## T-20: final boss encounter (boss + adds), driven by BossPhaseController.
## V4-02: boss battles keep the default encounter's terrain as the baseline layout.
## V4-03: boss + adds are scaled by party size (solo tier may drop one add / lower stats).
func _setup_boss_encounter(p_boss_id: StringName) -> void:
	for t in EncounterTable.default_terrain():
		board.set_terrain(t["cell"], int(t["type"]))
	boss_id = p_boss_id
	boss_phase = BossPhaseController.new(p_boss_id)
	var party_size := session.roster.size() if session != null else 1
	var scaled: Dictionary = EncounterTable.apply_scaling_to_boss(
		BossPhaseController.get_boss_definition(p_boss_id),
		BossPhaseController.get_boss_adds(p_boss_id),
		party_size
	)
	var def: Dictionary = scaled["boss"]
	var boss_uid := StringName(str(def["id"]))
	unit_states[boss_uid] = {
		"id": boss_uid,
		"name": str(def["name"]),
		"hp": int(def["hp"]),
		"max_hp": int(def["max_hp"]),
		"cp": 0,
		"stress": 0,
		"atk": int(def["atk"]),
		"speed": float(def["speed"]),
		"is_player": false,
	}
	board.place_unit(boss_uid, def["cell"])
	at_queue.register_unit(boss_uid, false, float(def["speed"]))
	for add in scaled["adds"]:
		var add_uid := StringName(str(add["id"]))
		var add_cell: Vector2i = add["cell"]
		var add_unit: Dictionary = add.duplicate(true)
		add_unit.erase("cell")
		unit_states[add_uid] = add_unit
		board.place_unit(add_uid, add_cell)
		at_queue.register_unit(add_uid, false, float(add_unit["speed"]))


func _load_skill_catalog() -> void:
	_skill_catalog.clear()
	var dir := DirAccess.open(SKILL_CATALOG_DIR)
	if dir == null:
		return
	for file in dir.get_files():
		if not file.ends_with(".tres"):
			continue
		var res: SkillData = load("%s/%s" % [SKILL_CATALOG_DIR, file])
		if res != null and res.id != &"":
			_skill_catalog[res.id] = res.to_spec()


func _sync_skills_for_actor() -> void:
	var resolved: Array[Dictionary] = []
	var actor: Dictionary = unit_states.get(active_actor, {})
	for sid in actor.get("skill_ids", []):
		var spec = _skill_catalog.get(StringName(str(sid)))
		if spec != null:
			resolved.append(spec)
	skills = resolved
	s_craft = {}
	var scraft_id := StringName(str(actor.get("s_craft_id", "")))
	if scraft_id != &"" and _skill_catalog.has(scraft_id):
		s_craft = _skill_catalog[scraft_id]


func _spec_for_slot(index: int) -> Dictionary:
	if index == SLOT_SCRAFT:
		return s_craft
	if index < 0:
		return BASIC_ATTACK
	if index < skills.size():
		return skills[index]
	return {}


## V4-01: party supplies (白饭) shared with CampResolver / session sidecar; never a new resource.
func _party_supplies() -> int:
	return session.get_supplies() if session != null else 0


func _init_skill_buttons() -> void:
	if _skill_box == null:
		return
	_attack_button = UiBuilder.add_button(_skill_box, "普通攻击 (0 CP / +15 CP)", Callable(self, "_on_basic_attack_selected"), "primary")
	UiTheme.style_battle_button(_attack_button, "primary", 13)
	_bind_skill_hover_target(_attack_button, -1)
	_skill_buttons.clear()
	for i in range(3):
		var btn := UiBuilder.add_button(_skill_box, "", Callable(self, "_on_skill_selected").bind(i))
		UiTheme.style_battle_button(btn, "normal", 13)
		_bind_skill_hover_target(btn, i)
		_skill_buttons.append(btn)


## V3-02 (O-02): disabled buttons (e.g. CP-insufficient skills) swallow hover in
## some Godot GUI paths. A transparent child Control with MOUSE_FILTER_PASS always
## receives mouse_entered/exited (even over a disabled Button) while letting clicks
## pass through to enabled buttons. Button.disabled itself stays untouched.
func _bind_skill_hover_target(btn: Button, index: int) -> void:
	btn.mouse_entered.connect(Callable(self, "_on_skill_hover").bind(index))
	btn.mouse_exited.connect(Callable(self, "_on_skill_unhover"))
	var catcher := Control.new()
	catcher.name = "HoverCatcher"
	catcher.mouse_filter = Control.MOUSE_FILTER_PASS
	btn.add_child(catcher)
	catcher.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	catcher.mouse_entered.connect(Callable(self, "_on_skill_hover").bind(index))
	catcher.mouse_exited.connect(Callable(self, "_on_skill_unhover"))


func _build_ui() -> void:
	var root := UiBuilder.make_root(self, 6)
	# Keep the opaque themed backdrop at child index 0 (behind FxLayer from .tscn).
	if root.get_parent() != null and root.get_parent().get_parent() is Control:
		move_child(root.get_parent().get_parent(), 0)
		UiTheme.style_battle_backdrop(root.get_parent().get_parent() as PanelContainer)

	# V4-12: layout = slim top HUD (banner + actor status) / thin AT timeline /
	# enlarged centre grid / compact bottom skill bar + roster. The battle log is
	# collapsed behind a toggle so no debug text wall competes with the board.
	var top_panel := PanelContainer.new()
	top_panel.add_theme_stylebox_override("panel", UiTheme.battle_panel_box(UiTheme.BATTLE_CRIMSON_EDGE, false, 1))
	root.add_child(top_panel)
	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 12)
	top_panel.add_child(top_row)
	_banner_label = Label.new()
	_banner_label.name = "BattleBanner"
	_banner_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiTheme.style_label(_banner_label, 16, UiTheme.GOLD)
	top_row.add_child(_banner_label)
	_status_label = Label.new()
	_status_label.name = "ActorStatus"
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status_label.clip_text = true
	_status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiTheme.style_label(_status_label, 12, UiTheme.MUTED)
	top_row.add_child(_status_label)

	_at_bar = ATBar.new()
	root.add_child(_at_bar)
	_at_label = _at_bar.summary_label

	_preview_label = Label.new()
	_preview_label.name = "PreviewHint"
	_preview_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview_label.custom_minimum_size = Vector2(0, 18)
	_preview_label.clip_text = true
	_preview_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiTheme.style_label(_preview_label, 12, UiTheme.GOLD)
	root.add_child(_preview_label)

	var unit_view: PackedScene = load("res://scenes/battle/UnitView.tscn")
	for y in range(board.height):
		var row := HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.size_flags_vertical = Control.SIZE_EXPAND_FILL
		row.add_theme_constant_override("separation", 5)
		root.add_child(row)
		for x in range(board.width):
			var cell := Vector2i(x, y)
			var view: Button = unit_view.instantiate()
			# Explicit Y order: lower grid rows draw above upper rows.
			view.z_index = y
			view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			view.size_flags_vertical = Control.SIZE_EXPAND_FILL
			view.pressed.connect(Callable(self, "_on_cell_pressed").bind(cell))
			view.cell_hovered.connect(Callable(self, "_on_cell_hover"))
			view.cell_unhovered.connect(Callable(self, "_on_cell_unhover"))
			row.add_child(view)
			_cell_views[cell] = view

	var command_panel := PanelContainer.new()
	command_panel.add_theme_stylebox_override("panel", UiTheme.battle_panel_box(UiTheme.BATTLE_COMMAND_EDGE, true, 1))
	var command_box := VBoxContainer.new()
	command_box.add_theme_constant_override("separation", 4)
	command_panel.add_child(command_box)
	root.add_child(command_panel)

	_skill_box = HBoxContainer.new()
	_skill_box.add_theme_constant_override("separation", 5)
	command_box.add_child(_skill_box)
	_sync_skills_for_actor()
	_init_skill_buttons()

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 5)
	_guard_button = _add_battle_button(actions, "防御蓄力 (+20 CP，推进 AT)", Callable(self, "_on_guard"), "ally")
	_scraft_button = _add_battle_button(actions, "S 技", Callable(self, "_on_scraft_selected"), "craft")
	_bind_skill_hover_target(_scraft_button, SLOT_SCRAFT)
	_add_battle_button(actions, "暂离现场", Callable(self, "_on_suspend_battle"), "normal")
	_add_battle_button(actions, "撤退", Callable(self, "_on_retreat"), "danger")
	# V4-49: test-only shortcut; kept out of release exports via OS.is_debug_build().
	_debug_kill_button = _add_battle_button(actions, "一键杀敌 (测试)", Callable(self, "_on_debug_kill_all"), "danger")
	_debug_kill_button.name = "DebugKillAllButton"
	_debug_kill_button.tooltip_text = "测试功能：立刻击杀场上全部敌人并按正常胜利结算"
	_debug_kill_button.visible = OS.is_debug_build()
	command_box.add_child(actions)

	# O-01: bottom dashboard fills the lower area of the battle screen.
	var lower := HBoxContainer.new()
	lower.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lower.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lower.add_theme_constant_override("separation", 8)
	root.add_child(lower)

	# V4-19: current-actor halfbody portrait panel on the far left of the dashboard.
	var half_panel := PanelContainer.new()
	half_panel.name = "HalfbodyPanel"
	half_panel.add_theme_stylebox_override("panel", UiTheme.battle_panel_box(UiTheme.BATTLE_EDGE, true, 1))
	lower.add_child(half_panel)
	_halfbody_rect = TextureRect.new()
	_halfbody_rect.name = "HalfbodyRect"
	_halfbody_rect.custom_minimum_size = Vector2(92, 114)
	_halfbody_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_halfbody_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_halfbody_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_halfbody_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	half_panel.add_child(_halfbody_rect)

	var roster_section := UiTheme.make_battle_section(lower, "小队态势 / 敌方情报", UiTheme.CYAN)
	_roster_box = VBoxContainer.new()
	_roster_box.add_theme_constant_override("separation", 2)
	_roster_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roster_section.add_child(_roster_box)

	var log_col := VBoxContainer.new()
	log_col.add_theme_constant_override("separation", 4)
	log_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lower.add_child(log_col)
	_log_toggle = _add_battle_button(log_col, "▸ 战斗记录", Callable(self, "_on_toggle_log"), "normal")
	_log_toggle.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	UiTheme.style_battle_button(_log_toggle, "normal", 12)
	_log_label = UiBuilder.add_label(log_col, "", 12)
	_log_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_log_label.clip_text = true
	_log_label.visible = false

	_fx_layer = get_node_or_null("FxLayer") as Control
	if _fx_layer == null:
		_fx_layer = Control.new()
		_fx_layer.name = "FxLayer"
		add_child(_fx_layer)
	_fx_layer.set_script(BattleFXLayer)
	_fx = _fx_layer as BattleFXLayer
	_fx.setup(self)
	_refresh_ui()


func _add_battle_button(parent: Control, text: String, callback: Callable, kind: String = "normal") -> Button:
	var button := UiBuilder.add_button(parent, text, callback, kind)
	UiTheme.style_battle_button(button, kind, 13)
	return button


func _on_toggle_log() -> void:
	if _log_label == null or _log_toggle == null:
		return
	_log_label.visible = not _log_label.visible
	_log_toggle.text = "▾ 战斗记录" if _log_label.visible else "▸ 战斗记录"


func refresh() -> void:
	_refresh_ui()


func _refresh_ui() -> void:
	if session == null or board == null:
		return
	var actor: Dictionary = unit_states.get(active_actor, {})
	var actor_name := str(actor.get("name", "—"))
	var role_text := str(actor.get("role_label", ""))
	var role_prefix := "[%s] " % role_text if role_text != "" else ""
	var light_tier := str(_light_modifiers.get("tier", "bright"))
	var crit_pct := int(round(float(_light_modifiers.get("player_crit_bonus", 0.0)) * 100.0))
	var enemy_stress_mult := float(_light_modifiers.get("enemy_stress_mult", 1.0))
	if _banner_label != null:
		var encounter := "终末守望者" if boss_id != &"" else (_encounter_name if _encounter_name != "" else "遭遇战")
		var phase_note := ""
		if boss_phase != null:
			phase_note = " · P%d" % int(boss_phase.phase)
		_banner_label.text = "战术指挥 · %s%s · 第 %d 轮" % [
			encounter, phase_note, int(at_queue._round_index) if at_queue != null else 1
		]
	var weak_note := ""
	if int(actor.get("tide_weak_rounds", 0)) > 0:
		weak_note = " · 示弱认错(%d)" % int(actor.get("tide_weak_rounds", 0))
	_status_label.text = "当前行动：%s%s（HP %d/%d · CP %d · 压力 %d%s）· 补给 %d · 光照 %s（暴击 %+d%% / 敌压 ×%.2f）" % [
		role_prefix, actor_name, int(actor.get("hp", 0)), int(actor.get("max_hp", 1)), int(actor.get("cp", 0)),
		int(actor.get("stress", 0)), weak_note, _party_supplies(), light_tier, crit_pct, enemy_stress_mult
	]

	_refresh_at_bar()

	for y in range(board.height):
		for x in range(board.width):
			var cell := Vector2i(x, y)
			var view: Button = _cell_views.get(cell)
			if view == null:
				continue
			var terrain := board.get_terrain(cell)
			var uid := board.get_unit_at(cell)
			var label := _terrain_glyph(terrain)
			var hp_ratio := 1.0
			var is_player := false
			var facing := Vector2i.RIGHT
			var job_id: StringName = &""
			var archetype: StringName = &""
			if uid != &"" and unit_states.has(uid):
				var u: Dictionary = unit_states[uid]
				facing = CombatResolver.get_facing(u)
				job_id = StringName(str(u.get("job_id", "")))
				archetype = StringName(str(u.get("archetype", "")))
				var facing_glyph := _dir_glyph(facing)
				var apology_state := uid == &"hero_2" and (bool(unit_states.get(uid, {}).get("tide_apology_state", false)) or int(unit_states.get(uid, {}).get("tide_weak_rounds", 0)) > 0)
				var tag := "·认错" if apology_state else ""
				label = "%s%s%s\nHP%d CP%d" % [str(u.get("name", uid)), tag, facing_glyph, int(u.get("hp", 0)), int(u.get("cp", 0))]
				var max_hp := maxi(1, int(u.get("max_hp", 1)))
				hp_ratio = float(int(u.get("hp", 0))) / float(max_hp)
				is_player = bool(u.get("is_player", false))
			view.z_index = cell.y
			view.setup(cell, label, uid == active_actor, is_player, hp_ratio, terrain, uid, facing, job_id, archetype, uid == &"hero_2" and (bool(unit_states.get(uid, {}).get("tide_apology_state", false)) or int(unit_states.get(uid, {}).get("tide_weak_rounds", 0)) > 0))
	_apply_target_preview()
	_refresh_dashboard()

	var player_turn := bool(actor.get("is_player", false)) and not finished
	var actor_cp := int(actor.get("cp", 0))
	if _attack_button != null:
		_attack_button.text = ("▶ " if selected_skill_index == SLOT_BASIC else "") + "普通攻击 (0 CP / +15 CP)"
		_attack_button.disabled = not player_turn
	if _guard_button != null:
		_guard_button.disabled = not player_turn
	if _scraft_button != null:
		if s_craft.is_empty():
			_scraft_button.text = "S 技：—"
			_scraft_button.disabled = true
			UiTheme.apply_lock_badge(_scraft_button, &"")
		else:
			var sc_cost := int(s_craft.get("cp_cost", 100))
			var sc_prefix := "▶ " if selected_skill_index == SLOT_SCRAFT else ""
			var sc_supply := int(s_craft.get("supplies_cost", 0))
			var sc_supply_note := (" / 粮%d" % sc_supply) if sc_supply > 0 else ""
			var sc_prep := TideResonanceSystem.prepare_skill(s_craft, _party_supplies())
			var sc_disabled := not player_turn or actor_cp < sc_cost or not bool(sc_prep.get("allowed", true))
			var sc_lock := ""
			var sc_badge: StringName = &""
			if player_turn and actor_cp < sc_cost:
				sc_lock = "（CP 不足 %d/%d）" % [actor_cp, sc_cost]
				sc_badge = &"cp"
			elif player_turn and not bool(sc_prep.get("allowed", true)):
				sc_lock = "（补给不足 %d/%d）" % [_party_supplies(), sc_supply]
				sc_badge = &"supply"
			_scraft_button.text = "%sS 技：%s (%d CP 插队%s)%s" % [
				sc_prefix, str(s_craft.get("name", s_craft.get("id", ""))), sc_cost, sc_supply_note, sc_lock
			]
			_scraft_button.tooltip_text = ("无法施放：" + sc_lock) if sc_lock != "" else ""
			_scraft_button.disabled = sc_disabled
			UiTheme.apply_lock_badge(_scraft_button, sc_badge)
	for i in range(_skill_buttons.size()):
		var btn: Button = _skill_buttons[i]
		if i >= skills.size():
			btn.text = "—"
			btn.disabled = true
			btn.tooltip_text = ""
			UiTheme.apply_lock_badge(btn, &"")
			continue
		var spec: Dictionary = skills[i]
		var prep := TideResonanceSystem.prepare_skill(spec, _party_supplies())
		var eff_spec: Dictionary = prep.get("spec", spec)
		var cost := int(eff_spec.get("cp_cost", 0))
		var affordable := actor_cp >= cost
		var allowed := bool(prep.get("allowed", true))
		var prefix := "▶ " if selected_skill_index == i else ""
		var supply_note := ""
		var supply_cost_raw := int(spec.get("supplies_cost", 0))
		if supply_cost_raw > 0:
			if bool(prep.get("downgraded", false)):
				supply_note = " / 粮%d→应急降格" % supply_cost_raw
			else:
				supply_note = " / 粮%d" % supply_cost_raw
		# V4-12: label the grey-out reason right on the skill chip (missing CP / supplies).
		var lock_note := ""
		var lock_kind: StringName = &""
		if player_turn:
			if not affordable:
				lock_note = "（CP 不足 %d/%d）" % [actor_cp, cost]
				lock_kind = &"cp"
			elif not allowed:
				lock_note = "（补给不足 %d/%d）" % [_party_supplies(), supply_cost_raw]
				lock_kind = &"supply"
		btn.text = "%s%s (CP %d / %s%s)%s" % [
			prefix, str(spec.get("name", spec.get("id", ""))), cost, str(spec.get("shape", "")), supply_note, lock_note
		]
		btn.tooltip_text = ("无法施放：" + lock_note) if lock_note != "" else ""
		btn.disabled = not player_turn or not affordable or not allowed
		UiTheme.apply_lock_badge(btn, lock_kind)

	if _log_label != null:
		# V4-12: collapsed log shows only the latest few entries (kept compact).
		var log_lines := _log_text.split("\n")
		_log_label.text = "选择行动后点击目标格；悬停技能可预览范围/推拉与 AT。\n" + "\n".join(log_lines.slice(0, 6))


## O-01: compact HP/CP/stress dashboard filling the battle screen's lower area.
func _refresh_dashboard() -> void:
	if _roster_box == null or unit_states.is_empty():
		return
	var order: Array[StringName] = []
	for uid in unit_states:
		if bool(unit_states[uid].get("is_player", false)):
			order.append(uid)
	for uid in unit_states:
		if not bool(unit_states[uid].get("is_player", false)):
			order.append(uid)
	order.sort_custom(func(a: StringName, b: StringName) -> bool:
		var ua: Dictionary = unit_states[a]
		var ub: Dictionary = unit_states[b]
		if bool(ua.get("is_player", false)) != bool(ub.get("is_player", false)):
			return bool(ua.get("is_player", false))
		return int(ua.get("hp", 0)) > int(ub.get("hp", 0))
	)
	# V4-03: prune rows left over from the previous battle (normal encounters use enemy_1..3,
	# boss battles replace them with boss_abyss_warden + adds), then keep combatant order.
	for stale_uid in _roster_rows.keys():
		if unit_states.has(stale_uid):
			continue
		var stale_row: Dictionary = _roster_rows[stale_uid]
		var stale_name: Label = stale_row.get("name", null) as Label
		if stale_name != null and stale_name.get_parent() != null:
			var stale_row_box: Node = stale_name.get_parent()
			if stale_row_box.get_parent() == _roster_box:
				_roster_box.remove_child(stale_row_box)
			stale_row_box.queue_free()
		_roster_rows.erase(stale_uid)
	var row_index := 0
	for uid in order:
		var row: Dictionary = _roster_rows.get(uid, {})
		if row.is_empty():
			row = _create_roster_row(uid)
			_roster_rows[uid] = row
		var row_name: Label = row.get("name", null) as Label
		if row_name != null and row_name.get_parent() != null and row_name.get_parent().get_parent() == _roster_box:
			_roster_box.move_child(row_name.get_parent(), row_index)
		row_index += 1
		var u: Dictionary = unit_states[uid]
		var hp := int(u.get("hp", 0))
		var max_hp := maxi(1, int(u.get("max_hp", 1)))
		var is_active := uid == active_actor
		var base_color := UiTheme.CYAN if bool(u.get("is_player", false)) else UiTheme.RED
		row["name"].text = "%s%s" % [str(u.get("name", uid)), " ▶" if is_active else ""]
		row["name"].add_theme_color_override("font_color", UiTheme.GOLD if is_active else base_color)
		row["stat"].text = "HP %d/%d · CP %d · 压 %d" % [
			hp, max_hp, int(u.get("cp", 0)), int(u.get("stress", 0))
		]
		row["stat"].add_theme_color_override("font_color", UiTheme.TEXT if is_active else UiTheme.MUTED)
		var bar: ProgressBar = row["bar"]
		bar.value = clampf(float(hp) / float(max_hp), 0.0, 1.0) * 100.0
		var fill := UiTheme.GREEN if bool(u.get("is_player", false)) else UiTheme.RED
		if hp <= max_hp * 0.3:
			fill = UiTheme.GOLD
		UiTheme.style_progress(bar, fill)
	_refresh_halfbody()


## V4-19 halfbody portrait: player actor wins, enemy turn falls back to first player unit, soft load.
func _refresh_halfbody() -> void:
	if _halfbody_rect == null:
		return
	var shown_uid := &""
	if active_actor != &"" and unit_states.has(active_actor) and bool(unit_states[active_actor].get("is_player", false)):
		shown_uid = active_actor
	else:
		for uid in unit_states:
			if bool(unit_states[uid].get("is_player", false)):
				shown_uid = uid
				break
	var tex := _halfbody_texture_for(shown_uid)
	_halfbody_rect.texture = tex
	_halfbody_rect.visible = tex != null


func _halfbody_texture_for(uid: StringName) -> Texture2D:
	var fname := ""
	if uid == &"hero_2":
		var tide: Dictionary = unit_states.get(uid, {})
		var apology := bool(tide.get("tide_apology_state", false)) or int(tide.get("tide_weak_rounds", 0)) > 0
		fname = "hero_2_apology.png" if apology else "hero_2.png"
	elif uid == &"hero_1":
		match JobTalentSystem.get_job_id(GameState.get_cycle_state()):
			&"mage":
				fname = "hero_1_mage.png"
			&"archer":
				fname = "hero_1_archer.png"
			_:
				fname = "hero_1.png"
	if fname.is_empty():
		return null
	var path := HALFBODY_DIR + fname
	if not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D


func _create_roster_row(uid: StringName) -> Dictionary:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var is_player := bool(unit_states.get(uid, {}).get("is_player", false))
	var name_label := UiBuilder.add_label(row, str(unit_states.get(uid, {}).get("name", uid)), 11,
		UiTheme.CYAN if is_player else UiTheme.RED)
	name_label.custom_minimum_size = Vector2(108, 0)
	name_label.size_flags_horizontal = Control.SIZE_FILL
	name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = 100.0
	bar.custom_minimum_size = Vector2(120, 8)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(bar)
	var stat_label := UiBuilder.add_label(row, "", 11, UiTheme.MUTED)
	stat_label.custom_minimum_size = Vector2(190, 0)
	stat_label.size_flags_horizontal = Control.SIZE_FILL
	stat_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_roster_box.add_child(row)
	return {"name": name_label, "bar": bar, "stat": stat_label}


## ---------- P1 T-16/T-17: hover preview (delegated to BattlePreviewController) ----------

func _refresh_at_bar() -> void:
	_preview.refresh_at_bar()


func _current_preview_skill_index() -> int:
	return _preview.current_preview_skill_index()


func _preview_at_tooltip() -> String:
	return _preview.preview_at_tooltip()


func _compute_hover_at_tags(order: Array[Dictionary]) -> Dictionary:
	return _preview.compute_hover_at_tags(order)


func _build_preview_queue() -> ATQueue:
	return _preview.build_preview_queue()


func _add_at_tag(tags: Dictionary, uid: StringName, tag: String) -> void:
	_preview.add_at_tag(tags, uid, tag)


func _on_skill_hover(index: int) -> void:
	_preview.on_skill_hover(index)


func _on_skill_unhover() -> void:
	_preview.on_skill_unhover()


func _on_cell_hover(cell: Vector2i) -> void:
	_preview.on_cell_hover(cell)


func _on_cell_unhover(cell: Vector2i) -> void:
	_preview.on_cell_unhover(cell)


func _apply_target_preview() -> void:
	_preview.apply_target_preview()


func _clear_target_preview() -> void:
	_preview.clear_target_preview()


func _preview_displacement(unit_id: StringName, step_dir: Vector2i, distance: int, mode: StringName) -> Dictionary:
	return _preview.preview_displacement(unit_id, step_dir, distance, mode)


func _preview_qualifies_knock(unit_id: StringName, cell: Vector2i, origin: Vector2i, spec: Dictionary, moved: int) -> bool:
	return _preview.preview_qualifies_knock(unit_id, cell, origin, spec, moved)


func _estimate_moved_tiles(unit_id: StringName, cell: Vector2i, origin: Vector2i, spec: Dictionary) -> int:
	return _preview.estimate_moved_tiles(unit_id, cell, origin, spec)


func _dir_glyph(dir: Vector2i) -> String:
	return BattlePreviewController.dir_glyph(dir)


## ---------- P1 T-18: combat FX (delegated to BattleFXLayer) ----------

func _on_combat_event(ev: Dictionary) -> void:
	_fx.on_combat_event(ev)


func _at_safe_bottom_local() -> float:
	return _fx.at_safe_bottom_local()


func _spawn_float_text(cell: Vector2i, text: String, color: Color, font_size: int, kind: StringName = &"damage") -> void:
	_fx.spawn_float_text(cell, text, color, font_size, kind)


func _spawn_banner(text: String) -> void:
	_fx.spawn_banner(text)


func _flash_target_cell(cell: Vector2i) -> void:
	_fx.flash_target_cell(cell)


func _restore_flash_cells() -> void:
	_fx.restore_flash_cells()


func _trigger_hitstop(duration: float, amplitude: float) -> void:
	_fx.trigger_hitstop(duration, amplitude)


func _run_hitstop_batch() -> void:
	_fx.run_hitstop_batch()


func _start_shake(amplitude: float) -> void:
	_fx.start_shake(amplitude)


func _on_shake_finished() -> void:
	_fx.on_shake_finished()


func _run_hitstop_shake(duration: float, amplitude: float) -> void:
	# Kept for compatibility: delegates to the batch hitstop scheduler.
	_fx.run_hitstop_shake(duration, amplitude)


func _on_visibility_changed() -> void:
	if visible or board == null or at_queue == null:
		return
	# Leaving the battle screen drops stale hover state so returning never shows
	# a mismatched AT preview or stale AoE ring from a previous screen.
	_preview.reset_hover()
	_refresh_at_bar()


func _terrain_glyph(t: int) -> String:
	match t:
		GridBoard.TerrainType.WALL:
			return "墙"
		GridBoard.TerrainType.COVER:
			return "掩体"
		GridBoard.TerrainType.HAZARD_FIRE:
			return "火焰"
		GridBoard.TerrainType.HAZARD_SPIKE:
			return "尖刺"
		_:
			return "·"


func _begin_turn() -> void:
	if finished:
		return
	var next := at_queue.advance_to_next_actor()
	if next.is_empty():
		_end_battle(false)
		return
	active_actor = StringName(str(next["unit_id"]))
	var turn_type := str(next.get("type", "normal"))
	# V4-05: distinct S-Craft insertion cue when the AT queue grants a special turn.
	if turn_type == "s_craft":
		var audio := get_node_or_null("/root/AudioManager")
		if audio != null:
			audio.call("play_sfx", &"s_craft")
	_active_turn_counts_in_round = turn_type != "s_craft"
	_boss_counter_turn = turn_type == "s_craft" and active_actor == boss_id
	if not unit_states.has(active_actor) or int(unit_states[active_actor].get("hp", 0)) <= 0:
		at_queue.set_alive(active_actor, false)
		_begin_turn()
		return
	selected_skill_index = SLOT_BASIC
	_preview.hovered_skill_index = HOVER_NONE
	_preview.last_hovered_skill_index = HOVER_NONE
	_preview.hover_at_tags.clear()
	var turn_view: Button = _cell_views.get(board.get_unit_cell(active_actor))
	if turn_view != null and turn_view.get("pixel_stage") != null:
		if (turn_view.get("pixel_stage") as PixelUnitSprite).anim_state == &"defense":
			turn_view.play_unit_state(&"idle")
	_sync_skills_for_actor()
	if bool(unit_states[active_actor].get("is_player", false)):
		_refresh_ui()
	elif turn_type == "cast_resolve":
		# V4-10 (O-07/O-08): enemy caster resolves its telegraphed spell.
		_resolve_enemy_cast(StringName(str(next.get("skill_id", ""))), next.get("target_cell", Vector2i(-1, -1)))
	else:
		_enemy_turn()


## V4-10 (O-07/O-08): resolve the caster spell whose chant completed this turn.
func _resolve_enemy_cast(spell_id: StringName, target_cell: Vector2i) -> void:
	var spell: Dictionary = EnemyIntentSystem.get_spell(spell_id)
	if spell.is_empty() or not board.is_in_bounds(target_cell):
		_enemy_turn()
		return
	var actor: Dictionary = unit_states.get(active_actor, {})
	_append_log("%s 完成「%s」的吟唱！" % [str(actor.get("name", active_actor)), str(spell.get("name", spell_id))])
	_execute_action(active_actor, spell, target_cell)


func _enemy_turn() -> void:
	# V4-03P: nearest living hero; equal distance prefers the sturdier frontliner;
	# dead heroes are skipped (shared pure rule in PartyFormation).
	var target_cell: Vector2i = PartyFormation.pick_enemy_target(
		board.get_unit_cell(active_actor), board._occupants, unit_states
	)
	if target_cell.x < 0:
		# V4-03P: no living hero left to hit -> defeat (was wrongly treated as victory).
		_end_battle(false)
		return
	# Boss AI stays on BossPhaseController (phase-scaled attacks / counters).
	if active_actor == boss_id and boss_phase != null:
		var boss_spec: Dictionary = boss_phase.boss_action_spec(BASIC_ATTACK, _boss_counter_turn)
		if _boss_counter_turn:
			_append_log("%s 发动反制插队！（%s）" % [str(unit_states[active_actor].get("name", active_actor)), boss_phase.describe_counter_rule()])
		_boss_counter_turn = false
		_execute_action(active_actor, boss_spec, target_cell)
		return
	# V4-10 (O-07/O-08): per-archetype enemy AI (pure EnemyIntentSystem).
	var actor: Dictionary = unit_states.get(active_actor, {})
	var intent: Dictionary = EnemyIntentSystem.choose_intent(actor)
	var actor_name := str(actor.get("name", active_actor))
	if str(intent.get("kind", "attack")) == &"cast":
		var spell_id := StringName(str(intent.get("id", "")))
		var start_at := float(intent.get("cast_start_at", EnemyIntentSystem.CASTER_CAST_START_AT))
		at_queue.begin_cast(active_actor, spell_id, target_cell, start_at)
		_append_log("%s 开始吟唱「%s」……（读条中：击退 2 格或眩晕可打断）" % [actor_name, str(intent.get("label", spell_id))])
		_refresh_ui()
		_begin_turn()
		return
	var action_spec: Dictionary = intent.get("spec", BASIC_ATTACK)
	var intent_id := StringName(str(intent.get("id", "")))
	if intent_id != &"basic":
		_append_log("%s 发动「%s」%s" % [actor_name, str(intent.get("label", "攻击")), str(intent.get("suffix", ""))])
	_execute_action(active_actor, action_spec, target_cell)


func _on_skill_selected(index: int) -> void:
	if index < 0 or index >= skills.size():
		return
	var actor: Dictionary = unit_states.get(active_actor, {})
	var prep := TideResonanceSystem.prepare_skill(skills[index], _party_supplies())
	if not bool(prep.get("allowed", true)):
		_append_log("补给不足，无法施放「%s」（需要 %d 补给，当前 %d）。" % [
			str(skills[index].get("name", skills[index].get("id", ""))),
			int(skills[index].get("supplies_cost", 0)), _party_supplies()
		])
		_refresh_ui()
		return
	var eff_spec: Dictionary = prep.get("spec", skills[index])
	if int(actor.get("cp", 0)) < int(eff_spec.get("cp_cost", 0)):
		_append_log("CP 不足，无法选择该技能。")
		_refresh_ui()
		return
	selected_skill_index = index
	_preview.last_hovered_skill_index = HOVER_NONE
	var audio := get_node_or_null("/root/AudioManager")
	if audio != null:
		audio.call("play_sfx", &"ui_click")
	_refresh_ui()


func _on_basic_attack_selected() -> void:
	selected_skill_index = SLOT_BASIC
	_preview.last_hovered_skill_index = HOVER_NONE
	_refresh_ui()


func _on_scraft_selected() -> void:
	if s_craft.is_empty():
		return
	if not bool(unit_states.get(active_actor, {}).get("is_player", false)):
		return
	var actor: Dictionary = unit_states[active_actor]
	var sc_prep := TideResonanceSystem.prepare_skill(s_craft, _party_supplies())
	if not bool(sc_prep.get("allowed", true)):
		_append_log("补给不足，无法施放 S 技「%s」（需要 %d 补给，当前 %d）。" % [
			str(s_craft.get("name", "S 技")), int(s_craft.get("supplies_cost", 0)), _party_supplies()
		])
		_refresh_ui()
		return
	var cost := int(s_craft.get("cp_cost", 100))
	if int(actor.get("cp", 0)) < cost:
		_append_log("S 技「%s」需要 %d CP（当前 %d）。" % [
			str(s_craft.get("name", "S 技")), cost, int(actor.get("cp", 0))
		])
		_refresh_ui()
		return
	selected_skill_index = SLOT_SCRAFT
	_refresh_ui()


func _on_guard() -> void:
	if finished or active_actor == &"":
		return
	if not bool(unit_states.get(active_actor, {}).get("is_player", false)):
		return
	var actor: Dictionary = unit_states[active_actor]
	actor["cp"] = mini(100, int(actor.get("cp", 0)) + 20)
	_append_log("%s 防御蓄力，CP 恢复至 %d。" % [str(actor.get("name", active_actor)), int(actor["cp"])])
	var guard_view: Button = _cell_views.get(board.get_unit_cell(active_actor))
	if guard_view != null:
		guard_view.play_unit_state(&"defense")
	at_queue.consume_turn(active_actor)
	if _count_side(true) == 0:
		_end_battle(false)
	elif _count_side(false) == 0:
		_end_battle(true)
	else:
		_finish_turn_round_tracking()
		_begin_turn()
	_refresh_ui()


func _on_cell_pressed(cell: Vector2i) -> void:
	if finished or active_actor == &"":
		return
	if not bool(unit_states.get(active_actor, {}).get("is_player", false)):
		return
	var spec: Dictionary = _spec_for_slot(selected_skill_index)
	if spec.is_empty():
		return
	_clear_target_preview()
	_execute_action(active_actor, spec, cell)


func _execute_action(attacker_id: StringName, skill_spec: Dictionary, target_cell: Vector2i) -> void:
	# V4-01: supply gate / downgrade / overdraft resolved in the tuning layer (core math untouched).
	var prep := TideResonanceSystem.prepare_skill(skill_spec, _party_supplies())
	if not bool(prep.get("allowed", true)):
		_append_log("%s 无法施放「%s」：补给不足（需要 %d，当前 %d）。" % [
			str(unit_states.get(attacker_id, {}).get("name", attacker_id)),
			str(skill_spec.get("name", skill_spec.get("id", ""))),
			int(skill_spec.get("supplies_cost", 0)), _party_supplies()
		])
		_refresh_ui()
		return
	var supply_charged := int(prep.get("supplies_cost", 0))
	var supply_downgraded := bool(prep.get("downgraded", false))
	var supply_overdraft := bool(prep.get("overdraft", false))
	if supply_downgraded:
		skill_spec = prep.get("spec", skill_spec)

	var used_s_craft_interrupt := false
	if bool(skill_spec.get("allow_interrupt_queue", false)):
		if int(unit_states[attacker_id].get("cp", 0)) < 100:
			_append_log("S-Craft 需要 100 CP。")
			return
		if not at_queue.request_s_craft_interrupt(attacker_id):
			_append_log("本回合插队次数已用尽。")
			return
		used_s_craft_interrupt = true
		if _fx != null: _fx.on_s_craft_burst()

	var outcome := resolver.resolve_action(attacker_id, skill_spec, target_cell, board, at_queue, unit_states, _rng, _env_for_attacker(attacker_id))
	if not bool(outcome["ok"]):
		var reason := str(outcome.get("reason", ""))
		if reason == "insufficient_cp":
			reason = "CP 不足（需要 %d，当前 %d）" % [
				int(skill_spec.get("cp_cost", 0)), int(unit_states[attacker_id].get("cp", 0))
			]
		_append_log("行动失败：%s" % reason)
		_refresh_ui()
		return

	# V4-01: charge party supplies after a successful resolve; sync tide weak/apology states.
	var acted_name := str(unit_states.get(attacker_id, {}).get("name", attacker_id))
	if supply_charged > 0 and session != null:
		session.set_supplies(maxi(0, session.get_supplies() - supply_charged))
	var supplies_after := _party_supplies()
	if supply_downgraded:
		_append_log("补给不足，%s 的「%s」自动降格为低耗应急共鸣。" % [acted_name, str(skill_spec.get("name", ""))])
	elif supply_overdraft:
		_append_log("%s 强开「%s」透支补给（剩余白饭耗尽）！" % [acted_name, str(skill_spec.get("name", ""))])
	var attacker_is_tide := TideResonanceSystem.is_tide_sorceress(attacker_id, unit_states.get(attacker_id, {}))
	var cp_spent := int(skill_spec.get("cp_cost", 0))
	if attacker_is_tide:
		unit_states[attacker_id]["tide_last_cp_spent"] = cp_spent
		if int(unit_states[attacker_id].get("hp", 0)) > 0:
			var weak_rounds := TideResonanceSystem.weak_rounds_for(supplies_after, supply_overdraft)
			if weak_rounds > 0:
				var bond_lv := TideResonanceSystem.bond_level(GameState.get_cycle_state())
				var ap := TideResonanceSystem.apply_apology(unit_states[attacker_id], &"overdraft" if supply_overdraft else &"low_supplies", bond_lv, _rng)
				_append_log("%s 进入示弱认错态（%d 回合）：%s" % [acted_name, weak_rounds, str(ap["line"])])
				_spawn_float_text(board.get_unit_cell(attacker_id), TideResonanceSystem.APOLOGY_LABEL, BattleFXLayer.FLOAT_KINDS[&"supply"]["color"], 15, &"supply")

	var ally_relief := int(skill_spec.get("ally_stress_relief", 0))
	if ally_relief > 0:
		for uid in unit_states:
			var ally: Dictionary = unit_states[uid]
			if bool(ally.get("is_player", false)) and int(ally.get("hp", 0)) > 0:
				var before_stress := int(ally.get("stress", 0))
				ally["stress"] = maxi(0, before_stress - ally_relief)
				var relieved := before_stress - int(ally["stress"])
				if relieved > 0:
					_spawn_float_text(board.get_unit_cell(uid), "稳压 -%d" % relieved, BattleFXLayer.FLOAT_KINDS[&"supply"]["color"], 14, &"supply")
		_append_log("%s 共鸣稳压：全队压力 -%d。" % [acted_name, ally_relief])

	_clear_target_preview()
	# V3-03: drive attacker animation (arts / cast_time -> cast, otherwise attack).
	var attacker_view: Button = _cell_views.get(board.get_unit_cell(attacker_id))
	if attacker_view != null:
		var is_arts := str(skill_spec.get("kind", "skill")) == "arts" or float(skill_spec.get("cast_time_at", 0.0)) > 0.0
		attacker_view.play_unit_state(&"cast" if is_arts else &"attack")
	var events: Array[Dictionary] = outcome["events"]
	events = TideResonanceSystem.amplify_weak_damage(events, unit_states, TideResonanceSystem.TIDE_HERO_ID)
	outcome["events"] = events
	for ev in events:
		if ev.has("unit_id"):
			ev["fx_cell"] = board.get_unit_cell(StringName(str(ev["unit_id"])))
		elif ev.has("target_id"):
			ev["fx_cell"] = board.get_unit_cell(StringName(str(ev["target_id"])))
	var displaced_targets: Array[StringName] = []
	for ev in events:
		EventBus.combat_event.emit(ev)
		if ev["type"] == &"downed":
			var uid: StringName = ev["unit_id"]
			var down_view: Button = _cell_views.get(board.get_unit_cell(uid))
			if down_view != null:
				down_view.play_unit_state(&"hurt-death", true, true)
			board.remove_unit(uid)
			at_queue.set_alive(uid, false)
			_append_log("%s 倒下。" % str(unit_states[uid].get("name", uid)))
		elif ev["type"] == &"damage":
			var dmg_uid := StringName(str(ev["unit_id"]))
			if unit_states.has(dmg_uid) and int(unit_states[dmg_uid].get("hp", 0)) > 0:
				var hurt_view: Button = _cell_views.get(board.get_unit_cell(dmg_uid))
				if hurt_view != null:
					hurt_view.play_unit_state(&"hurt")
		if ev["type"] == &"displaced" and ev.has("target_id"):
			displaced_targets.append(StringName(str(ev["target_id"])))
		if ev["type"] == &"damage":
			var dmg_suffix := ""
			if bool(ev.get("back_attack", false)):
				dmg_suffix += "（背击）"
			if bool(ev.get("crit", false)):
				dmg_suffix += "（暴击）"
			if bool(ev.get("weak_amplified", false)):
				dmg_suffix += "（示弱承伤）"
			_append_log("%s 受到 %d 点伤害（HP %d）%s" % [
				str(unit_states.get(ev["unit_id"], {}).get("name", ev["unit_id"])),
				int(ev["amount"]), int(ev["hp"]), dmg_suffix
			])
		elif ev["type"] == &"delay_capped":
			_append_log("%s 的延迟已达单场上限（%d 次），本次不再推迟 AT。" % [
				str(unit_states.get(ev["target_id"], {}).get("name", ev["target_id"])),
				ATQueue.MAX_DELAY_PER_TARGET
			])
		elif ev["type"] == &"cast_interrupted":
			var interrupted_uid := StringName(str(ev.get("target_id", "")))
			_append_log("%s 的读条被打断！" % str(unit_states.get(interrupted_uid, {}).get("name", interrupted_uid)))
			if not bool(unit_states.get(interrupted_uid, {}).get("is_player", false)):
				# V4-10 (O-08): enemy caster's chant was cancelled — next action is a weak jab.
				EnemyIntentSystem.on_cast_interrupted(unit_states[interrupted_uid])
				_append_log("%s 的吟唱被打断，下一动只能反噬！" % str(unit_states.get(interrupted_uid, {}).get("name", interrupted_uid)))
			if TideResonanceSystem.is_tide_sorceress(interrupted_uid, unit_states.get(interrupted_uid, {})):
				var tide_unit: Dictionary = unit_states[interrupted_uid]
				var spent := int(tide_unit.get("tide_last_cp_spent", 0))
				var refund := TideResonanceSystem.refund_cp(tide_unit, spent, TideResonanceSystem.INTERRUPT_CP_REFUND_RATIO)
				tide_unit["tide_last_cp_spent"] = 0
				TideResonanceSystem.apply_apology(tide_unit, &"cast_interrupted", TideResonanceSystem.bond_level(GameState.get_cycle_state()), _rng)
				if refund > 0:
					_append_log("%s 读条被断触发认错，返还 %d CP（现 %d）。" % [
						str(tide_unit.get("name", interrupted_uid)), refund, int(tide_unit.get("cp", 0))
					])
				_spawn_float_text(board.get_unit_cell(interrupted_uid), TideResonanceSystem.APOLOGY_LABEL, BattleFXLayer.FLOAT_KINDS[&"supply"]["color"], 15, &"supply")
		elif ev["type"] == &"stress_break":
			_append_log("%s 压力检定：%s" % [
				str(unit_states.get(ev["unit_id"], {}).get("name", ev["unit_id"])),
				str(ev["state"])
			])
	for move_uid in displaced_targets:
		if unit_states.has(move_uid) and int(unit_states[move_uid].get("hp", 0)) > 0:
			var run_view: Button = _cell_views.get(board.get_unit_cell(move_uid))
			if run_view != null:
				run_view.play_unit_state(&"run")

	if boss_phase != null:
		_update_boss_phase()
		if used_s_craft_interrupt and attacker_id != boss_id:
			_try_boss_counter_interrupt()
	# V4-10: advance per-unit enemy AI cadence after a resolved enemy action.
	if not bool(unit_states.get(attacker_id, {}).get("is_player", false)):
		EnemyIntentSystem.record_action(unit_states[attacker_id])

	at_queue.consume_turn(attacker_id)
	# V4-01: 潮汐共鸣 — 补给充足时溟月施法 / 调律后行动条微幅加速（羁绊 Lv.3 解锁共鸣残响）。
	if attacker_is_tide and int(unit_states[attacker_id].get("hp", 0)) > 0 and TideResonanceSystem.is_supply_sufficient(_party_supplies()):
		var bond_lv_now := TideResonanceSystem.bond_level(GameState.get_cycle_state())
		var haste_at := TideResonanceSystem.cast_haste_at(bond_lv_now)
		if at_queue.apply_haste_progress(attacker_id, haste_at):
			var echo_note := "（共鸣残响）" if TideResonanceSystem.is_echo_unlocked(GameState.get_cycle_state()) else ""
			_append_log("%s 潮汐共鸣：补给充足，行动条推进 +%.0f AT%s。" % [acted_name, haste_at, echo_note])
	if _count_side(true) == 0:
		_end_battle(false)
	elif _count_side(false) == 0:
		_end_battle(true)
	else:
		_finish_turn_round_tracking()
		_begin_turn()


func _count_side(is_player: bool) -> int:
	var count := 0
	for uid in unit_states:
		var u: Dictionary = unit_states[uid]
		if bool(u.get("is_player", false)) == is_player and int(u.get("hp", 0)) > 0:
			count += 1
	return count


## O-03: closes the current round once every alive unit has finished one counted
## AT turn, calling ATQueue.start_round_reset() so the 1-per-round S-Craft
## interrupt cap and the round counter actually advance during play.
func _finish_turn_round_tracking() -> void:
	if not _active_turn_counts_in_round:
		return
	_round_acted[active_actor] = true
	var alive := 0
	var all_acted := true
	for uid in unit_states:
		if int(unit_states[uid].get("hp", 0)) <= 0:
			continue
		alive += 1
		if not _round_acted.has(uid):
			all_acted = false
	if alive > 0 and all_acted:
		_round_acted.clear()
		at_queue.start_round_reset()
		for uid in unit_states:
			var tide_u: Dictionary = unit_states[uid]
			if int(tide_u.get("tide_weak_rounds", 0)) > 0 and TideResonanceSystem.tick_weak_round(tide_u):
				_append_log("%s 的示弱认错态消退。" % str(tide_u.get("name", uid)))
		if boss_phase != null:
			boss_phase.on_round_reset()


## T-20: syncs the boss phase controller with the boss's current HP and applies
## phase-entry effects (log, P3 forced interrupt).
func _update_boss_phase() -> void:
	if boss_phase == null or not unit_states.has(boss_id):
		return
	var boss_unit: Dictionary = unit_states[boss_id]
	if int(boss_unit.get("hp", 0)) <= 0:
		return
	var res: Dictionary = boss_phase.evaluate_phase(int(boss_unit.get("hp", 0)), int(boss_unit.get("max_hp", 1)))
	if not bool(res.get("changed", false)):
		return
	var entered := int(res.get("entered_phase", 1))
	var bname := str(boss_unit.get("name", boss_id))
	match entered:
		2:
			_append_log("%s 进入第 2 阶段：反制玩家的 S 技插队（每回合 1 次）。" % bname)
		3:
			_append_log("%s 进入第 3 阶段：终末反制！攻击提升并强制插队。" % bname)
		_:
			pass
	if bool(res.get("force_interrupt", false)):
		if at_queue.request_s_craft_interrupt(boss_id, true):
			_append_log("%s 强制插队！" % bname)


## T-20: after a player S-Craft interrupt resolves, the boss may counter-interrupt
## by queueing itself with the boss override (ignores the team per-round cap).
func _try_boss_counter_interrupt() -> void:
	if boss_phase == null or boss_id == &"" or not unit_states.has(boss_id):
		return
	if int(unit_states[boss_id].get("hp", 0)) <= 0:
		return
	if not boss_phase.can_counter_interrupt():
		return
	if bool(at_queue.get_entry_snapshot(boss_id).get("s_craft_queued", false)):
		boss_phase.consume_counter_interrupt()
		return
	if not at_queue.request_s_craft_interrupt(boss_id, true):
		return
	boss_phase.consume_counter_interrupt()
	_append_log("%s 反制插队：立刻还击！" % str(unit_states[boss_id].get("name", boss_id)))


## Job talent crit bonus applies ONLY to Kai's actions (never leaks to party via shared env).
func _env_for_attacker(attacker_id: StringName) -> Dictionary:
	if attacker_id != &"hero_1" or not unit_states.has(attacker_id):
		return _light_modifiers
	var job_id := StringName(str((unit_states[attacker_id] as Dictionary).get("job_id", "warrior")))
	var crit := JobTalentSystem.crit_bonus_for(GameState.get_cycle_state(), job_id)
	if crit <= 0.0:
		return _light_modifiers
	var env: Dictionary = _light_modifiers.duplicate()
	env["player_crit_bonus"] = clampf(float(env.get("player_crit_bonus", 0.0)) + crit, 0.0, 1.0)
	return env


func _end_battle(victory: bool) -> void:
	if finished:
		return
	finished = true
	battle_result = {"victory": victory, "rounds": at_queue._round_index}
	if boss_id != &"":
		battle_result["boss_id"] = boss_id
	battle_result["light_tier"] = str(_light_modifiers.get("tier", "bright"))
	# V3-06: no defeat gold and no repeat loot on the same cleared node -> no farm loop.
	var cycle_num := int(GameState.get_cycle_state().cycle_number)
	var loot: Dictionary = session.claim_battle_loot(victory, boss_id, session.current_node, cycle_num)
	var gold := int(loot["gold"])
	GameState.get_cycle_state().gold += gold
	_sync_roster_from_battle()
	session.pending_boss_id = &""
	session.pending_encounter_id = &""
	session.battle_session_active = false
	if gold > 0:
		session.log_event("战斗胜利，获得战利品 %d 金币。" % gold)
	elif bool(loot.get("repeat", false)):
		session.log_event("战斗胜利，但该节点战利品已搜刮，不重复产出金币。")
	else:
		session.log_event("战斗失利，小队败退（无战利品）。")
	_append_log("战斗%s！返回迷宫走廊。" % ["胜利" if victory else "失利"])
	EventBus.battle_ended.emit(battle_result)
	_refresh_ui()
	navigate.emit(&"dungeon")


func _sync_roster_from_battle() -> void:
	for hero in session.roster:
		var uid: StringName = hero["id"]
		if unit_states.has(uid):
			hero["hp"] = int(unit_states[uid].get("hp", 0))
			hero["cp"] = int(unit_states[uid].get("cp", 0))
			hero["stress"] = int(unit_states[uid].get("stress", 0))
			# V4-01: Cycle Local temporary states stay with the roster for the sidecar snapshot.
			hero["tide_weak_rounds"] = int(unit_states[uid].get("tide_weak_rounds", 0))
			hero["tide_apology_state"] = bool(unit_states[uid].get("tide_apology_state", false))


func _append_log(line: String) -> void:
	_log_text = line + "\n" + _log_text
	if _log_text.length() > 1400:
		_log_text = _log_text.substr(0, 1400)


## V3-02: non-destructive screen switch away from an ongoing battle. Keeps
## `battle_session_active` true so MainController does not reset the board when
## the player navigates back from DungeonMap / TownHub / CampView.
func _on_suspend_battle() -> void:
	if finished:
		navigate.emit(&"dungeon")
		return
	session.battle_session_active = true
	_settle_tide_stop_loss()
	_preview.reset_hover()
	_refresh_at_bar()
	session.log_event("小队暂时撤出交战线观察局势（战斗现场保留）。")
	navigate.emit(&"dungeon")


## V4-01: 认错态下主动撤离 / 暂离止损，返还部分 CP 消耗防止连续断法雪崩（一次性）。
func _settle_tide_stop_loss() -> int:
	if not unit_states.has(TideResonanceSystem.TIDE_HERO_ID):
		return 0
	var tide: Dictionary = unit_states[TideResonanceSystem.TIDE_HERO_ID]
	var weak := int(tide.get("tide_weak_rounds", 0)) > 0
	var spent := int(tide.get("tide_last_cp_spent", 0))
	if not weak and spent <= 0:
		return 0
	var refund := 0
	if weak and spent > 0:
		refund = TideResonanceSystem.refund_cp(tide, spent, TideResonanceSystem.RETREAT_CP_REFUND_RATIO)
		_append_log("溟月 撤离止损触发认错结算，返还 %d CP。" % refund)
	TideResonanceSystem.clear_weak_state(tide)
	tide["tide_last_cp_spent"] = 0
	return refund


func _on_retreat() -> void:
	finished = true
	battle_result = {"victory": false, "retreated": true}
	if boss_id != &"":
		battle_result["boss_id"] = boss_id
	battle_result["light_tier"] = str(_light_modifiers.get("tier", "bright"))
	_settle_tide_stop_loss()
	_sync_roster_from_battle()
	# V3-06: mid-battle retreat uses the exact same expedition tax as corridor retreat
	# (eliminating battle-retreat tax avoidance).
	var res := session.apply_retreat_settlement(GameState.get_cycle_state())
	session.log_event("从战斗中撤退，扣除本趟收益税款 %d 金币。" % int(res["tax"]))
	EventBus.battle_ended.emit(battle_result)
	navigate.emit(&"dungeon")


## V4-49: test-only shortcut. Kills every living enemy on the board (death pose,
## removed from the board, dropped from the AT queue) and then settles the battle
## through the regular `_end_battle(true)` path, so loot, roster sync, quest hooks
## and the return to the corridor behave exactly like a real win.
func _on_debug_kill_all() -> void:
	if finished or board == null or at_queue == null:
		return
	var enemies: Array[StringName] = []
	for uid in unit_states:
		var u: Dictionary = unit_states[uid]
		if not bool(u.get("is_player", false)) and int(u.get("hp", 0)) > 0:
			enemies.append(uid)
	if enemies.is_empty():
		return
	_clear_target_preview()
	_append_log("【测试】一键杀敌：敌方全灭。")
	for uid in enemies:
		var enemy: Dictionary = unit_states[uid]
		enemy["hp"] = 0
		var cell := board.get_unit_cell(uid)
		var view: Button = _cell_views.get(cell)
		if view != null:
			view.play_unit_state(&"hurt-death", true, true)
		board.remove_unit(uid)
		at_queue.set_alive(uid, false)
		_append_log("%s 倒下。" % str(enemy.get("name", uid)))
	_end_battle(true)
