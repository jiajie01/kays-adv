# kays-adv V0.4 阶段待做任务台账

- **项目**：Godot 4.7.2 单机回合制 JRPG（`kays-adv`）
- **当前基线**：提交 `8df04f4`（2026-12-31）；MVP、V0.2、V0.3、POST-V0.3（凯三职业游侠装束 v3 正式立绘、数据驱动职业/天赋树、单人队动态编队）、V4-01（第 2 名同伴溟月 `hero_2` 接入与正式 5 行帧表）、V4-02（敌人遭遇数据化）与 V4-03（单人/双人队数值与 Boss 曲线复核）已完成；`./run_headless_checks.sh` **15 步**全绿（2020 项断言，`combined_exit_code=0`）。
- **核心门禁**：`./run_headless_checks.sh`（默认保持 `scripts/combat/` 核心数学公式零非必要改动；技能/职业/天赋/同伴变更只改 `data/skills/mvp_skills.json` 后经 `tools/import_skills.gd` 重导 `.tres`）。
- **阶段目标**：从「框架与闭环」转入「**内容量产、视听成型与架构减负**」。

---

## 一、 现状盘点与已确认缺口

| 维度 | 当前状态 | 缺口 / 风险 |
| :--- | :--- | :--- |
| **队伍成员** | `companions` 现有凯（`hero_1`，三职业）与溟月（`hero_2`，海嗣术士）双人队；V4-01 已接入补给联动、潮汐共鸣池与羁绊 | 两人队已可协同（`star_ward` / `swift_draw` 可覆盖队友）；后续如加回第 3 人仍需逐个设计 |
| **营火文案** | `scripts/dungeon/CampResolver.gd` 固定 3 条文本 | 仍为「队员整理绷带」「有人递来备用钩锁」等多人语境 |
| **敌人与遭遇** | 普通遭遇 4 组数据化（`goblin_patrol`/`shield_outpost`/`crag_skirmishers`/`abyss_cult`，2 人中性基准）；V4-03 新增 `party_scaling` 人数缩放（单人容错档 敌 ×0.60 / Boss 0.70·0.60 / 1 随从；2 人 ×1.0）并复核关底 Boss 为 100 HP + 2 随从 14/5 + P2×1.08 / P3×1.18 / 反制×1.2 | 战斗无中途回复 + 营地仅 25% 回血，阵亡雪球使双人基准档整轮偏难（溟月 32 HP 固定 (1,1) 被集火）；敌方 AI 仍为统一普攻（兵种无行为差异）；整数伤害阈值对倍率微调极敏感 |
| **敌人美术** | `assets/battle/enemies/goblin.png`、`boss_warden.png` | 仍为 `tools/generate_sprites.py` 占位表，与凯 v3 正式立绘反差明显 |
| **音频系统** | 全仓库无 Audio / SFX / BGM | 缺少操作、命中、打断、S 技插队与场景 BGM 反馈 |
| **迷宫与道具** | `GameSession.gd` 仅 1 条固定 6 节点走廊；`CycleStateData.carried_item_ids` 预留未用 | 缺乏多路线/区域变体与消耗品/遗物纵深 |
| **代码规模** | `scripts/ui/BattleScene.gd` 已达 **1713 行** | 同时承担布局、预览、特效、回合与 Boss 流程，后续扩展前需拆分 |

---

## 二、 V0.4 待做任务总表

| Task ID | 优先级 | 任务名称 | 核心交付物（路径） | 依赖 | 验收标准 / 门禁 | 状态 | 备注 |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **V4-01** | P0 | 设计并接入第 2 名同伴（`hero_2`） | `data/skills/mvp_skills.json`、`assets/battle/heroes/hero_2.png`、`data/skills/companions/hero_2.tres`、`scripts/town/TideResonanceSystem.gd` | b18d608 | 新增 3 战技 + 1 专属 S 技（100 CP / 插队 / 过载 12），立绘 256×320 RGBA 脚底锚点 `(32,54)`；`import_skills.gd` 与 13 步门禁全绿 | DONE | 已完成：溟月（海嗣术士）接入补给联动（`supplies_cost`/`supply_style`/`supply_fallback`/`ally_stress_relief`）、潮汐共鸣池（补给充足 +6/+8 AT、营地降压 +4）、示弱认错态（+25% 承伤、认错飘字、2 回合消退）、读条被断 50% / 撤离止损 30% CP 返还、Meta 羁绊 `hero_bond_levels["hero_2"]`；正式 5 行动作帧（含潮汐汤勺杖：待机立持汤勺 / 提勺小跑 / 舀水甩波+高举搅涡 / 汤勺挡胸护膜 / 抱勺受击→倒地）已同名覆盖，`hero_2_apology.png` 认错变体仍预留；`TideResonanceSystem` 纯逻辑不改 `scripts/combat/` |
| **V4-02** | P0 | 敌人遭遇数据化与兵种多样性 | `data/encounters/encounters.json`、`scripts/combat/EncounterTable.gd`、`scripts/ui/BattleScene.gd` | b18d608 | 抽离 `_setup_normal_encounter()` 为配置驱动，至少提供 3 组不同地形+兵种组合（前排盾/远程/读条怪）；无头校验通过 | DONE | 已完成：`encounters.json` 4 组遭遇（默认基准 `goblin_patrol` 保留原 3 哥布林数值/站位/地形；`shield_outpost` 双前排盾+投石手；`crag_skirmishers` 双远程崖径；`abyss_cult` 双读条咒术师+盾卫），覆盖 `shield`/`ranged`/`caster`/`skirmisher`/`bruiser` 兵种标签与 4 套不同地形；`EncounterTable`（`RefCounted`，纯校验/归一化 + 缺失兜底）严格校验；`session.pending_encounter_id` 经迷宫节点 `encounter_id` / 营地伏击路由并写入存档侧车；Boss 战保持基准地形；新增 14 步门禁 `test_v402_encounters` 312 断言 |
| **V4-03** | P0 | 单人/双人队数值与 Boss 曲线复核 | `data/skills/mvp_skills.json`、`data/encounters/`、`scripts/combat/BossPhaseController.gd` | V4-01, V4-02 | 确认 1 人凯与 2 人队均可合理攻略普通战与 `boss_abyss_warden`（无死局或无脑碾压）；门禁全绿 | DONE | 已完成：`tools/balance_sim.gd` 真实公式模拟器复核 → `encounters.json` 新增 `party_scaling`（1 人容错档 敌 0.60/0.60、Boss 0.70/0.60、1 随从；2 人中性 ×1.0、2 随从不变基准）+ `EncounterTable` 缩放 API/校验；`BossPhaseController` Boss 180/14→100/8、随从 26/8→14/5、P2 1.1→1.08、P3 1.25→1.18、反制比 1.3→1.2；`BattleScene` 按 `roster.size()` 套档并修复情报栏残留行；`test_v403_balance` 152 断言接入第 15 步；模拟证据：满血矩阵 30/30 全胜且无碾压（余血 15~72% 单人 / 24~64% 双人），整轮 2 初始通用天赋 1 人 100% / 双人 98%·22%·2%，职业分支天赋 6 种编成 95~100%；遗留：无中途回复导致的阵亡雪球与双人偏难（见 DESIGN_DOC 2.6） |
| **V4-04** | P1 | 替换敌方正式立绘 | `assets/battle/enemies/goblin.png`、`assets/battle/enemies/boss_warden.png` | b18d608 | 复用凯 v3 抠图与缩放管线导出 256×320 RGBA（Nearest / 无 mipmap / 脚底锚点 `(32,54)`）；实机截图无绿边切边 | TODO | 优先替换 `boss_warden.png` 与 `goblin.png`；若 V4-02 新增兵种同步规划贴图 |
| **V4-05** | P1 | 接入基础音频系统（SFX + BGM） | `autoload/AudioManager.gd`、`project.godot`、`assets/audio/` | b18d608 | 支持点击/切屏、普攻/重击、`INTERRUPT!`、S 技插队、胜利/撤退 SFX 及据点/迷宫/Boss BGM；无头模式下安全静音不报错 | TODO | Autoload 仅管播放信号与音量开关，可从 `EventBus.combat_event` / `battle_ended` 挂接；需提供静音开关 |
| **V4-06** | P1 | 营火对话动态化与轻量剧情演出 | `scripts/dungeon/CampResolver.gd`、`scripts/ui/CampView.gd`、`scripts/ui/MainController.gd` | V4-01 | 营火台词按当前队伍人数/角色区分（单人独白 vs 多人互动）；委托完成/危机演化/Boss 战前增加简短事件提示 | TODO | 保留 `CampResolver` 纯逻辑可测性，支持 `rng` 注入 |
| **V4-07** | P2 | 拆分 `BattleScene.gd` 预览与特效模块 | `scripts/ui/BattlePreviewController.gd`、`scripts/ui/BattleFXLayer.gd`、`scripts/ui/BattleScene.gd` | V4-02 | `BattleScene.gd` 明显瘦身；AT/网格悬停预览、顿帧、闪白、震屏、飘字、横幅行为与现有测试完全一致 | TODO | 纯结构重构，禁止混入新玩法；完成后复跑 `test_p1_feedback` 与 `test_p0_wiring_feedback` |
| **V4-08** | P2 | 多路线迷宫模板与基础消耗品/遗物 | `scripts/ui/GameSession.gd`、`scripts/resources/CycleStateData.gd`、`scenes/dungeon/` | V4-03 | 至少支持 2 套节点路线模板（可按委托切换）；落地最简道具（如补给药、降压香、跨轮回护符）并接入 `carried_item_ids` | TODO | 道具存档同步写入主档/`session.json`，保持防刷钱闭环与 Meta/Cycle Local 隔离 |
| **V4-09** | P2 | 整轮回真机通关验收 | `docs/PLAYTEST_ISSUES.md` | V4-01 ~ V4-06 | 在 Godot 4.7.2 真机手打「据点 → 委托演化危机 → Boss 讨伐 → 轮回结算 → 二周目继承」，记录节奏、金币、天赋点与 UI 问题 | TODO | 重点验证 `V3-06` 经济曲线在完整轮回中的体感，以及音频与正式敌方立绘表现 |

---

## 三、 推荐执行批次与红线

### 批次 A：队伍、遭遇与平衡（V4-01 ~ V4-03）
1. **先角色后数值**：优先落地 `hero_2`，再基于真实 2 人队与 1 人队对比调整 `data/encounters/` 与 Boss 曲线。
2. **数据唯一源**：技能、职业、天赋与同伴一律编辑 `data/skills/mvp_skills.json`，然后执行 `tools/import_skills.gd`（自动校验 schema 并清理孤儿 `.tres`）。

### 批次 B：视听与叙事成型（V4-04 ~ V4-06）
1. **美术规范**：所有战斗角色/敌人贴图保持 `256×320` RGBA（`64×64` 单格、`4列×5行`、脚底锚点 `(32,54)`、Nearest / 无 mipmap）。
2. **无头兼容**：`AudioManager` 在无音频设备或 `--headless` 下必须零报错静默运行，不能污染门禁日志。

### 批次 C：架构减负、纵深扩展与验收（V4-07 ~ V4-09）
1. **重构独立提交**：`V4-07` 与功能批次分离提交，方便回归定位。
2. **门禁验证**：每批改动完成后必须执行 `./run_headless_checks.sh`，确认 `combined_exit_code=0` 且无新增 `SCRIPT ERROR`。

---

## 四、 执行记录（每轮完成后追加）

- `YYYY-MM-DD | Task ID | Commit Hash | Gate Exit Code | 变更摘要与遗留项`
- 2026-12-31 | V4-01 | 2ca8c7eb6a0a7c4e246b54d22a94be4bc08c5aab | 0 | 接入第 2 名同伴溟月（`hero_2` · 海嗣术士，海嗣术士 · 共鸣控场）：`data/skills/mvp_skills.json` 新增 `hero_2` 与 4 技能（溯流牵引 / 群潮灌注 / 渊沫滞留 / 归墟合流·S，总技能 12→16），新增 `supplies_cost` / `supply_style`（`strict` / `optional` / `overdraft`）/ `supply_fallback` / `ally_stress_relief` 字段并在 `SkillData.to_spec()` 与 `import_skills.gd` 校验导出（16 技能 + 2 同伴 `.tres`）；新增纯逻辑 `scripts/town/TideResonanceSystem.gd`（`RefCounted`，`scripts/combat/` 核心数学零改动）：`prepare_skill` 补给校验/降格/透支、`cast_haste_at`（补给充足行动条 +6 AT，羁绊 Lv.3「共鸣残响」+8 AT）、`camp_bonuses_for`（营地降压收益 +4）、`weak_rounds_for`/`apply_apology`/`tick_weak_round`/`clear_weak_state`（示弱认错态 2 回合、+25% 承伤、认错台词池随羁绊 Lv.3 扩充）、`amplify_weak_damage`（表现层事件后处理，补/去重 `downed`）、`refund_cp`（读条被断 50% / 撤离止损 30%）、Meta 羁绊 `hero_bond_levels["hero_2"]`（营地休整 +1，上限 Lv.5）与 `reset_cycle_local`（清空 Cycle Local 临时态）；`BattleScene` / `CampResolver` / `CampView` / `SaveManager`（sidecar）/ `MainController` / `CycleSummary` / `TownHub` 接入状态栏「补给 N」、技能按钮「/ 粮N」「→应急降格」、补给不足拒绝与降格/透支日志、认错/稳压/示弱承伤飘字、回合重置弱态消退、营地休整清除弱态与溟月台词、据点「溟月羁绊 Lv.N」提示及新轮回清空临时态；`assets/battle/heroes/hero_2.png` 由立绘抠米色底派生占位 5 行帧表（256×320 RGBA，脚底锚点 (32,54)）；`tools/test_p2_companions_headless.gd` 重写（533 断言，覆盖双人队契约、溟月技能/补给规则/UI/存档/营地/羁绊/回响加速）并适配双人队相关 5 个测试；门禁 13 步全绿（`combined_exit_code=0`，0 SCRIPT ERROR），总断言 1107→1552；实机截图验证战斗（补给显示与低补给降格预览）/营地/据点。遗留：溟月正式 5 行动作帧与「撒娇待机 / 慌张认错」状态表现待美术后续提供（同名覆盖即可）；V4-03 单人/双人队数值与 Boss 曲线复核可基于当前双人队开展。
- 2026-12-31 | V4-01（美术补充） | 91e532147ab2f7cbba907de13da8a0960e97a4c1 | 0 | 溟月 `assets/battle/heroes/hero_2.png` 由米色底派生占位表替换为正式 5 行动作帧（含专属武器「潮汐汤勺杖」：大号银制汤勺 / 鲸鱼浮雕 / 青蓝水珠 / 蓝宝石颈饰 / 藏青缠带握把；补给充足勺碗泛蓝光）；出图为 4×5 纯绿幕 `#00FF00` 帧表（895×1120），经工作区 `process_mingyue_sheet.py` 绿幕软抠图（边界洪泛 + 软 alpha + 颜色反解 + 绿色压制，内部半透明潮汐护膜完整保留）+ 统一比例（站立高 46px，脚线 y=54，水平居中 x=32）预乘 LANCZOS 缩放导出 256×320 RGBA，最小边距 x 7~56 / y 6~54 无串格；重导入 `--headless --import` 后 13 步门禁全绿（`combined_exit_code=0`，0 SCRIPT ERROR，1552 断言），实机战斗截图确认新立绘渲染正常。遗留：撒娇待机 / 慌张认错（抱空勺）变体待接入状态反馈；`DESIGN_DOC.md` 同步更新。
- 2026-12-31 | V4-02 | 521f72026299c4459bf63ab6adbeb59d90a0c91f | 0 | 敌人遭遇数据化与兵种地形多样性：新增 `data/encounters/encounters.json`（`version:1`、`default_id:goblin_patrol`，4 组遭遇：基准 `goblin_patrol` 与原硬编码逐项一致；`shield_outpost` 哨所·盾卫阵；`crag_skirmishers` 崖径游击；`abyss_cult` 深渊读经队；共 12 名敌人，覆盖 shield/ranged/caster/skirmisher/bruiser 与 4 套不同地形）与纯逻辑 `scripts/combat/EncounterTable.gd`（`class_name EncounterTable extends RefCounted`：`load_all`/`validate`/`get_encounter`/`default_id`/`default_terrain`/`list_ids`/`archetype_label`，校验版本、≥3 遭遇、≥3 套不同地形签名、3~5 敌人、敌方部署 x≥3、不可站墙、id/cell 唯一、保留前缀、数值合法、必须覆盖 shield/ranged/caster；JSON 缺失/损坏回退内嵌 `FALLBACK_ENCOUNTER`）；`BattleScene` 删除硬编码哥布林与地形，`_setup_normal_encounter()` 改为读取配置并写入 `encounter_id`/`unit_states`（含 `archetype`/`archetype_label`）/AT 队列/地形，横幅显示配置 `name`，Boss 战沿用默认基准地形且清空 `encounter_id`，`_end_battle` 清 `pending_encounter_id`；`GameSession.pending_encounter_id`（默认空=基准）、路线节点「哨所·守卫」带 `encounter_id: shield_outpost`、撤退结算清空；`DungeonMap` 战斗节点按节点 `encounter_id` 路由、Boss 节点清空、营地暗光伏击指向 `crag_skirmishers`；`TownHub`/`CycleSummary` 入口清空；`SaveManager` 侧车快照读写 `pending_encounter_id`（旧档缺省为空）；新增 `tools/test_v402_encounters_headless.gd`（312 断言：schema/内容、18 类非法数据拒绝、查找与兜底、BattleScene 基准/选中/未知回退/Boss 地形、迷宫节点与伏击路由、侧车往返与旧档兼容）并接入 `run_headless_checks.sh` 为第 14 步（bit 8192）；门禁 14 步全绿（`combined_exit_code=0`，0 SCRIPT ERROR），总断言 1552→1864；实机截图 `v402_battle_shield_outpost.png`/`v402_battle_abyss_cult.png`/`v402_battle_crag_skirmishers.png` 验证横幅与地形/站位渲染。遗留：兵种目前以属性/站位画像与标签区分，AI 行为暂统一普攻（V4-03 平衡与后续批次扩展）；遭遇数值待 V4-03 按单人/双人队复核。
- 2026-12-31 | V4-03 | 8df04f45a3f117821b910835c5b17a9311ca3574 | 0 | 单人/双人队数值与 Boss 曲线复核：新增 `tools/balance_sim.gd` 真实公式平衡模拟器（复用 GridBoard/ATQueue/CombatResolver/EncounterTable/BossPhaseController/TideResonanceSystem/CampResolver/LightSystem/JobTalentSystem，矩阵/整轮两模式、固定种子 + 贪心策略，不入门禁）；沿用其结论在 `data/encounters/encounters.json` 顶层新增 `party_scaling` 两档（`party_size=2` 中性基准 ×1.0 + 2 随从，与 V4-02 基准逐项一致；`party_size=1` 单人容错档 `enemy_hp_mult 0.60 / enemy_atk_mult 0.60 / boss_hp_mult 0.70 / boss_atk_mult 0.60 / boss_add_count 1`），`EncounterTable` 新增 `party_scaling_table()` / `scaling_for()` / `apply_scaling_to_units()` / `apply_scaling_to_boss()` 与 `validate` 的 `party_scaling` 段（非空数组、`party_size` 1~8 且唯一、四个倍率 0.3~2.5、`boss_add_count` 0~3、必须含 2 人基准档）；`BossPhaseController` 复核曲线：Boss `180 HP / 14 ATK → 100 HP / 8 ATK`、随从 `26 HP / 8 ATK → 14 HP / 5 ATK`、`ATK_MULTIPLIER_P2 1.1→1.08`、`ATK_MULTIPLIER_P3 1.25→1.18`、`COUNTER_DAMAGE_RATIO 1.3→1.2`（阶段阈值 60%/30% 不变；2 人基准 P2 反制 `8×1.08×1.2=10`、P3 反制 `8×1.18×1.2=11` 占溟月 32 HP 的 34%，单人档 Boss ATK 5：P2 反制 6、P3 反制 7 占法师 36 HP 的 19%）；`BattleScene._setup_normal_encounter()` / `_setup_boss_encounter()` 按 `session.roster.size()` 套档（单人 Boss 战 3 单位 = 凯 + 70 HP/5 ATK Boss + 1 只 10 HP/3 ATK 随从，双人 5 单位 = 100 HP/8 ATK Boss + 2 只 14 HP/5 ATK 随从；双人普通遭遇保持 V4-02 基准数值），并修复战斗情报栏跨战斗残留上一场敌人行（`_refresh_dashboard()` 清理过期行并按参战顺序重排）；`tools/test_t20_content_headless.gd` 同步新曲线（276→280 断言）；新增 `tools/test_v403_balance_headless.gd`（152 断言：档位与倍率、缩放取整/防源数据污染、13 类非法 `party_scaling` 拒绝、Boss 曲线常量与 P2/P3 反制伤害容错、BattleScene 双人/单人普通与 Boss 布置及情报栏行清理）接入 `run_headless_checks.sh` 第 15 步（bit 16384）；门禁 15 步全绿（`combined_exit_code=0`，0 SCRIPT ERROR），总断言 1864→2020；实机截图 `v403_duo_boss.png` / `v403_solo_boss.png` / `v403_solo_abyss_cult.png` / `v403_duo_goblin_patrol.png` / `v403_solo_goblin_patrol.png`。模拟证据：满血单场矩阵（无天赋 40 种子）1 人三职业 × 4 普通遭遇 + Boss、2 人三职业 × 5 场全部 100% 胜率，余血 15~72%（单人普通）/ 23~30%（单人 Boss）/ 42~64%（双人普通）/ 24~36%（双人 Boss），无碾压；残血入场双人 75% HP 98~100%、65% 入场 95%/100%/0%；整轮 60 种子无天赋 1 人 0~3% / 双人 3~10%，2 个初始通用天赋 1 人 100% / 双人 98%·22%·2%，2 个职业分支天赋 6 种编成 95~100%（双人战士 +3 ATK 跨过整数阈值后 2%→100%）；DESIGN_DOC 新增 2.6 节。遗留：战斗无中途回复 + 营地仅 25% 回血导致阵亡雪球、溟月 32 HP 固定 (1,1) 被集火，双人基准档整轮体感比单人容错档更难（建议后续批次从营地复活/站位/下调 V4-02 基准伤害并同步 test_v402 断言处理）；整数伤害阈值敏感；敌方 AI 仍统一普攻。
