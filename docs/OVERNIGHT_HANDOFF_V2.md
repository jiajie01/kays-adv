# 第二轮过夜编排 · 最终晨间交接报告（OVERNIGHT_HANDOFF_V2）

- **编排轮次**：第二轮过夜多 Agent 串行编排（基线 `70205ba` → Wave 1 → Gate 1 → Wave 2 → Gate 2 → Wave 3 GateV2）
- **引擎 / 二进制**：Godot 4.7.2（`4.7.2.stable.official.ed1daf0bf`），`C:/Users/Z/AppData/Local/WorkBuddy-Apps/Godot4.7.2/godot.cmd`（PATH 中无 `godot`，须显式指定 `GODOT_BIN`）
- **仓库路径**：`D:/code/kays-adv`
- **推送纪律**：本轮全部提交均为**仅本地 `git commit`，未执行任何 `git push`**；`logs/` 目录被 `.gitignore` 忽略，报告类日志保留在本地磁盘留档、不强行入库。

---

## 一、各阶段执行状态表

| 阶段 | 负责 Agent | 严格白名单（仓库内文件） | 状态 | Commit hash | 关键门禁 / 交付结果 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| Wave 1 · 资产审计与 Prompt | Agent-AssetsV2 | `tools/verify_batch2_assets_v2.py`（新增）、`docs/BATCH2_PROMPTS.md`（新增）、`logs/overnight_v2_assets.md`（gitignore 日志） | 完成 | 合并提交于 Wave 1 `eb4eb369b1adb82454bbffa52687eb3cea65e9b6` | 只读 PIL 校验 `SUMMARY: PASS=23 WARN=23 FAIL=0`（退出码 0）；第一批 27 张 PNG 均已落盘接线（复用旧校验 `PASS=25 WARN=8 FAIL=0`），确认两类规划缺口均为「文件缺失 + 未接线」；输出 18 项缺口中英双语 Prompt。 |
| Wave 1 · 溟月与天赋骨架 | Agent-Mingyue | `data/skills/mvp_skills.json`（仅 `hero_2.notes`）、`data/skills/companions/hero_2.tres`（导表自动再生成，仅 notes）、`data/talents/protagonist_talents.json`、`tools/import_skills.gd`、`scripts/ui/CampView.gd`、`scripts/ui/TownHub.gd` | 完成 | 合并提交于 Wave 1 `eb4eb369b1adb82454bbffa52687eb3cea65e9b6` | 武器 5 键白名单与数值不动；执律/守夜/溯梦扩为各 6 个共 18 个只读修正器（`mode: "read_only"`），导表校验 `tier`/`req` DAG 无环与数值；UI 汤勺光效提示与溟月专属台词落位。 |
| Gate 1 | 编排方门禁（Orchestrator） | 只读全量门禁与提交 | 一次通过 | `eb4eb369b1adb82454bbffa52687eb3cea65e9b6` | 24 步全 `exit=0`、`combined_exit_code=0`、0 `SCRIPT ERROR`、23 个测试 `Passed` 合计 **4356**；`import_skills.gd` 退出码 0；零回滚。 |
| Wave 2 · 路线/侧车 | Agent-RouteV2 | `scripts/dungeon/RouteTemplates.gd`、`scripts/ui/DungeonMap.gd`、`autoload/SaveManager.gd`、`tools/test_dungeon_headless.gd` | 完成 | 合并提交于 Wave 2 `3df87ae5cd49d08ee93454b654a90f94c8b041f3` | 路线只读校验与 `cave_preview` 只读字段、`side_branch_info()` 深拷贝访问器；行军视差 tween 与「行军暂停」提示（零新增场景子节点）；侧车 `snapshot_version: 2` 与隔离校验/容错；`test_dungeon` 77→**227**（+150 断言）。 |
| Wave 2 · UI/音频/锚点打磨 | Agent-PolishUI | `scripts/ui/BattleScene.gd`（净增 1 行至 **1390** 行）、`scripts/ui/ATBar.gd`、`scripts/ui/BattlePreviewController.gd`、`scripts/ui/BattleFXLayer.gd`、`scripts/ui/UiTheme.gd`、`scripts/ui/UnitView.gd`、`scripts/ui/PixelUnitSprite.gd`、`autoload/AudioManager.gd` | 完成 | 合并提交于 Wave 2 `3df87ae5cd49d08ee93454b654a90f94c8b041f3` | 三景语义色调、飘字色相差与扇形错位防重叠、ATBar 读条紫框与三态框色、BGM 0.25s 淡入与 duck 冷却节流、换表后脚底锚点与阴影重同步；`BattleScene.gd` 行数契约 `1101..1449` 内（1390）。 |
| Gate 2 | 编排方门禁（Orchestrator） | 只读全量门禁与提交 | 一次通过 | `3df87ae5cd49d08ee93454b654a90f94c8b041f3` | 24 步全 `exit=0`、`combined_exit_code=0`、0 `SCRIPT ERROR`、测试断言合计 **4506**；`import_skills.gd` 退出码 0；零回滚。 |
| Wave 3 · 压测与最终门禁 | Agent-GateV2 | 仓库内仅 `logs/overnight_balance_v2.md`（新建，gitignore）、`logs/overnight_blockers_v2.md`（补全，gitignore）、`docs/OVERNIGHT_HANDOFF_V2.md`（新建，唯一 `git add` 文件）；原始压测/校验输出留档 `logs/*.txt` 与 `logs/gate_v2_final.log`（均 gitignore）；Temp 临时 runner 已删 | 完成 | 本报告提交（message：`docs(overnight-v2): Wave3压测报告与第二轮晨间交接报告`，父提交 `3df87ae...`；自引用 hash 见提交后 `git log`，工作区保持干净） | 最终全量门禁 24 步全 `exit=0`、`combined_exit_code=0`、23 个测试 `Passed` 合计 **4506**、`SCRIPT ERROR=0`；`balance_sim` 4 组全 exit=0；`test_v403` 直跑 209/209；`test_v409` 11 组种子全 151/151；两份资产只读校验 exit=0；`scripts/combat/` 相对 `70205ba` 零 diff；零回滚、未 push。 |

---

## 二、改动文件清单（按 Wave 归类）

- 核实命令：`git diff --name-status 70205ba HEAD`（截至 Wave 2 提交 `3df87ae` 共 **20 个 tracked 文件**：`M` 18 个、`A` 2 个；合计 `20 files changed, 2732 insertions(+), 99 deletions(-)`）。
- 加上 Wave 3 本报告提交新增的 `docs/OVERNIGHT_HANDOFF_V2.md`（`A`）后，相对 `70205ba` 的最终 tracked 变更文件共 **21 个**（`M` 18 个、`A` 3 个），与下方清单一一对应，无其它 tracked 文件改动。
- `logs/` 下的交付物（`logs/overnight_v2_assets.md`、`logs/overnight_balance_v2.md`、`logs/overnight_blockers_v2.md`、压测原始输出 `.txt` 与 `logs/gate_v2_final.log`）因 `.gitignore` 忽略不入库（上一轮 `logs/overnight_balance_report.md` 亦同此处理）。

### Wave 1（`70205ba` → `eb4eb36`，8 个文件）

| 状态 | 文件 | 关键改动摘要 |
| :--- | :--- | :--- |
| A | `tools/verify_batch2_assets_v2.py` | 第二批规划缺口只读 PIL 校验脚本：检查 11 天赋图标、5 战斗半身像、2 光照遮罩/光晕共 18 项规划缺口及第一批落盘情况，区分「文件缺失+未接线」与「已落盘未接线」等 disposition；不启动 Godot、不建目录、不写 PNG/`.import`/缓存。实测 `PASS=23 WARN=23 FAIL=0`，exit 0。 |
| A | `docs/BATCH2_PROMPTS.md` | 18 项规划缺口（11 天赋图标、5 战斗半身像、2 光照遮罩/光晕）的中英双语生成 Prompt、像素尺寸/调色板/透明通道规格与运行时挂接路径说明。 |
| M | `data/skills/mvp_skills.json` | `hero_2.notes` 补充武器光效/补给契约说明；`weapon` 5 键白名单与全部战斗数值不动。 |
| M | `data/skills/companions/hero_2.tres` | 由 `tools/import_skills.gd` 导表自动更新（仅 `notes` 字段同步），未手工改文本。 |
| M | `data/talents/protagonist_talents.json` | 主角三系（执律 `discipline` / 守夜 `nightwatch` / 溯梦 `dreamtrace`）由骨架扩为每支 6 个、共 18 个只读修正器（带 `tier`/`req` 前置关系），仍保持 `mode: "read_only"`。 |
| M | `tools/import_skills.gd` | 新增主角天赋配置校验：`tier`/`req` 依赖 DAG 无环检测与修正器数值合法性校验；导表流程同步产出 `hero_2.tres` notes。 |
| M | `scripts/ui/CampView.gd` | 营火规则行显示溟月汤勺光效状态；`_on_rest()` 追加第 5 行以内的溟月专属台词（充足 / 认错恢复 / 低粮恐慌三种状态）。 |
| M | `scripts/ui/TownHub.gd` | `_log_label` 首行显示汤勺光效提示，并保留最近 2 条日志；不新增任何场景子节点。 |

### Wave 2（`eb4eb36` → `3df87ae`，12 个文件）

| 状态 | 文件 | 关键改动摘要 |
| :--- | :--- | :--- |
| M | `scripts/dungeon/RouteTemplates.gd` | 新增 `KNOWN_QUEST_IDS`、`validate_towns()`、`validate(route_id, template_override)`；新增 `cave_preview` 只读字段与 `side_branch_info()` 深拷贝只读访问器（`side_branch.locked=true` 与岔路「暂未开放」行为不变）。 |
| M | `scripts/ui/DungeonMap.gd` | 城邦标题与委托板提示；复用既有 `_bg_banner` 实现林间行军视差 tween；`_log_label` 与 tooltip 增加「行军暂停」提示；含 `_parallax_steps` / `march_feedback_state()`，全程零新增场景子节点。 |
| M | `autoload/SaveManager.gd` | 侧车快照新增 `snapshot_version: 2`（原 `version` 保持 `1`）；新增 `SIDECAR_FORBIDDEN_META_KEYS`、`validate_sidecar_isolation()`、`sidecar_summary()`、`resolve_snapshot_route_id()`；light 钳制 0..100、supplies 非负钳制与非数值容错（`_safe_int`）。只读写侧车 `session` 快照，未往 `CycleStateData` 写局内字段。 |
| M | `tools/test_dungeon_headless.gd` | 断言由 77 扩至 **227**（+150）：双城委托一致性、洞穴只读预览配置、侧车边界值/损坏 JSON/隔离校验，以及真实 `.tres` 主档 + `.session.json` 侧车双档隔离往返测试。 |
| M | `scripts/ui/UiTheme.gd` | 新增 `TONE_TOWN`（暖琥珀）/`TONE_DUNGEON`（冷青）/`TONE_BATTLE` 语义色调与 `scene_tone_for` / `apply_scene_button_tone`；backdrop `bg_color` 保持 `UiTheme.BG` 以守 `test_o01` 契约，文字对比度 >9:1。 |
| M | `scripts/ui/BattleFXLayer.gd` | 重排 `FLOAT_KINDS` 色相差：`interrupt` 改电光紫避开 `crit` 金黄，新增 `heal` 绿；新增 `lane_offset_for()` 扇形错位与包围盒防重叠（保持在 AT 安全线以下）；`duck_bgm` 优先委托 `AudioManager`。 |
| M | `scripts/ui/ATBar.gd` | `build(...)` 新增第 6 可选参 `casting_uids`；读条紫框高亮 / 即将行动青框 / 当前行动金框（仅首个活跃槽标 `▶`）。 |
| M | `scripts/ui/BattlePreviewController.gd` | 通过 `at_queue.get_entry_snapshot(uid).is_casting` 收集读条单位 uid 列表，传给 `ATBar` 第 6 参。 |
| M | `autoload/AudioManager.gd` | 新增 `BGM_FADE_IN_SEC = 0.25` 切曲线性淡入、`duck_bgm(duration, amount_db, cooldown)` 冷却节流（不从已压低音量继续叠减）、`stop_bgm_duck()` 等状态接口；修复无头下 `set_muted(false)` 可能误创建 `_bgm_player` 的隐患。 |
| M | `scripts/ui/UnitView.gd` | 换表 / 状态切换后重同步脚底锚点与阴影，配合 `PixelUnitSprite` 保证认错表与 5 兵种换表及翻转后贴合。 |
| M | `scripts/ui/PixelUnitSprite.gd` | 换表/翻转/认错立绘切换后重算脚底锚点（32,54）与阴影偏移；实测脚底 y 偏差 0.00、阴影 dy 恒 -2.00px。 |
| M | `scripts/ui/BattleScene.gd` | 仅净增 1 行接入改动，总行数 **1390**（契约区间 1101..1449）。 |

### Wave 3（本报告提交，`3df87ae` → Wave 3 commit，1 个 tracked 文件）

| 状态 | 文件 | 关键改动摘要 |
| :--- | :--- | :--- |
| A | `docs/OVERNIGHT_HANDOFF_V2.md` | 本报告：阶段状态表、按 Wave 分类的 21 个 tracked 文件清单与摘要、24 步门禁退出码与 4506 断言明细、资产校验结果、零回滚记录、平衡压测与 `test_v409` 11 种子结果摘要、`git log` 快照、早间真机 O-02 完整抽查清单与未做项说明。 |

---

## 三、最终门禁退出码与断言数

### 3.1 门禁前置一致性核验

- **核心数学零改动**：`git diff --stat 70205ba HEAD -- scripts/combat/` 输出为空（0 文件改动）。`GridBoard` / `ATQueue` / `CombatResolver` 等纯逻辑战斗数学本轮完全未触碰。
- **门禁命令**（在项目根 `D:/code/kays-adv` 执行）：
  ```bash
  GODOT_BIN="C:/Users/Z/AppData/Local/WorkBuddy-Apps/Godot4.7.2/godot.cmd" ./run_headless_checks.sh
  ```
  原始输出 tee/重定向留档于 `logs/gate_v2_final.log`。
- **门禁总结果**：脚本自身退出码 **`0`**，`combined_exit_code=0`；24 步（1 步 `import_skills` + 23 个测试脚本）**全部 `exit=0`**；`import_skills` 输出 `Imported 16 skills and 2 companions into res://data/skills/ (removed 0 stale .tres)` 与 `Protagonist talents blueprint OK (read-only): 3 branches`，导表后 `git status --short` 为空（`.tres` 无 diff）。
- **断言与报错合计**：23 个测试日志（`logs/test_*.log`）的 `Passed` 总和 = **4506**（与预期一致，`Failed` 全为 0）；`logs/*.log` 中 `SCRIPT ERROR` 出现次数 = **0**。

### 3.2 24 步逐项退出码与 Passed 明细（按 `run_headless_checks.sh` 执行顺序）

| 步骤 # | 步骤名 | 日志文件 | 退出码 | Passed | Failed |
| ---: | :--- | :--- | ---: | ---: | ---: |
| 1 | `import_skills` | `logs/import_skills.log` | 0 | —（导表步骤，非断言测试） | 0 |
| 2 | `test_combat` | `logs/test_combat.log` | 0 | 29 | 0 |
| 3 | `test_cycle_quest` | `logs/test_cycle_quest.log` | 0 | 19 | 0 |
| 4 | `test_dungeon` | `logs/test_dungeon.log` | 0 | **227**（上轮 77，+150） | 0 |
| 5 | `test_scenes` | `logs/test_scenes.log` | 0 | 20 | 0 |
| 6 | `test_ui_playthrough` | `logs/test_ui_playthrough.log` | 0 | 56 | 0 |
| 7 | `test_save` | `logs/test_save.log` | 0 | 132 | 0 |
| 8 | `test_p1_feedback` | `logs/test_p1_feedback.log` | 0 | 27 | 0 |
| 9 | `test_p2_companions` | `logs/test_p2_companions.log` | 0 | 562 | 0 |
| 10 | `test_t20_content` | `logs/test_t20_content.log` | 0 | 281 | 0 |
| 11 | `test_o04_design` | `logs/test_o04_design.log` | 0 | 172 | 0 |
| 12 | `test_o01_visual` | `logs/test_o01_visual.log` | 0 | 111 | 0 |
| 13 | `test_p0_wiring` | `logs/test_p0_wiring_feedback.log` | 0 | 151 | 0 |
| 14 | `test_v402_encounters` | `logs/test_v402_encounters.log` | 0 | 312 | 0 |
| 15 | `test_v403_balance` | `logs/test_v403_balance.log` | 0 | **209**（门禁内复跑确认） | 0 |
| 16 | `test_v404_art` | `logs/test_v404_art.log` | 0 | 766 | 0 |
| 17 | `test_v405_audio` | `logs/test_v405_audio.log` | 0 | 178 | 0 |
| 18 | `test_v406_camp_dialogue` | `logs/test_v406_camp_dialogue.log` | 0 | 149 | 0 |
| 19 | `test_v407_refactor` | `logs/test_v407_refactor.log` | 0 | 200 | 0 |
| 20 | `test_v408_route_items` | `logs/test_v408_route_items.log` | 0 | 158 | 0 |
| 21 | `test_v409_full_cycle` | `logs/test_v409_full_cycle.log` | 0 | 151 | 0 |
| 22 | `test_v410_observations` | `logs/test_v410_observations.log` | 0 | 194 | 0 |
| 23 | `test_v413_intercity` | `logs/test_v413_intercity.log` | 0 | 271 | 0 |
| 24 | `test_v416_town_market` | `logs/test_v416_town_market.log` | 0 | 131 | 0 |
| **合计** | **23 个断言测试** | — | **24/24 exit=0，`combined_exit_code=0`** | **4506** | **0** |

### 3.3 只读资产校验 SUMMARY 与双轨隔离抽查

1. `python -B tools/verify_batch2_assets_v2.py --root "D:/code/kays-adv"`（只读 PIL，退出码 **0**）：
   ```text
   SUMMARY: PASS=23 WARN=23 FAIL=0 (missing_files=18, file_missing_unwired=18, present_unwired=0, code_ref_missing_file=0, planned_assets=18, total=46) -> exit 0
   ```
2. `python -B tools/verify_assets_overnight.py --root "D:/code/kays-adv"`（已核对源码：仅在显式传 `--json <path>` 时才写文件，此处不传该参数、纯只读 stdout，退出码 **0**，留档 `logs/v2_verify_assets_overnight.txt`）：
   ```text
   SUMMARY: PASS=25 WARN=8 FAIL=0 (missing_optional=3, total=33) -> exit 0
   ```
   其中 3 个 `missing_optional` 均为既有说明项（`mingyue.png` 别名表未重复复制而运行时走 `hero_2.png`、`assets/ui/icons` 目录未单独建而是复用 `assets/dungeon/icons`、`assets/env` 未单独建而是复用 `assets/dungeon/backgrounds`）。
3. **双轨存档隔离抽查**：核对 `git diff 70205ba HEAD -- autoload/SaveManager.gd`，全部改动仅位于侧车快照函数（`capture_session_snapshot` / `apply_session_snapshot` 及新增静态辅助函数 `validate_sidecar_isolation` / `sidecar_summary` / `resolve_snapshot_route_id` / `_safe_int`），操作的均是 `session`（`GameSession`）及其 `light_system` 字段；**没有向 `CycleStateData` 写入任何局内字段**，主档 `.tres` 的 Meta/Cycle Local 字段结构未变。侧车通过 `SIDECAR_FORBIDDEN_META_KEYS` 显式拒绝 `world_flags`、`quest_states`、`gold`、`current_day`、`building_levels`、`hero_bond_levels` 等轮回/Meta 键混入。

---

## 四、阻塞 / 回滚项

- **结论：Gate 1、Gate 2、Wave 3 最终门禁全部一次通过，零回滚、零熔断、零 push。** 详情与 `logs/overnight_blockers_v2.md` 一致。
- 各子 Agent **自测阶段**的小修正（均在正式 Gate 前自行消化，未触发 Gate 级失败，未改动原有契约断言）：
  1. **Agent-Mingyue**：武器 `weapon` 5 键契约被 `test_p2_companions` 锁死（`weapon.size() == 5`），因此放弃给 `weapon` 增加第 6 个键的方案，改为只补 `hero_2.notes` 说明文案与 UI 状态提示；定向测试随后一次通过。
  2. **Agent-RouteV2**：首轮自写的新增断言对 `DungeonMap` 直属子节点数预期偏差 1（未计入 `PartySpriteStrip.attach_to_header` 挂载的条带），在其自测阶段把该**新增**断言修正为「交互前后子节点数不变」，未改动任何原有断言；Gate 2 正式门禁一次通过。
  3. **Agent-PolishUI**：`UiTheme` 各场景 backdrop 底色受 `test_o01_visual` 锁定（须等于 `UiTheme.BG`），因此只在 backdrop 描边与 header/section/button 上使用暖琥珀/冷青语义色调，保留底色契约；定向测试一次通过。
- **Agent-GateV2 自身**：执行压测前先读 `tools/balance_sim.gd` 前 120 行及 `_run()` 实现，确认补给 override 键是 `sup`（而非 `supplies`），避免无效参数；10 组 `test_v409` 变体种子一次全过，无代码修改、无重试掩盖。

---

## 五、压测结论摘要（完整原始表见 `logs/overnight_balance_v2.md`）

- 全部 `balance_sim` 运行均在全量门禁之前完成（避免门禁覆盖测试日志），参数键名经源码核实（补给键为 `sup`）。压测报告与逐组原始 stdout（`logs/balance_v2_*.txt`）均在本地 `logs/` 下。

### 5.1 `balance_sim.gd` 关键结果

- **满血单场矩阵 `runs=50`**（`runs=50`）：
  - 30 格（6 编成 × 5 遭遇）**胜率范围 = 100%~100%**（全 100%）。
  - 平均回合数：普通遭遇 1.0~3.9，Boss 3.1~4.9；满血单战偏易偏快（O-07 延续），Boss 无天赋余血相对最低（solo 22%/28%/30%，duo 46%/38%/36%）。
  - **`avgHp` 修复实测生效**：V4-17 已把 `tools/balance_sim.gd:195` 修为 `100.0 * sum_surv_hp / wins`，本轮 30 格 `avgHp` 实测 **17%~78%** 且与 `hp%` 逐格相等，不再是上一轮的 `0%/1%` 显示错误。
- **整轮 `mode=run runs=100` 三组 `runWin%` 对照**（6 编成顺序均为 solo warrior / mage / archer → duo warrior / mage / archer+mingyue）：

| 情景（均 runs=100） | solo warrior | solo mage | solo archer | duo warrior+溟月 | duo mage+溟月 | duo archer+溟月 | 备注 |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | :--- |
| 无天赋基线（`talents=`） | 99% | 100% | 25% | 100% | 25% | 0% | `reach2%`/`reachB%` 全 100%，`sup` solo 1.0 / duo 0.0；duo `apol` 6.73 / 7.47 / 9.82 |
| 2 通用天赋（`tal_root_hp,tal_root_atk`） | 100% | 100% | 100% | 100% | 98% | 13% | 单人全 100%（bHp 77/96/100%）；duo `apol` 5.17 / 7.55 / 8.57 |
| 2 通用天赋 + 初始补给 8（`sup=8`） | 100% | 100% | 100% | 97% | 99% | **98%** | `duo:archer` `apol` 8.57→5.76；duo 结算 `sup` 仍趋近 0（0.9 / 0.0 / 0.0） |

- **与上一轮 `logs/overnight_balance_report.md`（runs=50）对照是否恶化**：**未恶化**。满血矩阵前 50 种子数据逐格一致；整轮无天赋 `solo:archer` 34%→25%、`duo:mage` 20%→25%、root `duo:archer` 14%→13% 全部来自 `runs` 50→100 新增的 `i=50..99` 种子队列抽样方差（种子公式确定，前 50 个种子结果完全相同，核心战斗代码 `scripts/combat/` 零改动）。
- **双人弓手模拟弱区与策略成因**：无天赋整轮 0%、2 天赋仅 13% 且 `bHp%` 仍显示 68%——主因是双人敌方无 0.6 折减（1.0 倍缩放、Boss 带 2 add）下弓手凯前排被集火先倒（队伍均血被满血溟月拉高掩盖）、补给快速归零引发溟月高 `apol`（8.57~9.82 次/轮）示弱/认错循环，以及模拟器贪心 `_score_action` 在 0 粮时给溟月 100 CP 透支 S 技叠加超过 -25 的罚分而宁可普攻（`balance_sim.gd:812-824`）。`sup=8` 后 `duo:archer` 从 13% 跃至 **98%** 直接印证补给约束与策略伪影的主导作用；但 `duo:archer` 结算均血仍仅 10%，弓手凯身板/站位脆弱仍是真实观察点。本轮未改任何平衡数值。

### 5.2 `test_v403` 与 `test_v409` 多种子回归

- `test_v403_balance_headless.gd` 直接运行：退出码 **0**，`Passed: 209 | Failed: 0`；门禁内再跑亦 **209/209**。
- `test_v409_full_cycle_headless.gd`：
  - 原版直跑（默认 `_battle_seed_base=40961`、伏击种子 `20261231`）：退出码 **0**，`Passed: 151 | Failed: 0`。
  - 变体种子：在 `C:/Users/Z/AppData/Local/Temp/` 写薄子类 runner（override `_initialize()` 从环境变量读入新 `_battle_seed_base` 后调 `super._initialize()`，通过 `call_deferred("_run_tests")` 生效；伏击种子保持脚本内固定 `20261231`），用绝对路径 `--script` 实测 **10 组** `_battle_seed_base = 51731 + k*7919`（`k=0..9`：51731、59650、67569、75488、83407、91326、99245、107164、115083、123002）。
  - **明细结果**：10 组变体 **全部退出码 0、`Passed: 151 | Failed: 0`、0 `SCRIPT ERROR`**；连同默认原版共 **11 组种子 11/11 全部通过（合计 1661 断言无失败）**，没有出现任何失败断言需要归因，说明固定贪心自动战斗在全循环契约下对这些战斗种子裕度充足。临时 runner 及其 `.uid` 已在跑完后从 Temp 删除。

---

## 六、`git log --oneline -n 10`

### 6.1 提交本报告前的实测快照（HEAD = `3df87ae`）

```text
3df87ae feat(overnight-v2-w2): 双城委托与洞穴只读预览/行军视差与侧车隔离 + 三景色调/AT读条高亮/BGM淡入与节流ducking
eb4eb36 feat(overnight-v2-w1): 第二批素材审计Prompt清单与溟月补给光效提示/三系天赋只读配置扩充
70205ba docs(ledger): 回填过夜编排与V4-14~V4-17台账并记录24步门禁哈希
c59acc1 feat(v414-v417): 溟月认错立绘/营火羁绊台词与横幅收束/双城市集/模拟器与第3人提案
a874177 docs(overnight): 多子Agent过夜编排交接报告与无阻塞记录 (Wave 3 Gate)
e5b4464 feat(overnight-w2): 双城侧车契约与岔路预览 + 战斗角标/BGM ducking/锚点阴影校准 (Wave 2)
25d87f2 chore(overnight-w1): 素材校验/绿幕安全脚本与主角三系天赋只读骨架 (Wave 1)
1090065 docs(ledger): 记录V4-13/R-04双城闭环美术挂接批次并回填哈希
8a64bb8 feat(dungeon): 双城闭环R-04美术挂接——节点id/type/bg_key契约/背景占位横幅/节点图标/溟月头像行
7fc5320 docs(ledger): 记录V4-13固定双城城际主干线批次并回填哈希
```

### 6.2 本报告提交后的结构说明

- 本报告按指示**预先写入再提交**，因此提交完成后执行 `git log --oneline -n 10` 时，列表**首行（第 1 条）会是本报告提交自身**，其提交信息固定为：
  `docs(overnight-v2): Wave3压测报告与第二轮晨间交接报告`
- 该提交只含 `docs/OVERNIGHT_HANDOFF_V2.md` 一个新文件（`A`），其父提交即 Wave 2 `3df87ae`；原 6.1 快照中的 10 条会顺次下移 1 位（`3df87ae` 变为第 2 行，最末的 `7fc5320` 被挤出前 10 行）。本报告不硬编码自身 commit hash（避免自引用导致文件二次修改使工作区变脏），Wave 3 精确 hash 以提交后 `git log -1` 实测值为准（已同步汇报给编排方）。
- 本轮三个关键 commit 的准确 hash 对照：

| 节点 | 完整 hash | 短 hash |
| :--- | :--- | :--- |
| 基线 | `70205ba0ca837c8d10cc13347baa45c8abf0d418` | `70205ba` |
| Wave 1（含 Gate 1） | `eb4eb369b1adb82454bbffa52687eb3cea65e9b6` | `eb4eb36` |
| Wave 2（含 Gate 2） | `3df87ae5cd49d08ee93454b654a90f94c8b041f3` | `3df87ae` |
| Wave 3（本报告提交） | 提交时由 git 生成的子提交（父 = `3df87ae...`，仅含本文件） | 见提交后 `git log -1` |

---

## 七、早间真机 `O-02` 抽查清单（人工 + 有声设备，约 5~8 分钟）

### 7.1 启动命令

在 Git Bash 中（项目根 `D:/code/kays-adv`）任选其一：

```bash
GODOT_BIN="C:/Users/Z/AppData/Local/WorkBuddy-Apps/Godot4.7.2/godot.cmd" ./run_game.sh
```

或直接启动：

```bash
"C:/Users/Z/AppData/Local/WorkBuddy-Apps/Godot4.7.2/godot.cmd" --path "D:/code/kays-adv"
```

（也可双击 `run_game.cmd`。若需复跑无头门禁：`GODOT_BIN="C:/Users/Z/AppData/Local/WorkBuddy-Apps/Godot4.7.2/godot.cmd" ./run_headless_checks.sh`。）

### 7.2 逐项检查表

#### A. 双城完整旅程、行军视差与城邦门控

1. 从城邦 A 出发进入双城主干路线（`twin_city_road`），确认 5 张横向连线节点卡片：城邦 A → 林间小径 → 岔路空地 → 林间小径 2 → 城邦 B，仅下一格可点击。
2. **城邦 A 驻留**：标题显示当前所在城邦 A，委托板可接本城委托；不点推进时补给不扣。到城邦 A 的委托板检查他城相关条目门控状态（切换驻留城后对照）。
3. **城邦 A → 林间小径（第 1 段）**：观察林间背景 `_bg_banner` 的**行军视差 tween**（推进时背景平滑位移过渡，无卡死/残留 tween 抖动）；进入林间遇敌并胜利返回迷宫；查看日志行与鼠标悬停 tooltip 是否出现**「行军暂停」**相关提示，确认交互前后画面子节点数不膨胀（无重复挂节点）。
4. **岔路空地**：主背景保持 `bg_crossroad` 正常显示，同时可见**洞穴 `bg_cave` 预览**；点击/查看洞穴支线入口确认仍显示**「暂未开放」**与锁定提示（`side_branch.locked=true` 不变，只读 `cave_preview` 配置生效），且悬停/点击岔路时出现「行军暂停」提示。
5. **岔路空地 → 林间小径 2 → 城邦 B**：继续推进至第 2 段林间小径（再次确认视差与遇敌正常），抵达城邦 B 后确认：
   - 城邦标题切换为城邦 B，背景横幅与城邦 B 视觉一致；
   - 委托板随驻留城切换，**他城（此时为城邦 A）委托条目显示「他城」且按钮禁用不可接**，本城（城邦 B）委托正常可操作。

#### B. 存读档恢复与双轨隔离复核

6. 在岔路空地或林间小径 2 途中（非满补给、非满光照状态，最好换一个驻留城状态）点击「保存进度」：
   - 退出到标题/重开游戏（或直接回据点界面后再读档），点击「读取进度」。
   - 确认恢复后：**补给数量、光照值（0..100）、所在路线 `route_id`、当前节点位置 `current_node`、驻留城 `current_town_id`** 与保存时完全一致；市集购买账本（如有购买）也一致。
7. 检查存档目录（`%APPDATA%/Godot/app_userdata/<项目名>/` 下的 `user://` 实际目录）：
   - 主档 `save_slot_1.tres` 只含 Meta/轮回字段（`gold`、`reputation`、`current_day`、`world_flags`、`building_levels`、`hero_bond_levels` 等），**不含 `route_id` / `supplies` / `light` 等局内字段**；
   - 侧车 `save_slot_1.session.json` 内能看到 `"version": 1` 与 `"snapshot_version": 2`，以及 `route_id`、`current_node`、`supplies`、`light`、`current_town_id` 等局内字段，且不含 `SIDECAR_FORBIDDEN_META_KEYS` 中的轮回字段。

#### C. 战斗悬停预览、ATBar 读条高亮与飘字分色防重叠

8. 进入一场普通战（城邦委托或路线遭遇均可）：
   - **悬停预览**：鼠标悬停战技（如钩锁/推拉类技能），确认可达范围高亮、目标格 AoE 圈与推拉箭头正确出现，AT 条上受影响槽位高亮；鼠标从按钮移向目标格时预览不回跳成普攻。
   - **缺 CP / 缺补给角标位置**：在刚开局 CP 20 时点不出高 CP 技能的角色，确认按钮保留「（CP 不足 x/y）」文案且**「缺CP」角标位于按钮内部右上角**（不溢出按钮外框）；溟月补给不足放耗粮技能时，**「缺补给」角标同样位于按钮内部右上角**，tooltip 提示正常。
   - **ATBar 读条与三态高亮**：敌方或我方有读条技能（cast）时，AT 条对应槽位出现**读条紫框高亮**（由 `is_casting` 传入）；同时核对当前行动槽为**金框**（且只有首个活跃槽带 `▶`）、即将行动槽为**青框**，三框色清晰可辨不串色。
   - **飘字新分色与防重叠**：连续触发暴击（金黄）、打断（**电光紫** `interrupt`，不再与暴击金黄撞色）与治疗（**绿色** `heal`）；确认飘字按 `lane_offset_for()` 扇形错位展开、互相不重叠遮挡，且位置保持在 **AT 安全线以下**、不挡住 AT 条。
   - **三景语义色调与对比度**：城镇界面偏暖琥珀色调（按钮/分区描边）、迷宫偏冷青、战斗保持其色调，文字清晰可读（backdrop 底色仍为 `UiTheme.BG`，文字对比度 >9:1，无文字糊底）。
   - **单位脚底与阴影锚点**：触发溟月认错立绘切换与换表/翻转/移动/受击后，观察角色脚底与接触阴影始终贴合（参考实测指标：脚底 y 偏差 0.00、阴影 dy 恒 -2.00px），倒地平躺不飘影。

#### D. 溟月补给状态切换与专属台词

9. **补给 ≥3（充足态）**：确认战斗内溟月呈现正常立绘与「汤勺充盈 / 蓝潮微光」光效状态提示；切回城镇据点查看 `TownHub` 日志区：`_log_label` **首行为汤勺光效提示**，下方保留最近 2 条日志（不新增多余控件、不溢出）。
10. **补给 ≤1 或 S 技强开透支**：将补给消耗到 ≤1，或在低补给下强开溟月高耗粮/透支技能：
    - 触发溟月示弱/认错：战斗格子切换为**认错立绘（「溟月·认错」标签）**并带汗滴泪痕表现，持续约 **2 回合**认错弱状态；
    - 此时去营火休整（`CampView`），确认规则行显示当前汤勺光效状态，且休整后第 5 行以内出现溟月**专属「认错恢复」台词**（若处于低粮状态则出现**「低粮恐慌」专属台词**，补给充足时休整则为「充足」专属台词）。
11. **恢复切回正常**：通过营火休整或补给恢复（补给回升至阈值以上）并结束弱状态回合后，确认溟月立绘切回正常立绘、光效提示恢复「充足」档，`TownHub` 首行汤勺提示同步更新。

#### E. 音频真机听感（需有声输出设备，不能只听无头日志）

> 说明：Wave 2 已在非无头 `--audio-driver Dummy` 下验证过真实 `AudioStreamPlayer` 音量插值与恢复逻辑，但**真实扬声器听感尚未人工复核**，以下为必听项。

12. **切屏 BGM 0.25s 淡入**：在城镇 / 迷宫 / 战斗 / 营火间连续切换，听每次切曲是否从无声开始约 **0.25 秒线性淡入**到正常音量，无爆音或硬切断层。
13. **暴击 / 打断 / S 技 BGM ducking**：战斗音乐播放中打出暴击、`INTERRUPT!` 打断或 100 CP S-Craft，听 BGM 是否短暂压低约 **10dB** 后平滑恢复；同时确认 S 技紫边、打断红边等屏幕短促闪光与顿帧正常。
14. **连续暴击不音量下漂（0.25s 冷却节流）**：短时间内连续触发多次暴击/打断（间隔 <0.25s 或密集连击），确认第二次触发处于冷却期内时 BGM **不会从已压低的音量继续叠减**，听感音量不一路越压越低，战斗结束/撤退后 BGM 恢复到正常基准音量。
15. **静音开关即时生效**：切换静音开 → 关，确认 BGM/SFX 立即静音并在取消静音时按当前状态恢复，无残留双轨叠播或音量卡在压低值的现象。

---

## 八、明确未做项与边界说明（早间知悉）

1. **版本与推送纪律**：本轮 Wave 1、Wave 2 与 Wave 3 交接报告**全部仅做本地 `git commit`，未执行 `git push`**；其它机器如需接续须从本机仓库获取提交。`logs/` 下报告与压测原始输出因 `.gitignore` 不入 git，仅保存在本机 `D:/code/kays-adv/logs/`。
2. **主角天赋仍为只读配置骨架**：`data/talents/protagonist_talents.json` 虽扩至 3 系 × 6 = 18 个修正器并通过 `tier`/`req` DAG 无环校验，但仍为 `mode: "read_only"`，**未接入 `JobTalentSystem` 运行时生效、未接天赋 UI 加点交互**（游戏中的天赋点消耗仍走原有 `tal_root_*` 等已接天赋）。
3. **第二批 18 项美术素材仍待出图与接线**：11 个天赋图标、5 张战斗半身像、2 个光照遮罩/光晕目前均为「文件缺失 + 未接线」（`verify_batch2_assets_v2.py` 报 18 个 `WARN` / `file_missing_unwired`）。本轮只交付了只读审计脚本与 `docs/BATCH2_PROMPTS.md` 生成 Prompt/规格，未生成正式美术 PNG、未改其挂载脚本。第一批 27 张素材已全部落盘接线（`verify_assets_overnight.py` 的 8 个 WARN 均为已知别名/目录规划说明，非缺失故障）。
4. **洞穴支线仍默认锁定**：岔路 `cave_detour` / `side_branch` 保持 `locked = true` 与「暂未开放」文案（受 `test_v413` 契约保护），本轮只提供只读 `cave_preview` 配置与 `bg_cave` 预览展示，未开放洞穴关卡与奖励循环。
5. **平衡数值零调整与模拟器下界说明**：本轮未改任何战斗、敌人、天赋数值或经济参数；满血单战偏易（O-07）、双人弓手整轮低胜率含模拟器贪心策略伪影（0 粮弃 S 技、前排凯吸火）等因素，是否调数值留待日间结合真人手操体验决策。
6. **音频真机听感待人工确认**：BGM 0.25s 淡入与 duck 10dB / 0.25s 节流已在 Dummy 音频驱动下验证数值行为，但真实扬声器上的听感、响度平衡与设备兼容性需按第七节 E 组人工试听确认；无 WASAPI 音频设备环境下启动报音频驱动错误属宿主环境限制。
