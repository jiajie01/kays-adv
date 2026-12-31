# kays-adv — WorkBuddy 协作交接文档（直接复制此段）

## 1. 项目定位
- 引擎：**Godot 4.x**（GDScript 2.0，强制类型注解）。
- 目标目录：`D:/code/kays-adv`
- 玩法架构：
  - **探索层**：《暗黑地牢》式节点走廊、光照衰减、补给消耗、营地降压与撤退止损。
  - **战斗层**：《空之轨迹》式 AT 时间轴（插队/延迟/读条打断）+ 7×3 网格位移（推/拉/撞墙/AoE）+ CP 与压力双轨。
  - **剧情/委托/主线**：《轮回与梦之旅人》式群像委托、天数倒计时过期演化、跨轮回继承（Meta Progression）与轮回重置（Cycle Local）隔离。

## 2. 架构与协作红线（AGENTS.md 核心）
1. **层间解耦**：
   - `autoload/`：`EventBus`、`GameState`、`QuestManager`、`CycleManager`（只管信号与状态，不碰场景树动画）。
   - `scripts/combat/` & `scripts/dungeon/`：纯 `RefCounted` 逻辑（`ATQueue`、`GridBoard`、`CombatResolver`），必须可脱离节点跑无头自检。
   - `scenes/`：只负责表现层、输入与预览，绝不在运行时修改 `.tres` 模板。
2. **导表唯一源**：技能统一维护在 `data/skills/mvp_skills.json`，通过 `tools/import_skills.gd` 批量生成 `data/skills/*.tres`，不要手改 `.tres`。
3. **场景安全**：严禁全量重写 `.tscn`，每次只做最小增量改动并核对 `EventBus` 信号连接。
4. **门禁要求**：每次改完核心逻辑或脚本，必须运行 `./run_headless_checks.sh` 并检查 `logs/`，确保 `combined_exit_code=0`。

## 3. 当前基线与关键路径
- 协作规范：`AGENTS.md`
- 设计文档：`docs/DESIGN_DOC.md`
- MVP 台账：`docs/WORKBUDDY_TASK_LEDGER.md`（T-01 ~ T-12）
- 技能配置：`data/skills/mvp_skills.json`
- 核心脚本：`scripts/combat/ATQueue.gd`、`GridBoard.gd`、`CombatResolver.gd`
- 全局单例：`autoload/EventBus.gd`、`GameState.gd`、`QuestManager.gd`、`CycleManager.gd`
- 门禁与自检：`run_headless_checks.sh`、`tools/import_skills.gd`、`tools/test_combat_headless.gd`、`tools/test_cycle_quest_headless.gd`

## 4. 下一步执行队列（V0.2：T-13 ~ T-20）
请先阅读 `AGENTS.md` 和 `docs/DESIGN_DOC.md`，然后按批次推进，每批结束必须跑 `./run_headless_checks.sh` 汇报结果：

- **P0（先稳底线）**
  - `T-13`：配合记录端到端黑盒通关问题到 `docs/PLAYTEST_ISSUES.md`。
  - `T-14`：新增 `autoload/SaveManager.gd`，将 `CycleStateData` 落盘到 `user://save_slot_1.tres`，支持读档校验与坏档兜底，并注册到 `project.godot`。
  - `T-15`：新增 `tools/test_save_headless.gd` 并接入 `run_headless_checks.sh`（退出码位掩码扩展 `8=save`）。
- **P1（打击感与反馈，不改纯逻辑数学公式）**
  - `T-16`：悬停技能时在 AT 条上实时高亮被延迟/打断/插队的目标槽位（复用 `ATQueue.preview_order()`）。
  - `T-17`：选目标格时显示 AoE 红圈、推/拉方向箭头与撞墙预估钝击伤害（只读 `GridBoard.get_aoe_cells()`）。
  - `T-18`：挂接 `&"damage"` / `&"cast_interrupted"` 事件，实现受击停顿、微震屏、伤害飘字与 `INTERRUPT!` 提示。
- **P2（内容扩充）**
  - `T-19`：在 `data/skills/mvp_skills.json` 扩充至 4 名差异化同伴（前排破甲/游侠拉扯/导力读条/降压辅助），每人 3 战技 + 1 S 技，重新导表通过。
  - `T-20`：补充 5~6 个有前后因果的委托（含 2 条过期演化危机链）+ 1 个带阶段反制插队的关底 Boss。
