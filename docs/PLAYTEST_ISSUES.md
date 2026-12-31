# kays-adv 黑盒试玩问题记录（T-13）

- 记录日期：2026-12-31
- 试玩范围：据点接委托 → 迷宫节点推进/光照/营地 → 战斗（AT 条 + 7×3 网格）→ 轮回结算的完整 MVP 闭环
- 验证手段：
  - 无头点击流自检 `tools/test_ui_playthrough_headless.gd`（41 项断言，含 1280×720 控件越界检查，门禁 bit 32）
  - 隔离桌面 Godot 实机逐屏核对（GUI 启动项目，依次进入据点 / 迷宫 / 战斗 / 营地 / 轮回结算）
- 关联台账：`docs/WORKBUDDY_TASK_LEDGER.md`（M4 与 `Playthrough fixes` 行）

## 一、已修复问题

| 编号 | 严重度 | 现象 | 根因 | 修复 | 验证 |
|---|---|---|---|---|---|
| P-01 | 致命（流程死锁） | 战斗开局部分角色 CP 不足以释放任何技能（技能需 20/30/100 CP），且战斗中没有 0 CP 可选行动，轮到该角色时无按钮可点，战斗卡死 | 技能按钮只覆盖「消耗 CP 的战技」，缺少兜底行动 | `BattleScene` 新增「普通攻击 (0 CP / +15 CP)」与「防御蓄力 (+20 CP，推进 AT)」两个基础行动；技能按钮按当前角色 CP 实时启用/禁用，并以 `▶` 标记当前选中 | `test_ui_playthrough` 完整点击流通过；实机普攻命中 24→13、CP 15→30 正常 |
| P-02 | 致命 | 第二场战斗沿用上一场已消耗的棋盘、AT 队列与单位状态（阵亡/CP/位置残留），出现空场或无法行动 | 各场景一次性实例化，`BattleScene` 只在启动时初始化一次，切入战斗时未重置状态 | `BattleScene.reset_battle()` 重建棋盘、AT 队列、单位状态与日志；`MainController` 在切入 `&"battle"` 时调用 | `test_ui_playthrough` 二连战用例通过；实机连续两场战斗状态独立 |
| P-03 | 中（布局） | 各屏内容紧贴窗口边缘；委托列表文字不铺满整行，战斗网格未占满宽度 | 根容器无外边距；委托行 Label 未设置扩展填充；网格行未横向铺满 | `UiBuilder.make_root()` 统一 16px 边距；委托行 Label 设 `EXPAND_FILL`；战斗网格行铺满宽度 | 实机 1280×720 逐屏核对无贴边、无溢出；无头越界断言通过 |
| P-04 | 中（可读性） | 技能按钮在 CP 不足时全部禁用且无区分，玩家无法判断当前可行动作与已选技能 | 按钮状态未随当前行动者 CP 刷新，选中态无视觉标记 | 按钮启用态随当前角色 CP 动态刷新；选中项加 `▶` 前缀 | 实机与 `test_ui_playthrough` 均确认低 CP 角色仍可选普攻/防御 |
| P-05 | 高（门禁失真） | 首次修补后 `test_combat` 显示「3/3 通过」，但实际存在断言未执行、真假不分的隐患 | 新增 `class_name` 脚本后未重建 `.godot/global_script_class_cache.cfg`，旧缓存导致脚本加载不完整；同时暴露 `GridBoard.apply_displacement()` 对 `&"pull"` 未反转方向（拉拽被当成推击） | 用 `--headless --editor --quit` 重建类缓存；修正 `pull` 方向反转 | `test_combat` 由假通过变为 23/23 真通过；击退打断读条用例恢复有效 |
| P-06 | 中（机制未闭环，原 O-03） | AT 条「轮次」恒为 1，战斗结算 `rounds` 不增长；「每回合全队最多 1 次 S 技插队」实际按整场计算，用过一次后整场无法再插队 | `ATQueue.start_round_reset()` 只有定义和单元测试，`BattleScene` 从未调用 | `BattleScene` 跟踪本轮已行动的存活单位（`_round_acted`）：当所有存活单位都完成一次计入的 AT 回合后调用 `at_queue.start_round_reset()`；S 技插队产生的追加行动不计入回合，`_setup_combat()` / `reset_battle()` 清空跟踪 | `test_ui_playthrough` 新增 13 项断言：回合 1→2 正常推进、同回合第二次 S 技被拒且不扣 CP、新回合 S 技恢复可用 |
| P-07 | 中（设计项未落地，原 O-04） | 设计文档中的 5 项机制未接入玩法：延迟无单场 2 次上限、Haste 仅有负 `delay_at` 瞬移路径、`LightSystem` 修正未被战斗/地牢消耗、无朝向与背击、无设施升级 UI | 纯逻辑与表现层缺少对应字段/入口，或仅停留在数据结构（`building_levels`） | 1) `ATQueue.apply_delay()` 单目标单场上限 2 次，`CombatResolver` 第 3 次命中发 `delay_capped`，预览显示 `[延迟上限]`；2) `ATEntry` 增加 `haste_speed_bonus`/`haste_rounds_left`，`swift_reposition` 追加 +30% 速度 2 回合；3) `BattleScene` 将光照修正传入 `CombatResolver`（暴击率、敌方压力倍率），`DungeonMap` 按光照缩放遇敌率并在营火节点判定伏击；4) 单位增加 `facing`（我方右/敌方左），背击 ×1.25，预览提示「背击」，格子显示朝向箭头；5) 新增 `FacilitySystem` + `TownHub` 设施区（疗养院/委托板/锻造坊，Lv1→Lv3），效果接入营地、委托金币与队伍攻击 | `tools/test_o04_design_headless.gd` 172/172 通过（门禁 bit 1024）；主场景无头启动零报错 |
| P-08 | 低（表现层打磨，原 O-01） | 画面为纯文本最小功能版，战斗画面下方留白约 297px，迷宫/营地/结算屏留白约 480~555px | 各屏仅堆叠裸 Label/Button，缺少统一视觉主题与信息可视化区域 | 新增 `scripts/ui/UiTheme.gd` 统一深蓝 RPG 配色、面板/标题/按钮/血条样式；`UiBuilder.make_root()` 加全屏背板与可扩展布局；战斗屏加标题横幅、地形着色格子与底部「小队态势/敌方情报 + 战斗记录」仪表区；迷宫加路线卡片与光照风险条；营地加小队状态条与分区对话；结算屏加 Meta/Cycle Local 分区；顺带修复格子悬停信号参数重复绑定导致的运行时报错 | 各屏在 1280×720 下底部填充至 670~700px 且无溢出；`tools/test_o01_visual_headless.gd` 45/45 通过（门禁 bit 2048） |
| P-09 | 高（存档/场景接线未闭环） | SaveManager 只存 CycleStateData，队伍 HP/CP/压力、光照、补给、迷宫进度不落盘且 UI 无存读档入口；读坏文本时 `test_save.log` 出现 3 条引擎 `Parse Error`；战斗中切屏再切回被 `show_screen` 强制 `reset_battle()` 清空进度 | 存档只管 CycleState 不管 session 运行时；`SaveManager` 直接交给引擎解析坏文件；`MainController` 切入战斗无条件重置 | `SaveManager` 增坏文本首行 `[` 预检后隔离（77 断言不变且日志零 ERROR）；新增 `save_session_game`/`load_session_game` 把 session 快照写入侧车 `user://save_slot_1.session.json`（侧车损坏不影响主档且不打印引擎错误）；`MainController` 增 `save_progress`/`load_progress` 并接 `TownHub` 保存/读取按钮与 `DungeonMap` 保存按钮；`session.battle_session_active` 控制仅新遭遇/已结束战斗重置，战斗中切屏保留现场 | `test_save` 77/77 且 `logs/test_save.log` 无 `ERROR:`；新测试 `test_p0_wiring_feedback` 113/113 覆盖真实按钮存读档、侧车损坏回退、坏文本隔离、切屏保留战斗与撤退后新战斗 |
| P-10 | 中（P1 反馈与预览联调错位） | 原 hitstop 仅延迟震屏而飘字立即上浮（先飘字后震动），震屏结束硬回 `Vector2.ZERO`；`_fx_layer` 入树前设 anchors 尺寸可能为 0，`INTERRUPT!` 横幅非居中；切屏残留悬停预览；AT 标签 AoE 未传朝向与网格预览不一致；CP 不足时网格画红圈但 AT 无提示 | 顿帧无实际冻结与批处理；位置与 anchors 计算偏差；AT 标签与网格预览参数不同步 | `_trigger_hitstop` 批处理：顿帧期间暂停飘字/横幅 tween 并以独立叠加层闪白目标格，顿帧结束统一恢复 tween 并触发震屏，震屏记录并回到原 `position`；`_fx_layer` 入树后 `set_anchors_and_offsets_preset` 铺满；横幅对称 offset 居中；`reset_battle` 清理残留 tween 与特效节点；切出战斗屏清空悬停；AT 预览 `get_aoe_cells` 传同一 `actor_facing` 并在 CP 不足时提示；补真实控件信号链联调测试 | `test_p0_wiring_feedback` 覆盖（顿帧期间位置冻结→顿帧后释放、震屏复位、横幅居中、残留清理、按钮 `mouse_entered` → 格子 `mouse_entered` 信号链 AT+网格同步）；`test_p1_feedback` 27/27；门禁 13 步全绿 `combined_exit_code=0`（未改 `scripts/combat/` 核心公式） |
| P-11 | 中（O-02 真机抽查发现的 hover/交互通路缺陷） | V3-02 在 Godot 4.7.2 全屏实机以 OS 级真实鼠标移动抽查发现：1) CP 不足禁用按钮虽触发按钮悬停，但从按钮移向目标格时 `mouse_exited` 将预览重置回普攻，格子红圈/拉拽与 CP 提示退回 `普通攻击`；2) 暂离战斗、切据点后再继续战斗无纯 UI 入口，P-09 的 `battle_session_active` 只能由外部脚本触发；3) `DungeonMap` 只有保存按钮无读取按钮，与「TownHub / DungeonMap 的保存/读取按钮」要求不符 | 1) 仅依赖 `_hovered_skill_index` 表达预览技能，按钮 `mouse_exited` 后丢失上下文；2) 缺少非破坏性暂离/继续战斗按钮；3) `DungeonMap` 未接 `load_requested` 与 `LoadButton` | 1) `BattleScene` 增 `_last_hovered_skill_index`：悬停格子期间优先使用最近悬停技能预览，CP 不足时按钮与目标格提示均显式带「无 AT 变化预览」，AT tooltip 同步提示；禁用按钮加透明 `HoverCatcher`（`MOUSE_FILTER_PASS`）兜底 hover 且不改变 `Button.disabled` 语义；2) 新增「暂离现场」「继续战斗」（`DungeonMap` 与 `TownHub`）与「返回据点」非破坏性切换按钮；3) `DungeonMap` 增 `LoadButton` 与 `load_requested` 信号 | Godot 4.7.2 实机真鼠标复核：CP 不足按钮/格子均显示「CP 不足 (15/30)，无 AT 变化预览」；可释放技能悬停 AT `[延迟]` 与格子 AoE 红圈一致且移向格子不丢上下文；战斗→迷宫→据点→战斗后 HP/CP/位置/轮次完全一致；读档后金币 120→200、疗养院 Lv.2→Lv.1 恢复，引擎日志零报错；无头回归补入 `test_p0_wiring_feedback` |

修复后门禁：`./run_headless_checks.sh` → `combined_exit_code=0`（13 步全绿，具体断言数见台账 `Current Gate Status`）。

## 二、实机确认无问题的项

- 据点：委托板列表、接取交互、中文显示正常。
- 迷宫：节点路线、光照/补给数值、按钮启用态正确。
- 战斗：7×3 网格铺满宽度，单位 HP/CP、地形标记、按 CP 禁用技能、AT 预测条与战斗日志均正常。
- 全程无报错弹窗、无控件溢出、中文无乱码。

## 三、观察项与遗留（未修复，登记备查）

当前无遗留观察项。

> **O-02 已于 2026-12-31（V3-02）真机复核通过并关闭**：使用 computer-use 在 Windows 独立桌面启动 Godot 4.7.2 全屏实机（1280×720），以 OS 级真实光标移动与左键点击完成核对，截屏证据保存在本地 `logs/qa_v3/`（不入库）：
> - 技能悬停 → AT 条 `[延迟]` 标签高亮 → 移入目标格后网格红圈 AoE（含 `actor_facing`）与 AT 影响目标一致（如「炎线导力」AoE 2 格仅标中「哥布林矛兵 [延迟]」）。
> - CP 不足时禁用技能按钮与目标格预览均显式提示「CP 不足 (15/30)，无 AT 变化预览」，AT 标签不产生延迟/打断变化（抽查中顺带修复了移开按钮后预览跳回普攻的缺陷，归档为 P-11）。
> - 战斗中经「暂离现场」→ 迷宫「返回据点」→ 据点「继续战斗」切屏往返，战斗 HP/CP/位置/AT 顺序/轮次完整保留；撤退后再进新战斗正常重置。
> - `TownHub` / `DungeonMap` 的「保存进度」「读取进度」按钮启停正确（无存档禁用、有存档启用；重启客户端后仍保持启用），读档后金币与设施等级正确回滚，引擎运行日志零 `ERROR`。

> 原 O-01（表现层打磨）已修复并归档为 P-08；原 O-03（`start_round_reset()` 未被调用）已修复并归档为 P-06；原 O-04（5 项设计项未落地）已修复并归档为 P-07。

## 四、复验方式

```bash
GODOT_BIN="C:/Users/Z/AppData/Local/WorkBuddy-Apps/Godot4.7.2/godot.cmd" ./run_headless_checks.sh
# 期望输出 combined_exit_code=0（22 步，3708 项断言）；重点看 logs/test_p0_wiring_feedback.log 全通过、logs/test_save.log 无 ERROR 行、logs/test_v409_full_cycle.log = Passed: 151 | Failed: 0、logs/test_v410_observations.log = Passed: 194 | Failed: 0
```

---

## 五、V4-09 整轮回真机通关验收（2026-12-31）

- **验收范围**：Godot 4.7.2 真实窗口（非 `--headless`）实例化 `scenes/main/Main.tscn`，经真实 UI 回调完整手打一轮：据点天赋 → 接悬赏 → 委托逾期演化危机 → 迷宫路线自动切换 → 节点推进（2 战 + 营地 + 密室 + 战前恢复点 + Boss + 出口）→ 轮回结算 → 二周目继承。
- **验证手段**：工作区外实机驱动脚本 `capture_v409.gd`（`godot --path D:/code/kays-adv --script ...`），战斗策略与 `tools/balance_sim.gd` 同源贪心评分，固定种子（伏击 `20261231`，各战 `40961 + n`）；另以无头门禁脚本 `tools/test_v409_full_cycle_headless.gd`（147 断言）复刻同一整轮回。
- **产物**：`downloads/v409_report.json` + 11 张截图 `v409_01_town_start.png` ~ `v409_11_cycle2_town.png`。
- **关联台账**：`docs/V0_4_TASK_LEDGER.md`（V4-09 行与执行记录）

### 5.1 节奏、金币、天赋点实测数据

| 阶段 | 实测数据 |
|---|---|
| 开局（cycle 1 / day 1） | 金币 200、天赋点 2、路线 `standard_patrol`；凯 44 HP / 13 ATK、溟月 32 HP / 12 ATK |
| 天赋投入 | `tal_root_hp` + `tal_root_atk` 消耗 2 点 → 凯 52 HP / 15 ATK（天赋点 2→0） |
| 接取与逾期（day 4） | 接 `bounty_goblin_chief` 后推进 3 天 → 委托 `expired`、`goblin_chief_escaped`、危机 `crisis_village_siege`（5 天）active、路线自动切 `abyss_ascent`、横幅「危机演化 · 危机：村庄防御战」 |
| 节点 0 · 前庭·咒术（`abyss_cult`） | 敌方 5 单位（哥布林 / 英雄系正式贴图），2 回合胜（普攻 4 / 技能 2），战后均血 61.9%，金币 +60 |
| 节点 1 · 营火·休整（day 7） | 补给 3→2、均血 61.9%→86.9%；对话视角「双人互动」（「前排照旧交给我。」+ 溟月「收到，共鸣频道已经对齐啦～」）；火光形势「危机演化｜危机：村庄防御战 已接替失效的委托，压力比先前更重。」 |
| 节点 2 · 哨所·守卫（`shield_outpost`） | 2 回合胜（普攻 2 / 技能 4），战后均血 51.2%；委托 `crisis_village_siege` 完成（金币 +60 + 100、天赋点 0→2），金币 260→420，横幅「委托完成 · 危机：村庄防御战」 |
| 节点 3 · 密室·遗物 | 金币 +80（420→500），`abyss_amulet` 写入 Meta `carried_item_ids`，Cycle Local `inventory_ids` 仍为空 |
| 节点 4 · 战前·恢复点 | 均血 51.2%→76.2%、压力 24→4；实际回复 40%（基础 30% + 遗物 10%），横幅「战前恢复点 · 全队回复 40% 最大 HP」；二次领取被拒（`already_claimed`） |
| 节点 5 · 深处·守望者（`boss_abyss_warden`） | Boss 100 HP + 随从 14 HP ×2，共 5 单位（`boss_warden.png` 贴图），横幅「决战将至 · 终末守望者」；2 回合胜（普攻 4 / 技能 2），余血 41.7%，金币 +60（500→560）；Boss 触发 P3 强制插队与反制插队（音频 `s_craft` 计数 1） |
| 节点 6 · 出口 | 返回据点，`expedition_active=false` |
| 轮回结算 | day 12、金币 560（开局 200 + 两场普通战 120 + 委托完成 100 + 密室 80 + Boss 60）、声望 20、胜场 3、撤退 0、溟月羁绊 `hero_2` Lv.2、Meta 遗物 `abyss_amulet`、消耗品 0；**遗产代币 0**（20 声望 × 50% = 10，不足 20 兑换 1，见 O-05） |
| 二周目继承（cycle 2 / day 1） | 金币 200、声望 0、委托与世界旗标清空；天赋点 4（结算 2 + 新轮回 2）、已学天赋 / 遗物 / 羁绊保留；路线回 `standard_patrol`、补给 6、光照 100；队伍满 HP、CP 20、stress 0（凯 `max_hp` 保持 52） |

> 金币对账：200 →（`abyss_cult` +60）260 →（`shield_outpost` +60）320 →（危机委托完成 +100）420 →（密室 +80）500 →（Boss +60）560，全程无其他增减。

### 5.2 本次实机暴露并修复的缺陷

| 编号 | 严重度 | 现象 | 根因 | 修复 | 验证 |
|---|---|---|---|---|---|
| P-12 | 高（跨轮回状态） | 二周目开局队伍残血残压：凯 12/52 HP、溟月 23/32 HP、stress 20/8 | `CycleSummary._on_start_next_cycle()` 只清溟月弱态并重算天赋，未重置队伍 HP/CP/stress（属 Cycle Local 却在 Boss 战后原样带入新轮回） | `GameSession` 新增 `STARTING_CP = 20` 与 `reset_roster_for_new_cycle()`（HP→`max_hp`、CP→20、stress→0），`CycleSummary._on_start_next_cycle()` 在 `apply_job_talents` 之后调用 | 实机截图 `v409_11_cycle2_town.png` 双人满血；无头断言校验二周目双人满 HP、CP=20、stress=0 且 `max_hp` 保留 |
| P-13 | 高（音频） | BGM 实际不循环：进入据点后约一帧 `AudioStreamPlayer.playing` 回落 `false`，非无头实机全程静音 | `AudioManager._load_stream()` 对 `duplicate()` 后的 `AudioStreamWAV` 只设 `loop_mode = LOOP_FORWARD`，`loop_end` 仍为 0（空循环） | 同时写 `loop_begin = 0` 与 `loop_end = int(round(wav.get_length() * wav.mix_rate))`（BGM 22050 Hz × 8 s = 176400） | 探针复现 `loop_end=0` 时 1 帧停播、修复后 +30 帧仍 `playing=true`；实机 `v409_11_cycle2_town.png` 阶段 `bgm_playing=true`、`bgm_actual_plays=9`；无头断言覆盖 4 首 BGM 循环点 |
| P-14 | 中（布局） | 满 6 行日志时 720px 视口溢出：`TownHub` 日志 y=633..770、`DungeonMap` y=603..747 | `_log_label` 未限制可见行数，事件日志累积后超出底部 | `TownHub._log_label.max_lines_visible = 4` 且尾截断 6→3 行；`DungeonMap.max_lines_visible = 5` 且尾截断 6→4 行；`CampView` 6 行、`CycleSummary` 7 行作硬保护 | 实机全程各屏 `_layout_overflow` 为空；无头对 10 个屏幕状态逐项断言 |
| P-15 | 低（表现层） | 迷宫道具栏空提示「无（密室可获得道具）」被压成 1 字宽竖列 | `UiBuilder.add_label` 默认 `AUTOWRAP_WORD_SMART` + `SIZE_SHRINK_BEGIN`，长串在窄容器内逐字折行 | `DungeonMap._refresh_item_box()` 对前缀与空提示设 `autowrap_mode = TextServer.AUTOWRAP_OFF` | 实机截图 `v409_04_dungeon_abyss.png` 单行显示；无头断言 `autowrap_mode == AUTOWRAP_OFF` 且 `size.y < 28` |

### 5.3 实机确认无问题的项（V4-09 增量）

- **正式敌方立绘**：`abyss_cult`、`shield_outpost`、Boss 战均按 `enemy_*`→`goblin.png`、`boss_*`→`boss_warden.png` 正确渲染，无绿边、无错格、阵亡倒地帧正常。
- **音频**：实机 `actual_plays=107`、`bgm_actual_plays=9`、`current_bgm=bgm_town`、`bgm_playing=true`；事件触发计数 `hit_light 37 / hit_heavy 4 / crit 3 / downed 9 / status 26 / s_craft 1 / victory 3 / ui_click 23 / ui_confirm 1`；Boss 战正确切 `bgm_boss`。
- **危机演化链路**：逾期自动上线危机 → 路线自动切 `abyss_ascent` → 危机委托完成 → 下一步委托解锁，全程无需外部改状态。
- **Boss 阶段机制**：P3 强制插队与反制插队均通过真实战斗流程触发（`s_craft` 音效计数 1）。
- **布局**：据点（开局 / 演化后 / 二周目）、转职天赋、迷宫（进入 / 取宝后）、战斗、Boss 战、营地、轮回结算共 10 个屏幕状态 `_layout_overflow` 全为空。
- **存档与继承**：Meta（天赋 / 遗物 / 羁绊 / 天赋点）跨轮回保留，Cycle Local（金币 / 声望 / 委托 / 世界旗标 / 路线 / 补给 / 队伍状态）重置。

### 5.4 观察项（登记于 V4-09；O-05 ~ O-08 已在 V4-10 全部收束，见第六章）

| 编号 | 说明 | 建议 |
|---|---|---|
| O-05 | 单轮回结算声望 20 × 50% = 10 遗产代币，不足 20 兑换 1 枚，结算界面显示「遗产代币 0」易被误读为继承失效 | 后续可调继承比例或兑换门槛，或在结算界面注明「本轮累计 10，满 20 兑换 1」 |
| O-06 | 「决战将至 · 终末守望者」/「委托完成」横幅在切屏后仍停留右上角约 5 秒，进入轮回结算时与首行 Meta 文字短暂重叠（`v409_10_cycle_summary.png` 可见） | `MainController` 切入 `cycle` 屏时提前收束横幅，或将结算标题区下移 |
| O-07 | 本轮回 3 场战斗均 2 回合结束（含 Boss），节奏偏快；双人满血 + 天赋 + 恢复点下 Boss 100 HP 压力有限 | 与 V4-03 满血矩阵 100% 的模拟结论一致；待兵种 AI 分化 / Boss 多阶段后再评估 |
| O-08 | 长期遗留：敌方 AI 统一普攻、5 兵种共用 2 张贴图、音频为程序化芯片音 | 已登记于 `docs/V0_4_TASK_LEDGER.md` 现状盘点 |

> **复验命令**：`GODOT_BIN="C:/Users/Z/AppData/Local/WorkBuddy-Apps/Godot4.7.2/godot.cmd" ./run_headless_checks.sh` → 期望 `combined_exit_code=0`（22 步 / 3708 断言），其中 `logs/test_v409_full_cycle.log` 应为 `Passed: 151 | Failed: 0`。

---

## 六、V4-10 观察项收束验收（O-05 ~ O-08，2026-12-31）

### 6.1 变更清单

| 编号 | 处理 | 落点 |
|---|---|---|
| O-05 | 遗产代币改累计进度：Meta `legacy_progress`（0..19）结转已折算余数；结算界面 / 据点显示「累计进度 x/20」与折算预览；存档校验 `invalid_legacy_progress` | `CycleStateData`、`FacilitySystem.compute/settle_reputation_inheritance`、`CycleManager`、`SaveManager`、`CycleSummary`、`TownHub` |
| O-06 | 进入轮回结算时 `clear_event_banner()` 立即收起 Boss/委托横幅，结算首行 Meta 文字不再被遮挡 | `MainController.clear_event_banner()` / `show_screen(&"cycle")` |
| O-07 / O-08a | 兵种 AI 分化（纯逻辑 `EnemyIntentSystem`）：盾击 0.95x + AT 延迟 4 / 投石 1.0x 直线 2 格 / 扰袭 1.0x + AT 延迟 2 / 头目普攻 ↔ 重砸 1.3x 交替 / 咒术师读条「深渊咒炎」1.35x 菱格半径 1 + 10 压力（起始 AT 45），被 2 格击退或眩晕打断后下一动只能「反噬」0.5x；Boss 仍走 `BossPhaseController` | `scripts/combat/EnemyIntentSystem.gd`（新增，纯 `RefCounted`）、`BattleScene`、`tools/balance_sim.gd` |
| O-08b | 新增 4 张 256×320 兵种帧表（`goblin_shield.png` / `goblin_slinger.png` / `goblin_warlock.png` / `goblin_brute.png`），按 `unit_states.archetype` 选表，未知回落 `goblin.png` | `assets/battle/enemies/*`、`PixelUnitSprite`、`UnitView`、`BattleScene` |
| O-08c | 音频生成改为乐器化合成（拨弦 / 模态 / 弦乐群 / 簧片 / 管风琴 / 滤波噪声鼓组 / 卷积混响），覆盖同名 16 个 WAV；22050 Hz / 16-bit / mono、BGM 8.000 s 循环契约不变 | 工作区外 `generate_v405_audio.py`（旧版备份 `generate_v405_audio_chip_v1.py.bak`）→ `assets/audio/*.wav` |

### 6.2 数据与验证

- **平衡对照**（30 种子整轮，无天赋，`pre_boss_heal=0.30`）：新 AI `solo 战士 97% / 法师 100% / 弓手 30% / duo 战士 100% / 法师 17% / 弓手 0%`；HEAD 旧版基线 `97% / 100% / 30% / 100% / 17% / 0%`（一致）。`pre_boss_heal=0`：两版同为 `13% / 3% / 0% / 100% / 0% / 0%`。双通用天赋整轮全 100%。满血矩阵 12 种子 30 组合全 100%，回合数较 V4-09 实机「三战均 2 回合」拉长（`abyss_cult` 约 3.0 回合、Boss 约 3~5 回合）。
- **无头实机链路**（`test_v410_headless.gd`，194 断言）：`abyss_cult` 中 `enemy_2` 咒术师 `_enemy_turn` → 日志「开始吟唱「深渊咒炎」……（读条中：击退 2 格或眩晕可打断）」、AT 进度 45、`cast_skill_id = enemy_cinder_glyph`；`_resolve_enemy_cast` → 双英雄受伤、压力各 +18（`stress_delta 10` + 敌对命中 8）、`ai_actions = 1`；再次读条后 `hero_1` 2 格击退（撞墙）→ 日志「的读条被打断！」「的吟唱被打断，下一动只能反噬！」、`is_casting = false`、`ai_recast_block = 1`；下一动日志「发动「反噬」（读条被打断）」、`ai_actions = 2`、block 归零；再下一动恢复读条。
- **O-05 实测**：`legacy_progress` 默认 0；20 声望 × 50% = 10 → `legacy_gain 0 / progress_after 10`；再 20 声望 → `progress_total 20 / legacy_gain 1 / progress_after 0`；14 声望 × 3 轮 → 7 + 7 + 7 = 21 → +1 代币余 1。存档 `validate_state` 接受 0/19、拒绝 -1/20（`invalid_legacy_progress`），`save_game` 拒绝越界，临时槽往返保留 `legacy_progress`；`CycleManager.start_next_cycle()` 结转 6 + 10 = 16 且对越界 45 clamp 为 19；真实 UI 结算回调后 cycle 3 / 代币 0 / 进度 16 / 声望 0，日志「累计进度 6/20 → +0 遗产代币（进度余 16/20）」。
- **门禁**：`run_headless_checks.sh` 第 22 步（bit `2097152`，`test_v410_observations`），**22 步全绿，`combined_exit_code=0`，3708 断言，0 SCRIPT ERROR**（`test_v404_art` 250→732、`test_v409_full_cycle` 147→151、`test_v405_audio` 178 不变、`test_v410_observations` 194）。
- **实机截图**（真实窗口 `--path`，`capture_v410.gd`）：`downloads/v410_01_battle_patrol.png`（斥候 / 盾卫 / 头目三张不同贴图）、`v410_02_battle_shield_outpost.png`（塔盾盾卫 ×2 + 兜帽投石手）、`v410_03_battle_abyss_cult.png`（盾卫 + 紫袍咒术师 ×2）、`v410_04_town_legacy_progress.png`（据点摘要「遗产 0（6/20）」）、`v410_05_cycle_progress_no_banner.png`（结算屏「遗产代币 0（累计进度 6/20）」与「声望 20（按 50% 折算 10，累加进度 6/20 → 本轮 +0 遗产代币，结算后进度 16/20）」，右上角无横幅残留）。
- 宿主日志中的 WASAPI 初始化错误仍为无音频设备宿主限制，不影响无头门禁；`scripts/combat/` 既有的 `CombatResolver` / `ATQueue` / `GridBoard` 公式与 `data/` 未改动（仅新增纯逻辑 `EnemyIntentSystem.gd`）。

> **复验命令**：`GODOT_BIN="C:/Users/Z/AppData/Local/WorkBuddy-Apps/Godot4.7.2/godot.cmd" ./run_headless_checks.sh` → 期望 `combined_exit_code=0`（22 步 / 3708 断言），`logs/test_v410_observations.log` 应为 `Passed: 194 | Failed: 0`。
