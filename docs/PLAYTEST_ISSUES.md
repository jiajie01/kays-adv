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
./run_headless_checks.sh
# 期望输出 combined_exit_code=0（13 步）；重点看 logs/test_p0_wiring_feedback.log 全通过、logs/test_save.log 无 ERROR 行
```
