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
var _cell_views: Dictionary = {}
var _log_text: String = ""
var _log_label: Label
var _preview_label: Label
var _rng: RandomNumberGenerator

# P1 read-only hover preview state
var _hovered_skill_index: int = -99  # -99=none, -1=basic attack, >=0=skill
# V3-02 (O-02): remembers the last hovered skill while the cursor moves from the
# skill button onto a target cell (button mouse_exited would otherwise snap the
# grid preview back to the default basic attack).
var _last_hovered_skill_index: int = HOVER_NONE
var _hovered_cell: Vector2i = Vector2i(-1, -1)
var _hover_at_tags: Dictionary = {}
var _preview_aoe_cells: Array[Vector2i] = []
var _preview_arrow: String = ""
var _preview_wall_damage: int = 0
var _preview_destination: Vector2i = Vector2i(-1, -1)

# P1 T-18: combat feedback counters + FX layer
var _fx_layer: Control
var _shake_tween: Tween
var _damage_fx_count: int = 0
var _interrupt_fx_count: int = 0
var _hitstop_count: int = 0
var _shake_count: int = 0
var _last_fx_event: Dictionary = {}
# Hitstop / shake / float-text orchestration state (presentation only)
var _hitstop_batch_running: bool = false
var _hitstop_active: bool = false
var _hitstop_pending_duration: float = 0.0
var _hitstop_pending_amplitude: float = 0.0
var _last_hitstop_duration: float = 0.0
var _paused_fx_tweens: Array[Tween] = []
var _flash_overlays: Dictionary = {}
var _shake_origin: Vector2 = Vector2.ZERO
var _shake_running: bool = false
var _float_text_spawn_count: int = 0
var _last_float_text_cell: Vector2i = Vector2i(-1, -1)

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
var _crit_fx_count: int = 0
var _back_attack_fx_count: int = 0


func _ready() -> void:
	_rng = RandomNumberGenerator.new()
	_rng.randomize()
	if not EventBus.is_connected("combat_event", Callable(self, "_on_combat_event")):
		EventBus.combat_event.connect(Callable(self, "_on_combat_event"))
	_setup_combat()
	_build_ui()
	_begin_turn()
	_clear_target_preview()
	if not visibility_changed.is_connected(Callable(self, "_on_visibility_changed")):
		visibility_changed.connect(Callable(self, "_on_visibility_changed"))


func reset_battle() -> void:
	_cancel_feedback_transients()
	for cell in _cell_views:
		(_cell_views[cell] as Button).reset_unit_visual()
	selected_skill_index = SLOT_BASIC
	_hovered_skill_index = HOVER_NONE
	_hover_at_tags.clear()
	active_actor = &""
	finished = false
	battle_result = {}
	_log_text = ""
	_setup_combat()
	_begin_turn()
	_clear_target_preview()
	_refresh_ui()


func _cancel_feedback_transients() -> void:
	if _shake_tween != null and _shake_tween.is_valid():
		_shake_tween.kill()
	_shake_tween = null
	if _shake_running:
		position = _shake_origin
		_shake_running = false
	for tw in _paused_fx_tweens:
		if tw != null and tw.is_valid():
			tw.kill()
	_paused_fx_tweens.clear()
	_hitstop_batch_running = false
	_hitstop_active = false
	_hitstop_pending_duration = 0.0
	_hitstop_pending_amplitude = 0.0
	_restore_flash_cells()
	if _fx_layer != null and is_instance_valid(_fx_layer):
		for child in _fx_layer.get_children():
			child.queue_free()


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
	_bind_skill_hover_target(_attack_button, -1)
	_skill_buttons.clear()
	for i in range(3):
		var btn := UiBuilder.add_button(_skill_box, "", Callable(self, "_on_skill_selected").bind(i))
		UiTheme.style_button(btn, "normal", 13)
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

	var banner := UiTheme.make_header(root, "战术指挥 · 7×3 战场", UiTheme.GOLD, 19)
	_banner_label = banner.get_child(0)
	_status_label = UiBuilder.add_label(root, "", 13, UiTheme.MUTED)
	_at_bar = ATBar.new()
	root.add_child(_at_bar)
	_at_label = _at_bar.summary_label
	_preview_label = UiBuilder.add_label(root, "", 12, UiTheme.GOLD)

	var unit_view: PackedScene = load("res://scenes/battle/UnitView.tscn")
	for y in range(board.height):
		var row := HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_theme_constant_override("separation", 4)
		root.add_child(row)
		for x in range(board.width):
			var cell := Vector2i(x, y)
			var view: Button = unit_view.instantiate()
			# Explicit Y order: lower grid rows draw above upper rows.
			view.z_index = y
			view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			view.pressed.connect(Callable(self, "_on_cell_pressed").bind(cell))
			view.cell_hovered.connect(Callable(self, "_on_cell_hover"))
			view.cell_unhovered.connect(Callable(self, "_on_cell_unhover"))
			row.add_child(view)
			_cell_views[cell] = view

	var command_panel := PanelContainer.new()
	command_panel.add_theme_stylebox_override("panel", UiTheme.panel_box(false, UiTheme.BORDER))
	var command_box := VBoxContainer.new()
	command_box.add_theme_constant_override("separation", 4)
	command_panel.add_child(command_box)
	root.add_child(command_panel)

	_skill_box = HBoxContainer.new()
	_skill_box.add_theme_constant_override("separation", 4)
	command_box.add_child(_skill_box)
	_sync_skills_for_actor()
	_init_skill_buttons()

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 4)
	_guard_button = UiBuilder.add_button(actions, "防御蓄力 (+20 CP，推进 AT)", Callable(self, "_on_guard"), "ally")
	_scraft_button = UiBuilder.add_button(actions, "S 技", Callable(self, "_on_scraft_selected"), "craft")
	_bind_skill_hover_target(_scraft_button, SLOT_SCRAFT)
	UiBuilder.add_button(actions, "暂离现场", Callable(self, "_on_suspend_battle"), "normal")
	UiBuilder.add_button(actions, "撤退", Callable(self, "_on_retreat"), "danger")
	command_box.add_child(actions)

	# O-01: bottom dashboard fills the previously empty lower area of the battle screen.
	var lower := HBoxContainer.new()
	lower.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lower.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lower.add_theme_constant_override("separation", 8)
	root.add_child(lower)

	var roster_section := UiTheme.make_section(lower, "小队态势 / 敌方情报", UiTheme.CYAN)
	_roster_box = VBoxContainer.new()
	_roster_box.add_theme_constant_override("separation", 2)
	_roster_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roster_section.add_child(_roster_box)

	var log_section := UiTheme.make_section(lower, "战斗记录 / 战术提示", UiTheme.GOLD)
	_log_label = UiBuilder.add_label(log_section, "", 13)
	_log_label.size_flags_vertical = Control.SIZE_EXPAND_FILL

	_fx_layer = get_node_or_null("FxLayer") as Control
	if _fx_layer == null:
		_fx_layer = Control.new()
		_fx_layer.name = "FxLayer"
		add_child(_fx_layer)
	_fx_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx_layer.z_index = 20
	_fx_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_refresh_ui()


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
	_status_label.text = "7×3 战斗网格 · 当前行动：%s%s（HP %d / CP %d / 压力 %d%s） · 补给 %d · 光照 %s（暴击 %+d%% / 敌方压力 ×%.2f）" % [
		role_prefix, actor_name, int(actor.get("hp", 0)), int(actor.get("cp", 0)), int(actor.get("stress", 0)), weak_note,
		_party_supplies(), light_tier, crit_pct, enemy_stress_mult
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
			if uid != &"" and unit_states.has(uid):
				var u: Dictionary = unit_states[uid]
				facing = CombatResolver.get_facing(u)
				job_id = StringName(str(u.get("job_id", "")))
				var facing_glyph := _dir_glyph(facing)
				label = "%s%s\nHP%d CP%d" % [str(u.get("name", uid)), facing_glyph, int(u.get("hp", 0)), int(u.get("cp", 0))]
				var max_hp := maxi(1, int(u.get("max_hp", 1)))
				hp_ratio = float(int(u.get("hp", 0))) / float(max_hp)
				is_player = bool(u.get("is_player", false))
			view.z_index = cell.y
			view.setup(cell, label, uid == active_actor, is_player, hp_ratio, terrain, uid, facing, job_id)
	_apply_target_preview()
	_refresh_dashboard()

	if _attack_button != null:
		_attack_button.text = ("▶ " if selected_skill_index == SLOT_BASIC else "") + "普通攻击 (0 CP / +15 CP)"
		_attack_button.disabled = finished or not bool(actor.get("is_player", false))
	if _guard_button != null:
		_guard_button.disabled = finished or not bool(actor.get("is_player", false))
	if _scraft_button != null:
		if s_craft.is_empty():
			_scraft_button.text = "S 技：—"
			_scraft_button.disabled = true
		else:
			var sc_cost := int(s_craft.get("cp_cost", 100))
			var sc_prefix := "▶ " if selected_skill_index == SLOT_SCRAFT else ""
			var sc_supply := int(s_craft.get("supplies_cost", 0))
			var sc_supply_note := (" / 粮%d" % sc_supply) if sc_supply > 0 else ""
			var sc_prep := TideResonanceSystem.prepare_skill(s_craft, _party_supplies())
			_scraft_button.text = "%sS 技：%s (%d CP 插队%s)" % [
				sc_prefix, str(s_craft.get("name", s_craft.get("id", ""))), sc_cost, sc_supply_note
			]
			_scraft_button.disabled = finished or not bool(actor.get("is_player", false)) or int(actor.get("cp", 0)) < sc_cost or not bool(sc_prep.get("allowed", true))
	for i in range(_skill_buttons.size()):
		var btn: Button = _skill_buttons[i]
		if i >= skills.size():
			btn.text = "—"
			btn.disabled = true
			continue
		var spec: Dictionary = skills[i]
		var prep := TideResonanceSystem.prepare_skill(spec, _party_supplies())
		var eff_spec: Dictionary = prep.get("spec", spec)
		var cost := int(eff_spec.get("cp_cost", 0))
		var affordable := int(actor.get("cp", 0)) >= cost
		var prefix := "▶ " if selected_skill_index == i else ""
		var supply_note := ""
		var supply_cost_raw := int(spec.get("supplies_cost", 0))
		if supply_cost_raw > 0:
			if bool(prep.get("downgraded", false)):
				supply_note = " / 粮%d→应急降格" % supply_cost_raw
			else:
				supply_note = " / 粮%d" % supply_cost_raw
		btn.text = "%s%s (CP %d / %s%s)" % [
			prefix, str(spec.get("name", spec.get("id", ""))), cost, str(spec.get("shape", "")), supply_note
		]
		btn.disabled = finished or not bool(actor.get("is_player", false)) or not affordable or not bool(prep.get("allowed", true))

	_log_label.text = "选择行动后点击目标格；悬停技能可预览 AT 与范围影响。\n" + _log_text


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
		row["name"].text = "%s%s" % [str(u.get("name", uid)), " ▶" if uid == active_actor else ""]
		row["stat"].text = "HP %d/%d · CP %d · 压 %d" % [
			hp, max_hp, int(u.get("cp", 0)), int(u.get("stress", 0))
		]
		var bar: ProgressBar = row["bar"]
		bar.value = clampf(float(hp) / float(max_hp), 0.0, 1.0) * 100.0
		var fill := UiTheme.GREEN if bool(u.get("is_player", false)) else UiTheme.RED
		if hp <= max_hp * 0.3:
			fill = UiTheme.GOLD
		UiTheme.style_progress(bar, fill)


func _create_roster_row(uid: StringName) -> Dictionary:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	var is_player := bool(unit_states.get(uid, {}).get("is_player", false))
	var name_label := UiBuilder.add_label(row, str(unit_states.get(uid, {}).get("name", uid)), 12,
		UiTheme.CYAN if is_player else UiTheme.RED)
	name_label.custom_minimum_size = Vector2(110, 0)
	name_label.size_flags_horizontal = Control.SIZE_FILL
	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = 100.0
	bar.custom_minimum_size = Vector2(70, 8)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(bar)
	var stat_label := UiBuilder.add_label(row, "", 11, UiTheme.MUTED)
	stat_label.custom_minimum_size = Vector2(160, 0)
	stat_label.size_flags_horizontal = Control.SIZE_FILL
	_roster_box.add_child(row)
	return {"name": name_label, "bar": bar, "stat": stat_label}


## ---------- P1 T-16: AT bar hover preview (read-only) ----------

func _refresh_at_bar() -> void:
	if _at_bar == null or at_queue == null:
		return
	var order: Array[Dictionary] = at_queue.preview_order(8)
	_hover_at_tags = _compute_hover_at_tags(order)
	var names: Dictionary = {}
	for uid in unit_states:
		names[uid] = str(unit_states[uid].get("name", uid))
	_at_bar.setup(order, names, _hover_at_tags, at_queue._round_index)


func _current_preview_skill_index() -> int:
	if _hovered_skill_index >= SLOT_SCRAFT:
		return _hovered_skill_index
	if _hovered_cell.x >= 0 and _last_hovered_skill_index >= SLOT_SCRAFT:
		return _last_hovered_skill_index
	return selected_skill_index


func _preview_at_tooltip() -> String:
	var base := "AT 悬停预览 · 标签来源：全体潜在目标（悬停目标格可精确到指定 AoE）" if _hovered_cell.x < 0 else "AT 悬停预览 · 标签来源：目标格 (%d, %d) 的精确 AoE" % [_hovered_cell.x, _hovered_cell.y]
	var spec: Dictionary = _spec_for_slot(_current_preview_skill_index())
	var actor: Dictionary = unit_states.get(active_actor, {})
	if not spec.is_empty() and int(actor.get("cp", 0)) < int(spec.get("cp_cost", 0)):
		base += " | CP 不足 (%d/%d)，无 AT 变化预览" % [int(actor.get("cp", 0)), int(spec.get("cp_cost", 0))]
	return base


func _compute_hover_at_tags(order: Array[Dictionary]) -> Dictionary:
	var tags: Dictionary = {}
	if finished or active_actor == &"" or not bool(unit_states.get(active_actor, {}).get("is_player", false)):
		return tags
	var idx := _current_preview_skill_index()
	var spec: Dictionary = _spec_for_slot(idx)
	if spec.is_empty():
		return tags
	var actor: Dictionary = unit_states[active_actor]
	if int(actor.get("cp", 0)) < int(spec.get("cp_cost", 0)):
		return tags
	var ally_only := bool(spec.get("ally_only", false))
	var caster_is_player := bool(actor.get("is_player", false))
	var allows_ally := bool(spec.get("friendly_fire", false))

	var origin := board.get_unit_cell(active_actor)
	var actor_facing := CombatResolver.get_facing(actor)
	var candidate_cells: Array[Vector2i] = []
	if _hovered_cell.x >= 0 and board.is_in_bounds(_hovered_cell):
		candidate_cells.append(_hovered_cell)
	else:
		for cell in board._occupants:
			var occupant := board.get_unit_at(cell)
			if occupant == &"" or not unit_states.has(occupant):
				continue
			if int(unit_states[occupant].get("hp", 0)) <= 0:
				continue
			var occupant_is_player := bool(unit_states[occupant].get("is_player", false))
			if ally_only and occupant_is_player != caster_is_player:
				continue
			if occupant_is_player == caster_is_player and not allows_ally:
				continue
			candidate_cells.append(cell)

	var affected: Dictionary = {}
	var shape: StringName = spec.get("shape", &"single")
	var radius := int(spec.get("radius", 1))
	for c in candidate_cells:
		for entry in board.get_aoe_cells(origin, c, shape, radius, actor_facing):
			var uid := board.get_unit_at(entry["cell"])
			if uid == &"" or not unit_states.has(uid) or int(unit_states[uid].get("hp", 0)) <= 0:
				continue
			if ally_only and bool(unit_states[uid].get("is_player", false)) != caster_is_player:
				continue
			affected[uid] = entry["cell"]

	var delay_at := float(spec.get("delay_at", 0.0))
	var stun := bool(spec.get("stun", false))
	var sim := _build_preview_queue()
	for uid in affected:
		var snap: Dictionary = at_queue.get_entry_snapshot(uid)
		var knock := _estimate_moved_tiles(uid, affected[uid], origin, spec)
		# V3-05: preview uses the exact same interrupt threshold + wall-slam rule as resolver.
		var will_interrupt := bool(snap.get("is_casting", false)) and (stun or _preview_qualifies_knock(uid, affected[uid], origin, spec, knock))
		if delay_at > 0.0:
			if sim.apply_delay(uid, delay_at):
				_add_at_tag(tags, uid, "DELAY")
			else:
				_add_at_tag(tags, uid, "DELAY_CAPPED")
		elif delay_at < 0.0:
			sim.apply_haste_progress(uid, -delay_at)
			_add_at_tag(tags, uid, "HASTE")
		if float(spec.get("haste_speed_pct", 0.0)) > 0.0 and int(spec.get("haste_rounds", 0)) > 0:
			sim.apply_haste_speed(uid, float(spec.get("haste_speed_pct", 0.0)), int(spec.get("haste_rounds", 0)))
			_add_at_tag(tags, uid, "HASTE")
		if will_interrupt:
			sim.cancel_cast_if_needed(uid, knock, stun, &"preview")
			_add_at_tag(tags, uid, "INTERRUPT")
	if bool(spec.get("allow_interrupt_queue", false)):
		if sim.request_s_craft_interrupt(active_actor):
			_add_at_tag(tags, active_actor, "S-CRAFT")

	# Reuse ATQueue.preview_order() on the hypothetical clone to detect order shifts.
	var sim_order: Array[Dictionary] = sim.preview_order(8)
	for i in range(mini(order.size(), sim_order.size())):
		var baseline_uid := StringName(str(order[i]["unit_id"]))
		var sim_uid := StringName(str(sim_order[i]["unit_id"]))
		if not affected.has(baseline_uid) and not affected.has(sim_uid):
			continue
		if baseline_uid != sim_uid:
			_add_at_tag(tags, baseline_uid, "DELAY")
		if str(order[i]["tag"]) == "CAST" and str(sim_order[i]["tag"]) != "CAST":
			_add_at_tag(tags, baseline_uid, "INTERRUPT")
	return tags


func _build_preview_queue() -> ATQueue:
	var clone := ATQueue.new()
	for uid in unit_states:
		var u: Dictionary = unit_states[uid]
		if int(u.get("hp", 0)) <= 0:
			continue
		var snap: Dictionary = at_queue.get_entry_snapshot(uid)
		if snap.is_empty():
			continue
		clone.register_unit(uid, bool(u.get("is_player", false)), float(u.get("speed", 10.0)), float(snap["at_progress"]))
		if bool(snap["is_casting"]):
			clone.begin_cast(uid, snap["cast_skill_id"], snap["cast_target_cell"], float(snap["at_progress"]))
		if bool(snap["s_craft_queued"]):
			clone.request_s_craft_interrupt(uid)
		clone.set_entry_buffs(
			uid,
			int(snap.get("delay_count", 0)),
			float(snap.get("haste_speed_bonus", 0.0)),
			int(snap.get("haste_rounds_left", 0))
		)
	return clone


func _add_at_tag(tags: Dictionary, uid: StringName, tag: String) -> void:
	if not tags.has(uid):
		tags[uid] = [] as Array[String]
	var list: Array[String] = tags[uid]
	if not list.has(tag):
		list.append(tag)


func _on_skill_hover(index: int) -> void:
	if finished:
		return
	_hovered_skill_index = index
	_last_hovered_skill_index = index
	_refresh_at_bar()
	_apply_target_preview()
	# Coordinate skill-hover feedback with target preview: when no cell is hovered
	# yet, explain which skill is driving the AT tags and invite cell hover.
	if _hovered_cell.x < 0 and _preview_label != null:
		var preview_spec := _spec_for_slot(_current_preview_skill_index())
		if not preview_spec.is_empty():
			_preview_label.text = "技能预览：%s（CP %d）· 悬停目标格查看精确范围/推拉与 AT 影响" % [
				str(preview_spec.get("name", "普通攻击")), int(preview_spec.get("cp_cost", 0))
			]
			if int(unit_states.get(active_actor, {}).get("cp", 0)) < int(preview_spec.get("cp_cost", 0)):
				_preview_label.text += " | CP 不足，无 AT 变化预览"
	if _at_bar != null:
		_at_bar.tooltip_text = _preview_at_tooltip()


func _on_skill_unhover() -> void:
	_hovered_skill_index = -99
	_refresh_at_bar()
	_apply_target_preview()


func _on_cell_hover(cell: Vector2i) -> void:
	_hovered_cell = cell
	_apply_target_preview()
	_refresh_at_bar()
	if _at_bar != null:
		_at_bar.tooltip_text = _preview_at_tooltip()


func _on_cell_unhover(cell: Vector2i) -> void:
	if _hovered_cell == cell:
		_hovered_cell = Vector2i(-1, -1)
	_apply_target_preview()
	_refresh_at_bar()


## ---------- P1 T-17: target cell preview (read-only GridBoard queries) ----------

func _apply_target_preview() -> void:
	_preview_aoe_cells.clear()
	_preview_arrow = ""
	_preview_wall_damage = 0
	_preview_destination = Vector2i(-1, -1)
	for cell in _cell_views:
		(_cell_views[cell] as Button).clear_preview()
	if _preview_label != null:
		_preview_label.text = ""
	if finished or active_actor == &"" or _hovered_cell.x < 0 or not board.is_in_bounds(_hovered_cell):
		return
	if not bool(unit_states.get(active_actor, {}).get("is_player", false)):
		return

	var idx := _current_preview_skill_index()
	var spec: Dictionary = _spec_for_slot(idx)
	if spec.is_empty():
		return
	var actor: Dictionary = unit_states[active_actor]
	var origin := board.get_unit_cell(active_actor)
	var actor_facing := CombatResolver.get_facing(actor)
	var aoe: Array[Dictionary] = board.get_aoe_cells(
		origin, _hovered_cell, spec.get("shape", &"single"), int(spec.get("radius", 1)), actor_facing
	)
	for entry in aoe:
		var cell: Vector2i = entry["cell"]
		_preview_aoe_cells.append(cell)
		var view: Button = _cell_views.get(cell)
		if view != null:
			view.apply_preview(true)

	var push_dist := int(spec.get("push_distance", 0))
	var target_uid := board.get_unit_at(_hovered_cell)
	var desc := "◎ 范围预览：%s | AoE %d 格" % [
		str(spec.get("name", "普通攻击")), _preview_aoe_cells.size()
	]
	var skill_cost := int(spec.get("cp_cost", 0))
	var actor_cp := int(actor.get("cp", 0))
	if actor_cp < skill_cost:
		desc += " | CP 不足 (%d/%d)，无 AT 变化预览" % [actor_cp, skill_cost]
	# O-04: facing-based back attack hint (hostile target only).
	if target_uid != &"" and unit_states.has(target_uid) and target_uid != active_actor:
		var target_is_player := bool(unit_states[target_uid].get("is_player", false))
		if target_is_player != bool(actor.get("is_player", false)):
			var to_attacker := Vector2i(signi(origin.x - _hovered_cell.x), signi(origin.y - _hovered_cell.y))
			var target_facing := CombatResolver.get_facing(unit_states[target_uid])
			if to_attacker != Vector2i.ZERO and (to_attacker.x * target_facing.x + to_attacker.y * target_facing.y) < 0:
				desc += " | 背击 ×%.2f" % CombatResolver.BACK_ATTACK_MULT
	if push_dist != 0 and target_uid != &"" and unit_states.has(target_uid):
		var dir := Vector2i(signi(_hovered_cell.x - origin.x), signi(_hovered_cell.y - origin.y))
		if dir == Vector2i.ZERO:
			dir = Vector2i.RIGHT if bool(actor.get("is_player", false)) else Vector2i.LEFT
		var mode: StringName = &"push" if push_dist > 0 else &"pull"
		var est: Dictionary = _preview_displacement(target_uid, dir, absi(push_dist), mode)
		var move_dir := dir if mode == &"push" else -dir
		_preview_arrow = _dir_glyph(move_dir)
		_preview_destination = est["final_cell"]
		if bool(est["hit_wall"]):
			_preview_wall_damage = int(round(float(actor.get("atk", 10)) * CombatResolver.COLLISION_DAMAGE_RATIO))
		var target_view: Button = _cell_views.get(_hovered_cell)
		if target_view != null:
			var wall_hint := _preview_wall_damage if _preview_aoe_cells.has(_hovered_cell) else 0
			target_view.apply_preview(_preview_aoe_cells.has(_hovered_cell), _preview_arrow, wall_hint)
		var dest_view: Button = _cell_views.get(_preview_destination)
		if dest_view != null and _preview_destination != _hovered_cell:
			dest_view.apply_preview(false, "", 0, true)
		desc += " | %s %s" % ["推" if mode == &"push" else "拉", _preview_arrow]
		if _preview_wall_damage > 0:
			desc += " | 撞墙预估钝击 -%d" % _preview_wall_damage
		if est["collided_with"] != &"":
			desc += " | 撞击 %s" % str(unit_states.get(est["collided_with"], {}).get("name", est["collided_with"]))
	_preview_label.text = desc


func _clear_target_preview() -> void:
	_hovered_cell = Vector2i(-1, -1)
	_last_hovered_skill_index = HOVER_NONE
	_preview_aoe_cells.clear()
	_preview_arrow = ""
	_preview_wall_damage = 0
	_preview_destination = Vector2i(-1, -1)
	for cell in _cell_views:
		(_cell_views[cell] as Button).clear_preview()
	if _preview_label != null:
		_preview_label.text = ""


## Pure read-only displacement estimation mirroring GridBoard.apply_displacement().
func _preview_displacement(unit_id: StringName, step_dir: Vector2i, distance: int, mode: StringName) -> Dictionary:
	var start := board.get_unit_cell(unit_id)
	var report := {
		"final_cell": start,
		"moved_tiles": 0,
		"hit_wall": false,
		"collided_with": &"",
	}
	var dir := Vector2i(signi(step_dir.x), signi(step_dir.y))
	if mode == &"pull":
		dir = -dir
	if start == Vector2i(-1, -1) or dir == Vector2i.ZERO or distance <= 0:
		return report
	var current := start
	for _i in range(distance):
		var next_cell := current + dir
		if not board.is_in_bounds(next_cell) or board.get_terrain(next_cell) == GridBoard.TerrainType.WALL:
			report["hit_wall"] = true
			break
		var blocker := board.get_unit_at(next_cell)
		if blocker != &"" and blocker != unit_id:
			report["collided_with"] = blocker
			break
		current = next_cell
		report["moved_tiles"] += 1
	report["final_cell"] = current
	return report


func _preview_qualifies_knock(unit_id: StringName, cell: Vector2i, origin: Vector2i, spec: Dictionary, moved: int) -> bool:
	var push_dist := int(spec.get("push_distance", 0))
	if push_dist == 0:
		return false
	var threshold := maxi(1, int(spec.get("interrupt_on_knockback_tiles", 2)))
	if moved >= threshold:
		return true
	var dir := Vector2i(signi(cell.x - origin.x), signi(cell.y - origin.y))
	if dir == Vector2i.ZERO:
		dir = Vector2i.RIGHT if bool(unit_states.get(active_actor, {}).get("is_player", false)) else Vector2i.LEFT
	var mode: StringName = &"push" if push_dist > 0 else &"pull"
	return bool(_preview_displacement(unit_id, dir, absi(push_dist), mode).get("hit_wall", false))


func _estimate_moved_tiles(unit_id: StringName, cell: Vector2i, origin: Vector2i, spec: Dictionary) -> int:
	var push_dist := int(spec.get("push_distance", 0))
	if push_dist == 0:
		return 0
	var dir := Vector2i(signi(cell.x - origin.x), signi(cell.y - origin.y))
	if dir == Vector2i.ZERO:
		dir = Vector2i.RIGHT if bool(unit_states.get(active_actor, {}).get("is_player", false)) else Vector2i.LEFT
	var mode: StringName = &"push" if push_dist > 0 else &"pull"
	return int(_preview_displacement(unit_id, dir, absi(push_dist), mode)["moved_tiles"])


func _dir_glyph(dir: Vector2i) -> String:
	if dir.x > 0 and dir.y > 0:
		return "↘"
	if dir.x < 0 and dir.y > 0:
		return "↙"
	if dir.x > 0 and dir.y < 0:
		return "↗"
	if dir.x < 0 and dir.y < 0:
		return "↖"
	if dir.x > 0:
		return "→"
	if dir.x < 0:
		return "←"
	if dir.y > 0:
		return "↓"
	if dir.y < 0:
		return "↑"
	return "·"


## ---------- P1 T-18: hitstop / micro-shake / floating text / INTERRUPT! ----------

func _on_combat_event(ev: Dictionary) -> void:
	_last_fx_event = ev
	var ev_type := StringName(str(ev.get("type", "")))
	match ev_type:
		&"damage":
			_damage_fx_count += 1
			var dmg_cell: Vector2i = ev.get("fx_cell", Vector2i(-1, -1))
			_trigger_hitstop(0.06, 3.0)
			_flash_target_cell(dmg_cell)
			_spawn_float_text(dmg_cell, "-%d" % int(ev.get("amount", 0)), Color(1.0, 0.35, 0.3), 17)
			if bool(ev.get("back_attack", false)):
				_back_attack_fx_count += 1
				_spawn_float_text(dmg_cell, "背击!", Color(1.0, 0.62, 0.3), 15)
			if bool(ev.get("crit", false)):
				_crit_fx_count += 1
				_spawn_float_text(dmg_cell, "CRIT!", Color(1.0, 0.88, 0.35), 16)
		&"cast_interrupted":
			_interrupt_fx_count += 1
			var int_cell: Vector2i = ev.get("fx_cell", Vector2i(-1, -1))
			_trigger_hitstop(0.1, 6.0)
			_flash_target_cell(int_cell)
			_spawn_float_text(int_cell, "INTERRUPT!", Color(1.0, 0.78, 0.25), 18)
			_spawn_banner("INTERRUPT!")


## V3-04: lowest local Y that FX labels/banners may occupy without covering AT slots.
func _at_safe_bottom_local() -> float:
	if _fx_layer == null or not is_instance_valid(_fx_layer):
		return 0.0
	var fx_top := _fx_layer.get_global_rect().position.y
	var bottom := 0.0
	if _at_bar != null and is_instance_valid(_at_bar):
		bottom = maxf(bottom, _at_bar.get_global_rect().end.y - fx_top)
	if _preview_label != null and is_instance_valid(_preview_label):
		bottom = maxf(bottom, _preview_label.get_global_rect().end.y - fx_top)
	return bottom + 4.0


func _spawn_float_text(cell: Vector2i, text: String, color: Color, font_size: int) -> void:
	if _fx_layer == null or cell.x < 0 or not is_inside_tree():
		return
	var view: Button = _cell_views.get(cell)
	if view == null:
		return
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	label.add_theme_constant_override("outline_size", 3)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx_layer.add_child(label)
	var label_size := label.get_minimum_size()
	label.size = label_size
	# Convert global rect center into _fx_layer-local coordinates so float text
	# always lands on the struck tile regardless of panel margins, clamped below AT.
	var cell_origin := view.get_global_rect().position - _fx_layer.get_global_rect().position
	# Stagger simultaneous float texts (damage + CRIT/INTERRUPT) so they never stack.
	const STAGGER_OFFSETS: Array[Vector2] = [
		Vector2(-16, 0), Vector2(24, -4), Vector2(-4, -14), Vector2(36, 6)
	]
	var stagger := STAGGER_OFFSETS[_float_text_spawn_count % STAGGER_OFFSETS.size()]
	var safe_bottom := _at_safe_bottom_local()
	var start := cell_origin + Vector2(28.0 + stagger.x - label_size.x * 0.5, 4.0 + stagger.y)
	start.x = clampf(start.x, 4.0, maxf(4.0, _fx_layer.size.x - label_size.x - 4.0))
	start.y = clampf(start.y, safe_bottom, maxf(safe_bottom, _fx_layer.size.y - label_size.y - 4.0))
	label.position = start
	_float_text_spawn_count += 1
	_last_float_text_cell = cell
	var end_pos := start - Vector2(0.0, minf(30.0, maxf(4.0, start.y - safe_bottom)))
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
	if _hitstop_batch_running:
		# Freeze float animation during hitstop so it bursts together with shake.
		tween.pause()
		_paused_fx_tweens.append(tween)


func _spawn_banner(text: String) -> void:
	if _fx_layer == null or not is_inside_tree():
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
	var fx_top := _fx_layer.get_global_rect().position.y
	var grid_center_y := fx_top + 200.0
	if _cell_views.has(Vector2i(0, 1)) and _cell_views.has(Vector2i(0, 2)):
		var r1: Rect2 = (_cell_views[Vector2i(0, 1)] as Control).get_global_rect()
		var r2: Rect2 = (_cell_views[Vector2i(0, 2)] as Control).get_global_rect()
		grid_center_y = (r1.get_center().y + r2.get_center().y) * 0.5 - fx_top
	var banner_top := maxf(_at_safe_bottom_local(), grid_center_y - 18.0)
	banner.offset_top = banner_top
	banner.offset_bottom = banner_top + 36.0
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx_layer.add_child(banner)
	var tween := create_tween()
	tween.tween_property(banner, "modulate:a", 0.0, 0.85).set_delay(0.25)
	var banner_ref: WeakRef = weakref(banner)
	tween.chain().tween_callback(func() -> void:
		var target: Node = banner_ref.get_ref() as Node
		if target != null and is_instance_valid(target):
			target.queue_free()
	)
	if _hitstop_batch_running:
		tween.pause()
		_paused_fx_tweens.append(tween)


func _flash_target_cell(cell: Vector2i) -> void:
	if cell.x < 0 or not _cell_views.has(cell):
		return
	var view: Button = _cell_views[cell]
	if not is_instance_valid(view):
		return
	if _flash_overlays.has(cell) and is_instance_valid(_flash_overlays[cell]):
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
	_flash_overlays[cell] = overlay


func _restore_flash_cells() -> void:
	for cell in _flash_overlays.keys():
		var overlay: ColorRect = _flash_overlays[cell]
		if overlay != null and is_instance_valid(overlay):
			overlay.queue_free()
	_flash_overlays.clear()


## Hitstop: hold visual FX (float tweens paused + target flash held) for `duration`,
## then release queued tweens and micro-shake together in one batch.
func _trigger_hitstop(duration: float, amplitude: float) -> void:
	_hitstop_count += 1
	_shake_count += 1
	_last_hitstop_duration = duration
	if not is_inside_tree():
		return
	_hitstop_pending_duration = maxf(_hitstop_pending_duration, duration)
	_hitstop_pending_amplitude = maxf(_hitstop_pending_amplitude, amplitude)
	if _hitstop_batch_running:
		return
	_hitstop_batch_running = true
	_hitstop_active = true
	_run_hitstop_batch()


func _run_hitstop_batch() -> void:
	var wait_sec := maxf(0.01, _hitstop_pending_duration)
	_hitstop_pending_duration = 0.0
	await get_tree().create_timer(wait_sec).timeout
	if not is_inside_tree():
		return
	_hitstop_active = false
	_hitstop_batch_running = false
	var amp := maxf(_hitstop_pending_amplitude, 0.0)
	_hitstop_pending_amplitude = 0.0
	for tw in _paused_fx_tweens:
		if tw != null and tw.is_valid():
			tw.play()
	_paused_fx_tweens.clear()
	_restore_flash_cells()
	_start_shake(amp if amp > 0.0 else 3.0)


func _start_shake(amplitude: float) -> void:
	if not is_inside_tree():
		return
	if _shake_running and _shake_tween != null and _shake_tween.is_valid():
		_shake_tween.kill()
		position = _shake_origin
	if not _shake_running:
		_shake_origin = position
	_shake_running = true
	var origin := _shake_origin
	_shake_tween = create_tween()
	_shake_tween.tween_property(self, "position", origin + Vector2(amplitude, -amplitude * 0.4), 0.05)
	_shake_tween.tween_property(self, "position", origin + Vector2(-amplitude * 0.8, amplitude * 0.3), 0.05)
	_shake_tween.tween_property(self, "position", origin, 0.06)
	_shake_tween.tween_callback(Callable(self, "_on_shake_finished"))


func _on_shake_finished() -> void:
	position = _shake_origin
	_shake_running = false


func _run_hitstop_shake(duration: float, amplitude: float) -> void:
	# Kept for compatibility: delegates to the batch hitstop scheduler.
	_trigger_hitstop(duration, amplitude)


func _on_visibility_changed() -> void:
	if visible or board == null or at_queue == null:
		return
	# Leaving the battle screen drops stale hover state so returning never shows
	# a mismatched AT preview or stale AoE ring from a previous screen.
	_hovered_skill_index = HOVER_NONE
	_last_hovered_skill_index = HOVER_NONE
	_clear_target_preview()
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
	_hovered_skill_index = HOVER_NONE
	_last_hovered_skill_index = HOVER_NONE
	_hover_at_tags.clear()
	var turn_view: Button = _cell_views.get(board.get_unit_cell(active_actor))
	if turn_view != null and turn_view.get("pixel_stage") != null:
		if (turn_view.get("pixel_stage") as PixelUnitSprite).anim_state == &"defense":
			turn_view.play_unit_state(&"idle")
	_sync_skills_for_actor()
	if bool(unit_states[active_actor].get("is_player", false)):
		_refresh_ui()
	else:
		_enemy_turn()


func _enemy_turn() -> void:
	# V4-03P: nearest living hero; equal distance prefers the sturdier frontliner;
	# dead heroes are skipped (shared pure rule in PartyFormation).
	var target_cell: Vector2i = PartyFormation.pick_enemy_target(
		board.get_unit_cell(active_actor), board._occupants, unit_states
	)
	if target_cell.x >= 0:
		var spec: Dictionary = BASIC_ATTACK
		if active_actor == boss_id and boss_phase != null:
			spec = boss_phase.boss_action_spec(BASIC_ATTACK, _boss_counter_turn)
			if _boss_counter_turn:
				_append_log("%s 发动反制插队！（%s）" % [str(unit_states[active_actor].get("name", active_actor)), boss_phase.describe_counter_rule()])
			_boss_counter_turn = false
		_execute_action(active_actor, spec, target_cell)
	else:
		# V4-03P: no living hero left to hit -> defeat (was wrongly treated as victory).
		_end_battle(false)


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
	_last_hovered_skill_index = HOVER_NONE
	var audio := get_node_or_null("/root/AudioManager")
	if audio != null:
		audio.call("play_sfx", &"ui_click")
	_refresh_ui()


func _on_basic_attack_selected() -> void:
	selected_skill_index = SLOT_BASIC
	_last_hovered_skill_index = HOVER_NONE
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
				_spawn_float_text(board.get_unit_cell(attacker_id), TideResonanceSystem.APOLOGY_LABEL, Color(0.55, 0.85, 1.0), 15)

	var ally_relief := int(skill_spec.get("ally_stress_relief", 0))
	if ally_relief > 0:
		for uid in unit_states:
			var ally: Dictionary = unit_states[uid]
			if bool(ally.get("is_player", false)) and int(ally.get("hp", 0)) > 0:
				var before_stress := int(ally.get("stress", 0))
				ally["stress"] = maxi(0, before_stress - ally_relief)
				var relieved := before_stress - int(ally["stress"])
				if relieved > 0:
					_spawn_float_text(board.get_unit_cell(uid), "稳压 -%d" % relieved, Color(0.55, 0.9, 1.0), 14)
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
				_spawn_float_text(board.get_unit_cell(interrupted_uid), TideResonanceSystem.APOLOGY_LABEL, Color(0.55, 0.85, 1.0), 15)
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
	_hovered_skill_index = HOVER_NONE
	_clear_target_preview()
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
