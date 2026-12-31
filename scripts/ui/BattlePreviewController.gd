class_name BattlePreviewController
extends RefCounted

## V4-07: AT bar / target-cell hover preview extracted from BattleScene.
## Pure presentation read-only layer: never mutates GridBoard, ATQueue,
## CombatResolver or unit_states; only updates preview state, cell-view rings
## and the AT bar / preview label via the host scene.

const HOVER_NONE: int = -99
const SLOT_SCRAFT: int = -2

var hovered_skill_index: int = -99  # -99=none, -1=basic attack, >=0=skill
# V3-02 (O-02): remembers the last hovered skill while the cursor moves from the
# skill button onto a target cell (button mouse_exited would otherwise snap the
# grid preview back to the default basic attack).
var last_hovered_skill_index: int = HOVER_NONE
var hovered_cell: Vector2i = Vector2i(-1, -1)
var hover_at_tags: Dictionary = {}
var preview_aoe_cells: Array[Vector2i] = []
# V4-12: skill-button hover highlights the whole reachable range on the grid
# (preview_aoe_cells stays reserved for the exact hovered-cell AoE).
var preview_range_cells: Array[Vector2i] = []
var preview_arrow: String = ""
var preview_wall_damage: int = 0
var preview_destination: Vector2i = Vector2i(-1, -1)

var _host: Object


func _init(host: Object = null) -> void:
	_host = host


## ---------- host access helpers (keep this module decoupled from BattleScene's script type) ----------

func _prop(key: StringName):
	return _host.get(key) if _host != null else null


func _call(method: StringName, args: Array = []):
	return _host.callv(method, args) if _host != null else null


func _board() -> GridBoard:
	return _prop(&"board") as GridBoard


func _at_queue() -> ATQueue:
	return _prop(&"at_queue") as ATQueue


func _unit_states() -> Dictionary:
	return _prop(&"unit_states") as Dictionary


func _cell_views() -> Dictionary:
	return _prop(&"_cell_views") as Dictionary


func _at_bar() -> ATBar:
	return _prop(&"_at_bar") as ATBar


func _preview_label() -> Label:
	return _prop(&"_preview_label") as Label


func _active_actor() -> StringName:
	return _prop(&"active_actor") as StringName


func _is_finished() -> bool:
	return bool(_prop(&"finished"))


func _spec_for_slot(index: int) -> Dictionary:
	return _call(&"_spec_for_slot", [index]) as Dictionary


func reset_hover() -> void:
	hovered_skill_index = HOVER_NONE
	last_hovered_skill_index = HOVER_NONE
	hover_at_tags.clear()
	clear_target_preview()


## ---------- P1 T-16: AT bar hover preview (read-only) ----------

func refresh_at_bar() -> void:
	var bar := _at_bar()
	var queue := _at_queue()
	if bar == null or queue == null:
		return
	var order: Array[Dictionary] = queue.preview_order(8)
	hover_at_tags = compute_hover_at_tags(order)
	var names: Dictionary = {}
	var casting_uids: Array[StringName] = []
	for uid in _unit_states():
		names[uid] = str(_unit_states()[uid].get("name", uid))
		if bool(queue.get_entry_snapshot(StringName(str(uid))).get("is_casting", false)):
			casting_uids.append(StringName(str(uid)))
	bar.setup(order, names, hover_at_tags, int(queue.get("_round_index")), _active_actor(), casting_uids)


func current_preview_skill_index() -> int:
	if hovered_skill_index >= SLOT_SCRAFT:
		return hovered_skill_index
	if hovered_cell.x >= 0 and last_hovered_skill_index >= SLOT_SCRAFT:
		return last_hovered_skill_index
	return int(_prop(&"selected_skill_index"))


func preview_at_tooltip() -> String:
	var base := "AT 悬停预览 · 标签来源：全体潜在目标（悬停目标格可精确到指定 AoE）" if hovered_cell.x < 0 else "AT 悬停预览 · 标签来源：目标格 (%d, %d) 的精确 AoE" % [hovered_cell.x, hovered_cell.y]
	var spec: Dictionary = _spec_for_slot(current_preview_skill_index())
	var actor: Dictionary = _unit_states().get(_active_actor(), {})
	if not spec.is_empty() and int(actor.get("cp", 0)) < int(spec.get("cp_cost", 0)):
		base += " | CP 不足 (%d/%d)，无 AT 变化预览" % [int(actor.get("cp", 0)), int(spec.get("cp_cost", 0))]
	if not spec.is_empty() and int(spec.get("supplies_cost", 0)) > 0:
		var prep := TideResonanceSystem.prepare_skill(spec, _supplies())
		if not bool(prep.get("allowed", true)):
			base += " | 补给不足 (%d/%d)，无法施放" % [_supplies(), int(spec.get("supplies_cost", 0))]
	return base


## V4-12: explains why a skill button is greyed out / what the hover preview will show.
func skill_hover_hint(index: int) -> String:
	var spec: Dictionary = _spec_for_slot(index)
	if spec.is_empty():
		return ""
	var actor: Dictionary = _unit_states().get(_active_actor(), {})
	var cp := int(actor.get("cp", 0))
	var cost := int(spec.get("cp_cost", 0))
	var push_dist := int(spec.get("push_distance", 0))
	var move_note := ""
	if push_dist > 0:
		move_note = " · 推 %d 格 →" % push_dist
	elif push_dist < 0:
		move_note = " · 拉 %d 格 ←" % absi(push_dist)
	var text := "技能预览：%s（CP %d%s）· 悬停目标格查看精确范围/推拉与 AT 影响" % [
		str(spec.get("name", "普通攻击")), cost, move_note
	]
	var supply_cost := int(spec.get("supplies_cost", 0))
	if supply_cost > 0:
		var prep := TideResonanceSystem.prepare_skill(spec, _supplies())
		if not bool(prep.get("allowed", true)):
			text += " | 补给不足（需 %d，现 %d），无法施放" % [supply_cost, _supplies()]
		elif bool(prep.get("downgraded", false)):
			text += " | 补给不足，应急降格为 CP %d" % int((prep.get("spec", spec) as Dictionary).get("cp_cost", cost))
		elif bool(prep.get("overdraft", false)):
			text += " | 补给不足，可透支强开（耗余粮 %d）" % int(prep.get("supplies_cost", supply_cost))
	if cp < cost:
		text += " | CP 不足 (%d/%d)，无 AT 变化预览" % [cp, cost]
	return text


func _supplies() -> int:
	return int(_call(&"_party_supplies"))


func compute_hover_at_tags(order: Array[Dictionary]) -> Dictionary:
	var tags: Dictionary = {}
	var board := _board()
	var queue := _at_queue()
	var states := _unit_states()
	var actor_id := _active_actor()
	if _is_finished() or actor_id == &"" or not bool(states.get(actor_id, {}).get("is_player", false)):
		return tags
	if board == null or queue == null:
		return tags
	var idx := current_preview_skill_index()
	var spec: Dictionary = _spec_for_slot(idx)
	if spec.is_empty():
		return tags
	var actor: Dictionary = states[actor_id]
	if int(actor.get("cp", 0)) < int(spec.get("cp_cost", 0)):
		return tags
	var ally_only := bool(spec.get("ally_only", false))
	var caster_is_player := bool(actor.get("is_player", false))
	var allows_ally := bool(spec.get("friendly_fire", false))

	var origin := board.get_unit_cell(actor_id)
	var actor_facing := CombatResolver.get_facing(actor)
	var candidate_cells: Array[Vector2i] = []
	if hovered_cell.x >= 0 and board.is_in_bounds(hovered_cell):
		candidate_cells.append(hovered_cell)
	else:
		for cell in board._occupants:
			var occupant := board.get_unit_at(cell)
			if occupant == &"" or not states.has(occupant):
				continue
			if int(states[occupant].get("hp", 0)) <= 0:
				continue
			var occupant_is_player := bool(states[occupant].get("is_player", false))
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
			if uid == &"" or not states.has(uid) or int(states[uid].get("hp", 0)) <= 0:
				continue
			if ally_only and bool(states[uid].get("is_player", false)) != caster_is_player:
				continue
			affected[uid] = entry["cell"]

	var delay_at := float(spec.get("delay_at", 0.0))
	var stun := bool(spec.get("stun", false))
	var sim := build_preview_queue()
	for uid in affected:
		var snap: Dictionary = queue.get_entry_snapshot(uid)
		var knock := estimate_moved_tiles(uid, affected[uid], origin, spec)
		# V3-05: preview uses the exact same interrupt threshold + wall-slam rule as resolver.
		var will_interrupt := bool(snap.get("is_casting", false)) and (stun or preview_qualifies_knock(uid, affected[uid], origin, spec, knock))
		if delay_at > 0.0:
			if sim.apply_delay(uid, delay_at):
				add_at_tag(tags, uid, "DELAY")
			else:
				add_at_tag(tags, uid, "DELAY_CAPPED")
		elif delay_at < 0.0:
			sim.apply_haste_progress(uid, -delay_at)
			add_at_tag(tags, uid, "HASTE")
		if float(spec.get("haste_speed_pct", 0.0)) > 0.0 and int(spec.get("haste_rounds", 0)) > 0:
			sim.apply_haste_speed(uid, float(spec.get("haste_speed_pct", 0.0)), int(spec.get("haste_rounds", 0)))
			add_at_tag(tags, uid, "HASTE")
		if will_interrupt:
			sim.cancel_cast_if_needed(uid, knock, stun, &"preview")
			add_at_tag(tags, uid, "INTERRUPT")
	if bool(spec.get("allow_interrupt_queue", false)):
		if sim.request_s_craft_interrupt(actor_id):
			add_at_tag(tags, actor_id, "S-CRAFT")

	# Reuse ATQueue.preview_order() on the hypothetical clone to detect order shifts.
	var sim_order: Array[Dictionary] = sim.preview_order(8)
	for i in range(mini(order.size(), sim_order.size())):
		var baseline_uid := StringName(str(order[i]["unit_id"]))
		var sim_uid := StringName(str(sim_order[i]["unit_id"]))
		if not affected.has(baseline_uid) and not affected.has(sim_uid):
			continue
		if baseline_uid != sim_uid:
			add_at_tag(tags, baseline_uid, "DELAY")
		if str(order[i]["tag"]) == "CAST" and str(sim_order[i]["tag"]) != "CAST":
			add_at_tag(tags, baseline_uid, "INTERRUPT")
	return tags


func build_preview_queue() -> ATQueue:
	var clone := ATQueue.new()
	var queue := _at_queue()
	var states := _unit_states()
	if queue == null:
		return clone
	for uid in states:
		var u: Dictionary = states[uid]
		if int(u.get("hp", 0)) <= 0:
			continue
		var snap: Dictionary = queue.get_entry_snapshot(uid)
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


func add_at_tag(tags: Dictionary, uid: StringName, tag: String) -> void:
	if not tags.has(uid):
		tags[uid] = [] as Array[String]
	var list: Array[String] = tags[uid]
	if not list.has(tag):
		list.append(tag)


func on_skill_hover(index: int) -> void:
	if _is_finished():
		return
	hovered_skill_index = index
	last_hovered_skill_index = index
	refresh_at_bar()
	apply_target_preview()
	# Coordinate skill-hover feedback with target preview: when no cell is hovered
	# yet, explain which skill is driving the AT tags and invite cell hover.
	var label := _preview_label()
	if hovered_cell.x < 0 and label != null:
		var hint := skill_hover_hint(current_preview_skill_index())
		if hint != "":
			label.text = hint
	var bar := _at_bar()
	if bar != null:
		bar.tooltip_text = preview_at_tooltip()


func on_skill_unhover() -> void:
	hovered_skill_index = -99
	refresh_at_bar()
	apply_target_preview()


func on_cell_hover(cell: Vector2i) -> void:
	hovered_cell = cell
	apply_target_preview()
	refresh_at_bar()
	var bar := _at_bar()
	if bar != null:
		bar.tooltip_text = preview_at_tooltip()


func on_cell_unhover(cell: Vector2i) -> void:
	if hovered_cell == cell:
		hovered_cell = Vector2i(-1, -1)
	apply_target_preview()
	refresh_at_bar()
	var label := _preview_label()
	if hovered_skill_index >= SLOT_SCRAFT and label != null:
		label.text = skill_hover_hint(current_preview_skill_index())


## ---------- P1 T-17: target cell preview (read-only GridBoard queries) ----------

func apply_target_preview() -> void:
	preview_aoe_cells.clear()
	preview_range_cells.clear()
	preview_arrow = ""
	preview_wall_damage = 0
	preview_destination = Vector2i(-1, -1)
	var views := _cell_views()
	for cell in views:
		(views[cell] as Button).clear_preview()
	var label := _preview_label()
	if label != null:
		label.text = ""
	var board := _board()
	var states := _unit_states()
	var actor_id := _active_actor()
	if _is_finished() or actor_id == &"" or board == null:
		return
	if not bool(states.get(actor_id, {}).get("is_player", false)):
		return
	var idx := current_preview_skill_index()
	var spec: Dictionary = _spec_for_slot(idx)
	if spec.is_empty():
		return
	var actor: Dictionary = states[actor_id]
	var origin := board.get_unit_cell(actor_id)
	var actor_facing := CombatResolver.get_facing(actor)
	if hovered_cell.x < 0:
		# V4-12: hovering a skill button (not just a cell) lights up its reachable range.
		if hovered_skill_index >= SLOT_SCRAFT:
			_apply_skill_range_preview(spec, actor, origin)
		return
	if not board.is_in_bounds(hovered_cell):
		return
	var aoe: Array[Dictionary] = board.get_aoe_cells(
		origin, hovered_cell, spec.get("shape", &"single"), int(spec.get("radius", 1)), actor_facing
	)
	for entry in aoe:
		var cell: Vector2i = entry["cell"]
		preview_aoe_cells.append(cell)
		var view: Button = views.get(cell)
		if view != null:
			view.apply_preview(true)

	var push_dist := int(spec.get("push_distance", 0))
	var target_uid := board.get_unit_at(hovered_cell)
	var desc := "◎ 范围预览：%s | AoE %d 格" % [
		str(spec.get("name", "普通攻击")), preview_aoe_cells.size()
	]
	var skill_cost := int(spec.get("cp_cost", 0))
	var actor_cp := int(actor.get("cp", 0))
	if actor_cp < skill_cost:
		desc += " | CP 不足 (%d/%d)，无 AT 变化预览" % [actor_cp, skill_cost]
	if int(spec.get("supplies_cost", 0)) > 0:
		var prep := TideResonanceSystem.prepare_skill(spec, _supplies())
		if not bool(prep.get("allowed", true)):
			desc += " | 补给不足（需 %d，现 %d），无法施放" % [int(spec.get("supplies_cost", 0)), _supplies()]
		elif bool(prep.get("downgraded", false)):
			desc += " | 应急降格（耗粮 0，CP %d）" % int((prep.get("spec", spec) as Dictionary).get("cp_cost", skill_cost))
		elif bool(prep.get("overdraft", false)):
			desc += " | 透支强开（耗余粮 %d）" % int(prep.get("supplies_cost", 0))
	# O-04: facing-based back attack hint (hostile target only).
	if target_uid != &"" and states.has(target_uid) and target_uid != actor_id:
		var target_is_player := bool(states[target_uid].get("is_player", false))
		if target_is_player != bool(actor.get("is_player", false)):
			var to_attacker := Vector2i(signi(origin.x - hovered_cell.x), signi(origin.y - hovered_cell.y))
			var target_facing := CombatResolver.get_facing(states[target_uid])
			if to_attacker != Vector2i.ZERO and (to_attacker.x * target_facing.x + to_attacker.y * target_facing.y) < 0:
				desc += " | 背击 ×%.2f" % CombatResolver.BACK_ATTACK_MULT
	if push_dist != 0 and target_uid != &"" and states.has(target_uid):
		var dir := Vector2i(signi(hovered_cell.x - origin.x), signi(hovered_cell.y - origin.y))
		if dir == Vector2i.ZERO:
			dir = Vector2i.RIGHT if bool(actor.get("is_player", false)) else Vector2i.LEFT
		var mode: StringName = &"push" if push_dist > 0 else &"pull"
		var est: Dictionary = preview_displacement(target_uid, dir, absi(push_dist), mode)
		var move_dir := dir if mode == &"push" else -dir
		preview_arrow = dir_glyph(move_dir)
		preview_destination = est["final_cell"]
		if bool(est["hit_wall"]):
			preview_wall_damage = int(round(float(actor.get("atk", 10)) * CombatResolver.COLLISION_DAMAGE_RATIO))
		var target_view: Button = views.get(hovered_cell)
		if target_view != null:
			var wall_hint := preview_wall_damage if preview_aoe_cells.has(hovered_cell) else 0
			target_view.apply_preview(preview_aoe_cells.has(hovered_cell), preview_arrow, wall_hint)
		var dest_view: Button = views.get(preview_destination)
		if dest_view != null and preview_destination != hovered_cell:
			dest_view.apply_preview(false, "", 0, true)
		desc += " | %s %s" % ["推" if mode == &"push" else "拉", preview_arrow]
		if preview_wall_damage > 0:
			desc += " | 撞墙预估钝击 -%d" % preview_wall_damage
		if est["collided_with"] != &"":
			desc += " | 撞击 %s" % str(states.get(est["collided_with"], {}).get("name", est["collided_with"]))
	label.text = desc


## V4-12: pure read-only skill hover preview (no cell hovered yet).
## Highlights the skill's whole reachable range and, for push/pull skills, shows
## each affected unit's displacement arrow + destination + wall-impact estimate.
func _apply_skill_range_preview(spec: Dictionary, actor: Dictionary, origin: Vector2i) -> void:
	var board := _board()
	var states := _unit_states()
	var views := _cell_views()
	if board == null:
		return
	var facing := CombatResolver.get_facing(actor)
	var shape: StringName = spec.get("shape", &"single")
	var radius := int(spec.get("radius", 1))
	var range_set: Dictionary = {}
	for y in range(board.height):
		for x in range(board.width):
			var c := Vector2i(x, y)
			if board.get_terrain(c) == GridBoard.TerrainType.WALL:
				continue
			for entry in board.get_aoe_cells(origin, c, shape, radius, facing):
				range_set[entry["cell"]] = true
	for cell in range_set:
		if cell == origin:
			continue
		preview_range_cells.append(cell)
	if preview_range_cells.is_empty():
		return
	for cell in preview_range_cells:
		var view: Button = views.get(cell)
		if view != null:
			view.apply_range_preview(true)
	var push_dist := int(spec.get("push_distance", 0))
	if push_dist == 0:
		return
	var caster_is_player := bool(actor.get("is_player", false))
	var mode: StringName = &"push" if push_dist > 0 else &"pull"
	for cell in preview_range_cells:
		var uid := board.get_unit_at(cell)
		if uid == &"" or uid == _active_actor() or not states.has(uid):
			continue
		if int(states[uid].get("hp", 0)) <= 0:
			continue
		var dir := Vector2i(signi(cell.x - origin.x), signi(cell.y - origin.y))
		if dir == Vector2i.ZERO:
			dir = Vector2i.RIGHT if caster_is_player else Vector2i.LEFT
		var est: Dictionary = preview_displacement(uid, dir, absi(push_dist), mode)
		var move_dir := dir if mode == &"push" else -dir
		var wall_dmg := 0
		if bool(est["hit_wall"]):
			wall_dmg = int(round(float(actor.get("atk", 10)) * CombatResolver.COLLISION_DAMAGE_RATIO))
		var target_view: Button = views.get(cell)
		if target_view != null:
			target_view.apply_range_preview(true, dir_glyph(move_dir), wall_dmg)
		var dest_view: Button = views.get(est["final_cell"])
		if dest_view != null and est["final_cell"] != cell:
			dest_view.apply_preview(false, "", 0, true)


func clear_target_preview() -> void:
	hovered_cell = Vector2i(-1, -1)
	last_hovered_skill_index = HOVER_NONE
	preview_aoe_cells.clear()
	preview_range_cells.clear()
	preview_arrow = ""
	preview_wall_damage = 0
	preview_destination = Vector2i(-1, -1)
	var views := _cell_views()
	for cell in views:
		(views[cell] as Button).clear_preview()
	var label := _preview_label()
	if label != null:
		label.text = ""


## Pure read-only displacement estimation mirroring GridBoard.apply_displacement().
func preview_displacement(unit_id: StringName, step_dir: Vector2i, distance: int, mode: StringName) -> Dictionary:
	var board := _board()
	var start := Vector2i(-1, -1)
	if board != null:
		start = board.get_unit_cell(unit_id)
	var report := {
		"final_cell": start,
		"moved_tiles": 0,
		"hit_wall": false,
		"collided_with": &"",
	}
	var dir := Vector2i(signi(step_dir.x), signi(step_dir.y))
	if mode == &"pull":
		dir = -dir
	if board == null or start == Vector2i(-1, -1) or dir == Vector2i.ZERO or distance <= 0:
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


func preview_qualifies_knock(unit_id: StringName, cell: Vector2i, origin: Vector2i, spec: Dictionary, moved: int) -> bool:
	var push_dist := int(spec.get("push_distance", 0))
	if push_dist == 0:
		return false
	var threshold := maxi(1, int(spec.get("interrupt_on_knockback_tiles", 2)))
	if moved >= threshold:
		return true
	var dir := Vector2i(signi(cell.x - origin.x), signi(cell.y - origin.y))
	if dir == Vector2i.ZERO:
		dir = Vector2i.RIGHT if bool(_unit_states().get(_active_actor(), {}).get("is_player", false)) else Vector2i.LEFT
	var mode: StringName = &"push" if push_dist > 0 else &"pull"
	return bool(preview_displacement(unit_id, dir, absi(push_dist), mode).get("hit_wall", false))


func estimate_moved_tiles(unit_id: StringName, cell: Vector2i, origin: Vector2i, spec: Dictionary) -> int:
	var push_dist := int(spec.get("push_distance", 0))
	if push_dist == 0:
		return 0
	var dir := Vector2i(signi(cell.x - origin.x), signi(cell.y - origin.y))
	if dir == Vector2i.ZERO:
		dir = Vector2i.RIGHT if bool(_unit_states().get(_active_actor(), {}).get("is_player", false)) else Vector2i.LEFT
	var mode: StringName = &"push" if push_dist > 0 else &"pull"
	return int(preview_displacement(unit_id, dir, absi(push_dist), mode)["moved_tiles"])


static func dir_glyph(dir: Vector2i) -> String:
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
