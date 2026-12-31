extends Control

## Protagonist job-change & talent tree screen (Kai / hero_1 only).
## Presentation only: all rules run in pure JobTalentSystem (RefCounted).

signal navigate(screen_id: StringName)
signal save_requested
signal load_requested

## Batch2 art wiring: talent icons load softly by talent id; missing files keep text-only buttons.
const TALENT_ICON_DIR := "res://assets/ui/talent_icons/"
const TALENT_ICON_MAX_WIDTH := 24

var session: GameSession
var _summary_label: Label
var _job_box: VBoxContainer
var _talent_root_box: Container
var _branches_box: HBoxContainer
var _root_branch_label: Label
var _branch_boxes: Dictionary = {}
var _respec_button: Button
var _load_button: Button
var _feedback_label: Label
var _log_label: Label
var _party_strip: PartySpriteStrip


func _ready() -> void:
	var root := UiBuilder.make_root(self, 6)
	var header := UiTheme.make_header(root, "主角转职与天赋树 · 凯", UiTheme.GOLD, 18)
	_summary_label = UiBuilder.add_label(root, "", 13, UiTheme.CYAN)
	_party_strip = PartySpriteStrip.attach_to_header(self, header)

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(body)

	# Left column: dynamic job cards (scrollable for many jobs) + economy help + actions + feedback/log.
	var left_col := VBoxContainer.new()
	left_col.add_theme_constant_override("separation", 6)
	left_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_col.size_flags_stretch_ratio = 1.05
	body.add_child(left_col)

	var job_sec := UiTheme.make_section(left_col, "职业转换（据点内自由转职）", UiTheme.GOLD)
	var job_panel := job_sec.get_parent() as Control
	if job_panel != null:
		job_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
		job_panel.size_flags_stretch_ratio = 1.25
	var job_scroll := ScrollContainer.new()
	job_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	job_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	job_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	job_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	job_sec.add_child(job_scroll)
	_job_box = VBoxContainer.new()
	_job_box.add_theme_constant_override("separation", 4)
	_job_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	job_scroll.add_child(_job_box)

	var econ := JobTalentSystem.get_economy()
	var help_text := (
		"天赋点：初始 %d 点；完成普通委托 +%d、主线委托 +%d（每次委托一次性）；开启新轮回 +%d。跨轮回永久继承，洗点全额返还。"
		% [int(econ.get("initial_points", 2)), int(econ.get("quest_points", 1)),
			int(econ.get("quest_points", 1)) + int(econ.get("main_quest_extra_points", 1)),
			int(econ.get("cycle_points", 2))]
	)
	UiBuilder.add_label(left_col, help_text, 12, UiTheme.MUTED)
	UiBuilder.add_label(left_col, "提示：据点内自由转职；若已有进行中的战斗，该场战斗保持入场时的职业与技能配置。", 11, UiTheme.MUTED)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 5)
	left_col.add_child(actions)
	_respec_button = UiBuilder.add_button(actions, "洗点（全额返还）", Callable(self, "_on_respec"), "ally")
	_respec_button.name = "RespecButton"
	_respec_button.custom_minimum_size = Vector2(130, 32)
	var save_btn := UiBuilder.add_button(actions, "保存进度", Callable(self, "_on_save"), "normal")
	save_btn.name = "SaveButton"
	save_btn.custom_minimum_size = Vector2(96, 32)
	_load_button = UiBuilder.add_button(actions, "读取进度", Callable(self, "_on_load"), "normal")
	_load_button.name = "LoadButton"
	_load_button.custom_minimum_size = Vector2(96, 32)
	var back_btn := UiBuilder.add_button(actions, "返回据点", Callable(self, "_on_back"), "primary")
	back_btn.name = "BackButton"
	back_btn.custom_minimum_size = Vector2(100, 32)

	_feedback_label = UiBuilder.add_label(left_col, "", 12, UiTheme.GREEN)
	_feedback_label.name = "FeedbackLabel"
	_log_label = UiBuilder.add_label(left_col, "", 11, UiTheme.MUTED)
	_log_label.size_flags_vertical = Control.SIZE_EXPAND_FILL

	# Right column: root talents (flow wrap) + dynamic branch columns (scrollable when many jobs).
	var right_col := VBoxContainer.new()
	right_col.add_theme_constant_override("separation", 6)
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.size_flags_stretch_ratio = 1.0
	body.add_child(right_col)

	var tal_sec := UiTheme.make_section(right_col, "天赋树（根基全职业通用 · 分支仅对应职业生效）", UiTheme.PURPLE)
	_root_branch_label = UiBuilder.add_label(tal_sec, "通用根基（任意职业生效）", 12, UiTheme.CYAN)
	_talent_root_box = HFlowContainer.new()
	_talent_root_box.add_theme_constant_override("separation", 6)
	_talent_root_box.add_theme_constant_override("h_separation", 6)
	_talent_root_box.add_theme_constant_override("v_separation", 6)
	tal_sec.add_child(_talent_root_box)

	var branch_scroll := ScrollContainer.new()
	branch_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	branch_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	branch_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	branch_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	tal_sec.add_child(branch_scroll)

	_branches_box = HBoxContainer.new()
	_branches_box.add_theme_constant_override("separation", 6)
	_branches_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_branches_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	branch_scroll.add_child(_branches_box)

	refresh()


func refresh() -> void:
	if session == null or _job_box == null:
		return
	var st: CycleStateData = GameState.get_cycle_state()
	var cur_job := JobTalentSystem.get_job_id(st)
	for hero in session.roster:
		if StringName(str(hero.get("id", ""))) == &"hero_1":
			_summary_label.text = "主角 凯：当前职业【%s】 | HP %d/%d | 攻击 %d | 速度 %.1f | 可用天赋点 %d | 已学天赋 %d/%d" % [
				JobTalentSystem.get_job_name(cur_job), int(hero.get("hp", 0)), int(hero.get("max_hp", 1)),
			int(hero.get("atk", 0)), float(hero.get("speed", 0.0)), st.talent_points,
			st.unlocked_talents.size(), JobTalentSystem.get_talent_ids().size()
			]
			break

	_load_button.disabled = not SaveManager.has_save()
	_respec_button.disabled = st.unlocked_talents.is_empty()

	if _party_strip != null:
		_party_strip.refresh_from_roster(session.roster)

	UiBuilder.clear_children(_job_box)
	for def in JobTalentSystem.get_job_list():
		var jid := StringName(str(def.get("id", "")))
		var is_cur := jid == cur_job
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		_job_box.add_child(row)

		var info_box := VBoxContainer.new()
		info_box.add_theme_constant_override("separation", 1)
		info_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(info_box)

		var stats := JobTalentSystem.get_effective_stats(st, jid)
		var title_lbl := Label.new()
		title_lbl.text = ("%s  【当前职业】" % str(def.get("name", jid))) if is_cur else str(def.get("name", jid))
		UiTheme.style_label(title_lbl, 13, UiTheme.GOLD if is_cur else UiTheme.CYAN)
		info_box.add_child(title_lbl)

		var names: Array[String] = []
		for sid_var in def.get("skill_ids", []):
			names.append(_skill_display_name(StringName(str(sid_var))))
		if names.is_empty():
			names.append("-")
		var sc_name := _skill_display_name(StringName(str(def.get("s_craft_id", ""))))
		var detail_lbl := Label.new()
		detail_lbl.text = "HP %d 攻 %d 速 %.1f | 战技：%s | S：%s" % [
			int(stats["max_hp"]), int(stats["atk"]), float(stats["speed"]),
			"/".join(names), sc_name
		]
		detail_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		UiTheme.style_label(detail_lbl, 11, UiTheme.TEXT if is_cur else UiTheme.MUTED)
		info_box.add_child(detail_lbl)

		var btn := UiBuilder.add_button(row, "当前职业" if is_cur else "转职", Callable(self, "_on_select_job").bind(jid), "primary" if is_cur else "normal")
		btn.name = "JobButton_" + String(jid)
		btn.custom_minimum_size = Vector2(92, 32)
		btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		btn.disabled = is_cur

	_refresh_talent_buttons(st, cur_job)

	var tail := session.event_log.slice(maxi(0, session.event_log.size() - 3))
	_log_label.text = "记录：\n" + "\n".join(tail)


func _refresh_talent_buttons(st: CycleStateData, cur_job: StringName) -> void:
	UiBuilder.clear_children(_talent_root_box)
	UiBuilder.clear_children(_branches_box)
	_branch_boxes.clear()

	var root_branch_id := JobTalentSystem.get_root_branch_id()
	var root_def := JobTalentSystem.get_talent_branch(root_branch_id)
	if _root_branch_label != null and not root_def.is_empty():
		_root_branch_label.text = str(root_def.get("title", root_def.get("label", "通用根基")))

	# Build branch columns purely from config (no hardcoded job list).
	for b_def in JobTalentSystem.get_talent_branches():
		var branch_id := StringName(str(b_def.get("id", "")))
		if branch_id == root_branch_id:
			continue
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 5)
		col.custom_minimum_size = Vector2(156, 0)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_branches_box.add_child(col)
		_branch_boxes[branch_id] = col

		var b_jobs: Array = b_def.get("jobs", [])
		var is_active_branch := b_jobs.has(cur_job) or (b_jobs.is_empty() and branch_id == cur_job)
		var col_color: Color = b_def.get("color", UiTheme.CYAN)
		var hl := Label.new()
		hl.text = str(b_def.get("label", b_def.get("title", String(branch_id)))) + ("（当前生效）" if is_active_branch else "")
		hl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		UiTheme.style_label(hl, 12, col_color)
		col.add_child(hl)

	for tid in JobTalentSystem.get_talent_ids():
		var node := JobTalentSystem.get_talent_def(tid)
		var branch := StringName(str(node.get("branch", root_branch_id)))
		var learned := st.unlocked_talents.has(tid)
		var check := JobTalentSystem.can_learn(st, tid)
		var cost := int(node.get("cost", 1))
		var is_root := branch == root_branch_id or not _branch_boxes.has(branch)
		var short_desc := _wrap_text(str(node.get("desc", "")), 12)
		var status_line := str(check.get("reason", ""))
		var text := "%s（%d点）\n%s\n%s" % [str(node.get("name", tid)), cost, short_desc, status_line]
		var kind := "ally" if learned else ("primary" if bool(check.get("ok", false)) else "normal")
		var parent_box: Container = _talent_root_box if is_root else (_branch_boxes[branch] as VBoxContainer)
		var btn := UiBuilder.add_button(parent_box, text, Callable(self, "_on_learn_talent").bind(tid), kind)
		UiTheme.style_button(btn, kind, 11)
		btn.name = "TalentButton_" + String(tid)
		# Batch2: attach the talent icon when the asset exists (soft load, never breaks text-only fallback).
		var tex := _talent_icon_for(tid)
		if tex != null:
			btn.icon = tex
			btn.expand_icon = true
			btn.add_theme_constant_override("icon_max_width", TALENT_ICON_MAX_WIDTH)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(180, 60) if is_root else Vector2(0, 66)
		btn.disabled = learned or not bool(check.get("ok", false))
		btn.tooltip_text = str(node.get("desc", "")) + " | " + status_line


func _talent_icon_for(talent_id: StringName) -> Texture2D:
	var path := TALENT_ICON_DIR + String(talent_id) + ".png"
	if not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D


func _skill_display_name(skill_id: StringName) -> String:
	if skill_id == &"":
		return "-"
	var path := "res://data/skills/%s.tres" % String(skill_id)
	if ResourceLoader.exists(path):
		var res: SkillData = load(path) as SkillData
		if res != null and res.skill_name != "":
			return res.skill_name
	return String(skill_id)


static func _wrap_text(s: String, per_line: int) -> String:
	if s.length() <= per_line:
		return s
	var lines: Array[String] = []
	var idx := 0
	while s.length() - idx > per_line:
		var cut := idx + per_line
		# Prefer breaking right after Chinese list/clause punctuation within the window.
		var punct_cut := -1
		for k in range(cut - 1, idx + 3, -1):
			if s.substr(k, 1) == "、" or s.substr(k, 1) == "，":
				punct_cut = k + 1
				break
		if punct_cut > idx:
			cut = punct_cut
		# Never split numeric tokens such as +12, +1.5 or 8%.
		while cut < s.length() and cut > idx:
			var prev_ch := s.substr(cut - 1, 1)
			var next_ch := s.substr(cut, 1)
			var prev_num := prev_ch.is_valid_int() or prev_ch == "+" or prev_ch == "."
			var next_num := next_ch.is_valid_int() or next_ch == "%" or next_ch == "."
			if not (prev_num and next_num):
				break
			cut += 1
		lines.append(s.substr(idx, cut - idx))
		idx = cut
	lines.append(s.substr(idx))
	return "\n".join(lines)


func _on_select_job(job_id: StringName) -> void:
	if session == null:
		return
	var st: CycleStateData = GameState.get_cycle_state()
	if session.change_protagonist_job(st, job_id):
		_feedback_label.text = "凯已转职为【%s】，属性与技能组已切换。" % JobTalentSystem.get_job_name(job_id)
		_feedback_label.add_theme_color_override("font_color", UiTheme.GREEN)
		session.log_event("凯转职为【%s】。" % JobTalentSystem.get_job_name(job_id))
	else:
		_feedback_label.text = "转职失败：未知职业。"
		_feedback_label.add_theme_color_override("font_color", UiTheme.RED)
	refresh()


func _on_learn_talent(talent_id: StringName) -> void:
	var st: CycleStateData = GameState.get_cycle_state()
	if JobTalentSystem.learn_talent(st, talent_id):
		session.apply_job_talents(st, false)
		var tname := str(JobTalentSystem.get_talent_def(talent_id).get("name", talent_id))
		_feedback_label.text = "习得天赋【%s】！剩余天赋点 %d。" % [tname, st.talent_points]
		_feedback_label.add_theme_color_override("font_color", UiTheme.GREEN)
		session.log_event("凯习得天赋：%s。" % tname)
	else:
		_feedback_label.text = "无法学习该天赋（前置未满足、点数不足或已习得）。"
		_feedback_label.add_theme_color_override("font_color", UiTheme.RED)
	refresh()


func _on_respec() -> void:
	var st: CycleStateData = GameState.get_cycle_state()
	var refund := JobTalentSystem.respec_talents(st)
	session.apply_job_talents(st, false)
	_feedback_label.text = "洗点完成：已返还 %d 点天赋点（当前可用 %d 点）。" % [refund, st.talent_points]
	_feedback_label.add_theme_color_override("font_color", UiTheme.GOLD)
	session.log_event("天赋洗点，返还 %d 点天赋点。" % refund)
	refresh()


func _on_save() -> void:
	save_requested.emit()


func _on_load() -> void:
	load_requested.emit()


func _on_back() -> void:
	navigate.emit(&"town")
