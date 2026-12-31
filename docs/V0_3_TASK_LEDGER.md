# kays-adv V0.3 阶段任务台账

- **项目**：Godot 4.7.2 单机回合制 JRPG（`kays-adv`）
- **基线状态**：MVP（`T-01` ~ `T-12`）与 V0.2（`T-13` ~ `T-20`、`P-09`/`P-10`）已完成；`run_headless_checks.sh` 13 步全绿（928 项断言，`combined_exit_code=0`）。
- **核心门禁**：`./run_headless_checks.sh`（默认保持 `scripts/combat/` 核心数学公式零非必要改动）。

---

## 一、 V0.3 任务总表

| Task ID | 阶段 | 任务名称 | 核心交付物（路径） | 依赖 | 验收命令 / 门禁 | 状态 | 备注 |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **V3-01** | A | Git 工作区提交与基线锁定 | Git commit、`docs/PLAYTEST_ISSUES.md` | P-09, P-10 | `git status` 干净（排除 `.godot/` 与 `logs/`）；记录 commit hash | DONE | 基线提交 `78df22d`；核对 `unpack_mvp_archive.sh` 存在 M0 漂移并加非空目录拒绝覆盖护栏（`--force` / `FORCE_UNPACK=1` 显式放行） |
| **V3-02** | A | O-02 人工试玩与 hover 预览抽查 | `docs/PLAYTEST_ISSUES.md`（关闭 O-02） | V3-01 | Godot 4.7.2 真机验证技能悬停、AT 条高亮、`actor_facing` 网格红圈、CP 不足提示 | DONE | computer-use 驱动 Godot 4.7.2 全屏实机 + OS 真实鼠标逐项核对；关闭 O-02，归档 P-11；门禁 13 步全绿（949 断言） |
| **V3-03** | B | 48px 五行战斗帧接入（hero_1 ~ hero_4） | `scenes/battle/UnitView.tscn`、`scripts/ui/UnitView.gd`、`assets/` | V3-02 | `idle` / `run` / `attack\|cast` / `defense` / `hurt-death` 状态切换正常；门禁退出码 `0` | DONE | 256×320 RGBA（64×64 单格、脚底锚点 (32,54)、pixel_scale=1.0，支持正常头身）五行四帧透明 PNG（Nearest / 无 mipmap / 无损导入）已接入 `UnitView` 并同步敌人精灵；状态机切换、朝向翻转与动作驱动验证通过，门禁退出码 0 |
| **V3-04** | B | 脚底锚点、阴影、边界与 Y-Sort 校准 | `scenes/battle/BattleScene.tscn`、`UnitView.tscn`、`DungeonMap.tscn` | V3-03 | 单位不漂浮、不穿模；顿帧闪白与伤害飘字不遮挡关键 AT 槽位 | DONE | 统一脚底锚点与接触阴影（网格 + `PartySpriteStrip` 营地/迷宫/据点顶栏挂件）、行级 Y-Sort/边界钳制；闪白限制在精灵本体矩形，飘字与 INTERRUPT! 横幅钳制在 AT 条安全下沿以下 |
| **V3-05** | C | 拉扯打断、S 技过载与 Boss 反制调优 | `data/skills/mvp_skills.json`、`BossPhaseController.gd` | V3-02 | 重跑 `tools/import_skills.gd` 与 13 步门禁全绿 | DONE | 仅调 JSON（裂风钩锁 CP+14/压力+5、星坠裁决 AT 延迟 24）并经 `import_skills.gd` 重导 `.tres`；打断接入 `interrupt_on_knockback_tiles` 与撞墙冲击判定（hover 预览同步），1 格普通拉拽仍不打断；新增 `boss_action_spec` 提供 P2 AT-12 单体反制 / P3 AT-18 十字反制与规则电报，伤害倍率与核心公式不变；门禁退出码 0（1041 断言） |
| **V3-06** | C | 设施收益与轮回继承曲线复核 | `scripts/town/FacilitySystem.gd`、`CampResolver.gd` | V3-05 | 无单调刷钱解；`save_slot_1.tres` 与 `session.json` 读档恢复一致 | DONE | 宝箱/节点与 Boss 首胜收益按轮回与节点防重复领取（失败 0 金），撤退税改为仅对本趟未结算收益征 20%（战斗撤退与走廊撤退统一结算）并修复中途回据点重置节点漏洞；防刷标记入 `.session.json` 与 `.tres` 双读档一致；新增疗养院 Lv3 深度降压（10%）与委托板 Lv2/Lv3 声望继承率（55%/60%，每 20 折算声望换 1 代币），全部 Lv1/Lv2 锁死基线不变；门禁退出码 0 |

---

## 二、 分批执行说明（给 WorkBuddy 的红线）

### 批次 A：先锁绿线与真机收口（V3-01 ~ V3-02）
1. **先提交再动手**：把 `P-09`/`P-10` 修复、第 13 步测试 `tools/test_p0_wiring_feedback_headless.gd` 及文档更新先做一次短提交（暂不强制 `push`），汇报 commit hash。
2. **人工真机抽查**：你在 Godot 4.7.2 里按以下清单核对并关闭 `O-02`：
   - 悬停不同技能时，AT 条延迟/插队高亮与网格红圈（含 `actor_facing`）是否一致。
   - CP 不足时是否显式提示「无 AT 变化预览」。
   - 战斗中切到营地/据点再切回，棋盘与单位状态是否完整保留。
   - `TownHub` / `DungeonMap` 的「保存进度」「读取进度」按钮启停与恢复是否符合预期。

### 批次 B：视觉与空间锚定收口（V3-03 ~ V3-04）
1. **像素资产规范**：`hero_1` ~ `hero_4` 战斗帧统一采用 `48px` 五行透明 PNG，导入设置关闭 Filter/Mipmaps（使用 Nearest）。
2. **空间锚定**：在 `UnitView.tscn` 统一脚底锚点与接触阴影，`BattleScene.tscn` 与营地场景按 `Y-Sort` 层级排序并做边界钳制，确保顿帧闪白、飘字和 `INTERRUPT!` 横幅不遮挡 AT 条。

### 批次 C：数值与经济平衡（V3-05 ~ V3-06）
1. **技能唯一源**：所有技能数值改动只改 `data/skills/mvp_skills.json`，然后通过 `tools/import_skills.gd` 重新生成 `.tres`。
2. **门禁验证**：每批改动完成后必须执行 `./run_headless_checks.sh`，确认 13 步全绿（`combined_exit_code=0`）。

---

## 三、 执行记录（每轮 WorkBuddy 完成后追加）

- `YYYY-MM-DD | Task ID | Commit Hash | Gate Exit Code | 变更摘要与遗留项`
- 2026-12-31 | V3-01 | 78df22d54fd649d4f7ecb7999d03f5d99a5fbd41（基线提交）；批次 A 提交见下行 | 0 | P-09/P-10 提交锁基线；确认 unpack_mvp_archive.sh 与当前代码存在 M0 漂移（12/16 文件不一致、缺 project.godot 等），加入非空目录覆盖保护。遗留：脚本保留为 M0 历史快照（非当前工程一键导出器）。
- 2026-12-31 | V3-02 | 55dc6bc80961be947a994a54cc17e847d924a945 | 0 | Godot 4.7.2 全屏实机 + OS 真实鼠标完成 O-02 全项核对并关闭 O-02；修复真机发现的 P-11（技能按钮移向格子预览回退普攻、禁用按钮 hover 捕获、暂离/继续战斗纯 UI 通路、DungeonMap 读取按钮）；门禁 13 步全绿合计 949 断言。

- 2026-12-31 | V3-03, V3-04 | 4e7d199187682165aaaf8c50ba96deb963462b3e | 0 | 生成并导入 hero_1~hero_4（另含 goblin、boss_warden 与接触阴影）48px×5 行×4 帧透明 PNG，`project.godot` 默认 Nearest；新增 `PixelUnitSprite.gd` 与 `UnitView`/`BattleScene` 动作状态接线；新增 `PartySpriteStrip` 统一营地/迷宫/据点顶栏锚点与阴影；闪白/飘字/INTERRUPT! 横幅避让 AT 条。门禁 13 步全绿，共 987 断言（test_o01_visual 83/83）。遗留：无。
- 2026-12-31 | V3-05 | c9c6e867477375fb034a7dacb92ce1bab8137123 | 0 | `mvp_skills.json` 小步调优（gale_hook_break CP 14/压力 5；starfall_judgment_scraft delay_at 24）并重跑 `import_skills.gd`；拉扯打断读取 `interrupt_on_knockback_tiles` 并支持撞墙冲击打断（hover 预览同步），保留 1 格无墙拉拽不打断基线；`BossPhaseController.boss_action_spec` 提供 P2 AT-12 / P3 AT-18 十字反制及 `describe_counter_rule` 电报，伤害倍率与原 `boss_attack_spec` 契约不变；四个 S 技 overload_stress=12 等锁死值未动。门禁 13 步全绿，共 1041 断言（test_combat 29/29、test_t20_content 185/185）。遗留：无。
- 2026-12-31 | V3-06 | c9c6e867477375fb034a7dacb92ce1bab8137123 | 0 | 三层防刷钱闭环：宝箱按轮回限领、战斗失败 0 金且同节点/同 Boss 首胜外重复胜利 0 金、撤退仅对本趟收益征 20% 税款（存款不误扣）且战斗撤退与走廊撤退共用 `apply_retreat_settlement`，另修复远征中回据点再进迷宫免费重置节点漏洞；宝箱/收益领取记录与远征状态写入 `save_slot_1.session.json`，与 `save_slot_1.tres` 读档恢复一致；设施新增 Lv3 疗养院深度降压 10% 与委托板 Lv2/Lv3 声望继承率 55%/60%（20 声望换 1 legacy_token，下一轮开启前结算），Lv1/Lv2 数值与遗产代币保留基线全部不变。门禁 13 步全绿，共 1041 断言（test_dungeon 41/41、test_save 107/107）。遗留：无。
- 2026-12-31 | POST-V0.3 主角定名 | 43c204215e27381105ebc377f30ac74022409ecd | 0 | 主角定为 hero_1 位（ID 与前排破甲技能组不变），显示名由「剑士 雷恩」改为「凯」：`mvp_skills.json` 及技能 notes 经 `import_skills.gd` 重导 `.tres`，`GameSession.gd` 兜底名单与 `test_o01_visual` 断言同步更新；存档快照按 id 覆盖数值不存名字，旧档读取亦显示「凯」。门禁 13 步全绿（1041 断言）。主角新像素形象（眼镜/白 Polo/黑领/红徽）待美术生成后替换 hero_1.png。遗留：无。
- 2026-12-31 | POST-V0.3 正常头身画布升级 | 0bdfb5d2f755009d250199a4f1e43a4417e8f47e | 0 | 为支持凯正常头身立绘，战斗精灵单格由 48×48 升级为 64×64（整张表 256×320，4列×5行不变，脚底锚点改为 (32,54)，pixel_scale 固定 1.0）；UnitView 左侧舞台扩至 64×64、文字左边距调至 68px；顶栏 PartySpriteStrip 舞台同步 64×64 并上移使脚底落在顶栏下沿；现有 6 张占位表无损平移到新规格，generate_sprites.py 同步输出 256×320。test_o01_visual 由 83 增至 89（新增 64×64 尺寸、pixel_scale=1.0、整张精灵矩形不出格断言），门禁 13 步全绿，共 1047 断言。遗留：凯及其他角色待替换正常头身新立绘。
- 2026-12-31 | POST-V0.3 主角转职与天赋树 | a81bed2d6bf22f23eae27c372c30f3a7508770ed | 0 | 新增纯逻辑 `JobTalentSystem`（RefCounted）与 `CycleStateData` Meta 字段（`protagonist_job_id`/`talent_points`/`unlocked_talents`，跨轮回继承，新轮回 +2 点，洗点全额返还）；`mvp_skills.json` 新增 `job_classes` 与法师/弓手 8 个技能（16→24 技能，重跑 `import_skills.gd` 仅新增 8 个 `.tres`，S 技满足 100CP/插队/过载12 契约）；凯默认战士完全保持原 HP44/攻13/速11.0 与原 3 战技+S，转法师（HP36/攻15/速12）或弓箭手（HP38/攻12/速14）切换属性、3 战技与 S 技并保持名字「凯」、CP 与压力；新增第 6 界面 `JobTalentView`（据点「转职 / 天赋」入口），天赋 11 节点（通用根基 2 + 三系分支各 3，前置解锁，分支加成仅对应职业生效），暴击天赋经 `BattleScene._env_for_attacker` 仅对 `hero_1` 生效；新增 `hero_1_mage.png`/`hero_1_archer.png` 换色占位表（256×320，正式立绘生成后直接覆盖同名文件）。门禁 13 步全绿（`combined_exit_code=0`，0 SCRIPT ERROR），总断言由 1047 增至 1162（test_scenes 20/20、test_ui_playthrough 57/57、test_save 132/132、test_t20_content 248/248、test_o01_visual 97/97、test_p0_wiring 136/136）。遗留：凯三职业正式立绘待美术生成后替换。
- 2026-12-31 | POST-V0.3 凯三职业正式立绘与数据驱动扩展 | f63b978068e88553d3c68f125654adc4636e9e97 | 0 | 接入凯正式立绘：`hero_1.png`（战士剑盾甲）、`hero_1_mage.png`（法师紫袍法杖）、`hero_1_archer.png`（弓手披风长弓）由 Nano Banana 原图经逐格抠绿（保留暗绿披风与青色法术）、颜色反解去绿边、预乘 Alpha 缩放、脚底锚点 (32,54) 对齐后导出 256×320 RGBA 透明表直接覆盖，替换原换色占位图；战斗格、顶栏与转职页实机换装与技能组验证通过。职业与天赋树改为数据驱动：天赋节点/分支列/经济点数全部迁入 `mvp_skills.json` 的 `talent_tree`（支持 `req` 数组多前置、`jobs` 多职业作用域、自动补隐式分支列），`job_classes` 支持可选 `sprite_sheet`、`skill_slot_count`（默认 3，范围 1~6）与自定义 `bonus` 数值键；`JobTalentSystem` 保留全部旧 API 与 `TALENT_ORDER`/`TALENT_NODES` 静态属性兼容并提供 `reload_from_file`/`reload_from_dict`；`JobTalentView` 改为按配置动态生成职业卡与分支列（滚动容器+流式根节点，新增职业不再撑爆 1280×720）；`import_skills.gd` 新增重复职业 ID、`skill_slot_count`、属性正数与 `talent_tree` schema/引用存在性/前置无环（DAG）/作用域职业合法性校验；`PixelUnitSprite` 按职业 `sprite_sheet` 选皮并在新职业贴图缺失时回退默认表。测试新增第 4 职业圣骑士/武僧动态注入、多前置、自定义加成键、UI 动态按钮点击与正式表透明角像素断言；`test_t20_content` 248→276、`test_o01_visual` 97→109，门禁 13 步全绿（`combined_exit_code=0`，0 SCRIPT ERROR），总断言 1162→1202。遗留：无。
- 2026-12-31 | POST-V0.3 删除其他同伴（保留凯单人队） | fb6a5e22770cc8e03c884124ac01a0bf3cf104fa | 0 | 按需求暂时移除主角以外角色以便逐个重新设计：删除同伴 hero_2 艾拉、hero_3 拜恩、hero_4 希尔及其 12 个专属技能（skills 由 24 降至 12，全部为凯三职业技能与 S 技），导表后仅存 12 个技能 .tres 与 1 个 hero_1.tres；删除 hero_2~4.png 及 .import 立绘；GameSession 兜底名单仅留凯并去掉固定 4 人判断、始终将凯排首位；BattleScene 入场改为按 session.roster 实际成员动态摆位（支持 1~N 人，未来加回同伴无需改代码）；import_skills.gd 新增校验通过后的残留 .tres 自动清理；generate_sprites.py 不再重生成 hero_2~4；凯的三职业、天赋树、正式立绘与敌人/Boss 保持不变。门禁 13 步全绿（combined_exit_code=0，0 SCRIPT ERROR），总断言 1202→1107（test_p2_companions 重写为同伴契约/零残留/凯机制/动态加回同伴上场测试 93/93，test_o01_visual 106/106，test_ui_playthrough 56/56）。窗口实机截图确认据点顶栏、战斗棋盘与面板、营地小队均只剩凯。
- 2026-12-31 | POST-V0.3 主角设定v2（统一皮甲·职业只换武器） | b6be09e2c611277b8dced7ff8cc0ff1e0c6a4dd0 | N/A（纯文档批次，无代码改动未跑门禁） | 设计变更：凯三职业形象统一为同一套棕色皮甲（黑框方眼镜/深棕黑短发/白 Polo 红徽保留），转职只更换武器——战士骑士长剑、法师青蓝水晶法杖、弓手反曲猎弓；三职业贴图为同一身体的武器变体（hero_1.png 为母版）。`DESIGN_DOC.md` 新增「主角视觉契约（设定 v2）」段落，新增职业步骤注明新职业贴图只做武器变体；仓库外提示词手册 `KAI_NANOBANANA_PROMPTS.md` 重写为「皮甲母版 → 武器变体」流程（母版 5 行/整表提示词 + 法师/弓手行级替换指令 + 身体一致性返修指令）。当前三张旧设定立绘（重甲/紫袍/绿披风）作为占位保留，新母版出图后同名覆盖、配置不变。遗留：等待皮甲母版与两张武器变体立绘。
- 2026-12-31 | POST-V0.3 主角设定v3（统一游侠装束·职业只换武器） | d844dd8031371603f3aa0bcf55900a2634b022a0 | N/A（纯文档批次，无代码改动未跑门禁） | 设计变更：凯三职业形象由 v2 棕色皮甲升级为统一**游侠装束**（土棕皮质护胸双扣带 + 白 Polo 红徽外露 + 深林绿短斗篷兜帽垂后约 #3A5A40 + 右肩箭袋 + 皮护腕及膝皮靴，眼镜/短发保留），转职仍只换武器（战士长剑/法师青蓝水晶法杖/弓手反曲猎弓）；斗篷指定深色低饱和绿远离 #00FF00 以防抠图误删（沿用旧弓手暗绿披风的背景反解经验）。`DESIGN_DOC.md` 视觉契约更新为 v3；仓库外提示词合并为单一 `KAI_NANOBANANA_PROMPTS.md`（游侠装母版 5 行/整表提示词 + 法师/弓手行级与整表武器替换指令 + 单帧保底模板 + 返修指令含斗篷改色 + 抠图验收），原 `KAI_V2_PROMPT_COLLECTION.md` 已并入并删除。遗留：等待游侠装母版与两张武器变体立绘。
- 2026-12-31 | POST-V0.3 游侠装正式立绘接入（设定v3落地） | f355c55c097b4ffa9758a5124f8df71d4e20caae | 0 | 三张 Nano Banana 游侠装新立绘（战士剑/法师杖/弓手弓，统一土棕皮甲+白Polo红徽+深林绿斗篷兜帽垂后+右肩箭袋）经既有管线处理：逐格抠绿（excess=G-max(R,B) 线性覆盖率+背景色反解去绿边+暖橄榄去spill）、预乘 Alpha LANCZOS 缩放、站立身高统一约 47px、脚底锚点精确 (32,54)、每格独立 64×64 缓冲合成，导出 256×320 RGBA 透明表同名覆盖 hero_1.png/hero_1_mage.png/hero_1_archer.png；程序化验收强绿残留 0 像素（mild 绿均色约(62,100,63)为斗篷受光面合法前景）、min 边距 2px 无切边；重建 Godot 导入缓存后实机截图验证战斗格三职业新装与武器正确。门禁 13 步全绿（combined_exit_code=0，0 SCRIPT ERROR），总断言 1107。遗留：无。
- 2026-12-31 | V4-01（已转入 V0.4 台账） | 2ca8c7eb6a0a7c4e246b54d22a94be4bc08c5aab | 0 | 第 2 名同伴溟月（hero_2·海嗣术士）接入：新增 3 战技 + 1 专属 S 技（总技能 12→16）与 `supplies_cost`/`supply_style`/`supply_fallback`/`ally_stress_relief` 技能字段，纯逻辑 `scripts/town/TideResonanceSystem.gd` 承载补给联动与潮汐共鸣池（不改 `scripts/combat/` 核心数学）；`BattleScene`/`CampResolver`/`CampView`/`SaveManager`/`MainController`/`CycleSummary`/`TownHub` 接入补给校验/降格/透支、示弱认错态、CP 返还、营地降压 +4、据点羁绊提示与轮回边界；`assets/battle/heroes/hero_2.png` 占位 5 行帧表（256×320 RGBA，脚底 (32,54)）；`test_p2_companions` 重写为双人队契约 + 溟月机制（533 断言），`test_ui_playthrough`/`test_t20_content`/`test_o04_design`/`test_o01_visual`/`test_p0_wiring_feedback` 适配双人队。门禁 13 步全绿（combined_exit_code=0，0 SCRIPT ERROR），总断言 1107→1552；实机截图验证战斗补给 UI/营地/据点。遗留：溟月正式动作帧与「撒娇待机 / 慌张认错」表现待美术提供。详见 `docs/V0_4_TASK_LEDGER.md` V4-01。

- 2026-12-31 | V4-02 | 521f72026299c4459bf63ab6adbeb59d90a0c91f | V4-02 敌人遭遇数据化：新增 `data/encounters/encounters.json`（默认基准 `goblin_patrol` + `shield_outpost`/`crag_skirmishers`/`abyss_cult`，覆盖前排盾/远程/读条怪与 4 套地形）与 `scripts/combat/EncounterTable.gd`（纯校验/归一化/缺失兜底）；`BattleScene` 改为配置驱动遭遇与地形，Boss 保持基准地形；`session.pending_encounter_id` + 迷宫节点/伏击路由 + 存档侧车；新增 `tools/test_v402_encounters_headless.gd`（312 断言）并将门禁扩为 14 步。门禁 14 步全绿（`combined_exit_code=0`，0 SCRIPT ERROR），总断言 1552→1864；实机截图验证 3 组新遭遇。详情见 `docs/V0_4_TASK_LEDGER.md` V4-02。

- 2026-12-31 | V4-03 | 8df04f45a3f117821b910835c5b17a9311ca3574 | V4-03 单人/双人队数值与 Boss 曲线复核：新增平衡模拟器 `tools/balance_sim.gd`（真实战斗公式 + 固定种子，非门禁）；`encounters.json` 新增 `party_scaling`（1 人容错档 敌 0.60/0.60、Boss 0.70/0.60、1 随从；2 人中性 ×1.0、2 随从）与 `EncounterTable` 缩放 API/校验；`BossPhaseController` Boss 180/14→100/8、随从 26/8→14/5、P2 1.1→1.08、P3 1.25→1.18、反制比 1.3→1.2；`BattleScene` 按队伍人数套档并修复情报栏跨战斗残留行；新增 `tools/test_v403_balance_headless.gd`（152 断言）并将门禁扩为 15 步。门禁 15 步全绿（`combined_exit_code=0`，0 SCRIPT ERROR），总断言 1864→2020。详情见 `docs/V0_4_TASK_LEDGER.md` V4-03。
- 2026-12-31 | V4-03P | 6c084242213897c9220a06b1034cbb713d5d679c | V4-03 遗留 #2/#3 收尾（已转入 V0.4 台账 V4-03P）：新增纯逻辑 `scripts/combat/PartyFormation.gd`（`is_backline`/`placement_order`/`assign_cells`/`pick_enemy_target`），双人队 凯 (1,1) 前排 + 溟月 (0,1) 后排且四组遭遇每个敌人到凯严格更近；`BattleScene` 摆位走编队并跳过 `hp<=0` 阵亡角色（不占格、不入 AT，修复尸体吸收单体攻击的漏洞），`_enemy_turn` 改用共享目标规则（最近存活、同距优先 max_hp）；`TideResonanceSystem.camp_bonuses_for` 补给充足且溟月在队时新增 `camp_heal_bonus +0.15`（营地回血 25%→40%）；`CombatResolver.roll_damage` 目标级小数进位 `dmg_carry`（首击=round，N 击=round(sum)，P2 8.64×10=86 vs P3 9.44×10=94）；`balance_sim` 同步镜像并修正阵亡占位偏差；`test_v403_balance` 152→209、`test_p2_companions` 533→537、`test_o04_design`/`test_o01_visual` 适配；门禁 15 步全绿（`combined_exit_code=0`，0 SCRIPT ERROR），总断言 2020→2081；实机截图 `v403p_duo_formation.png`、`v403p_down_hero_off_board.png`；遗留：双人弓手整轮仍受无中途回复/单营地影响（见 `DESIGN_DOC` 2.6 风险 #1）。
- 2026-12-31 | RULE | cfaf9dd | AGENTS.md 第 6 节新增「Post-Task Wrap-up（每次任务强制）」：任务完成必须更新三台账（V0_4 状态与执行记录 / V0_3 追加记录 / WORKBUDDY 门禁状态与小结）与工作区外日志，并先提交工作改动、再以该提交哈希回填台账提交（仅本地提交，不 push），收尾 `git status --short` 干净并汇报哈希。
- 2026-12-31 | SYNC | 53b0f98 | 台账已随本地提交入库（工作区干净）；`git push origin main` 本环境不可达（HTTPS 代理 504 / schannel TLS 失败、直连超时；SSH 22 可连但本机 key 未授权 GitHub）。已生成离线包 `downloads/kays-adv-main-53b0f98.bundle`（975K，含全部 35 个领先提交）供其他机器 `git clone/fetch`；网络或凭据恢复后执行 `git push origin main`。
