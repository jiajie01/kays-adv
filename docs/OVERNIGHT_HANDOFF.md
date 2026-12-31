# `kays-adv` 多子 Agent 过夜编排交接报告

> **执行日期**：2026-12-31
> **任务来源**：`kays-adv 多子 Agent 过夜编排任务单 (1).md`
> **起始基线**：`1090065`（V4-13 / R-04，23 步门禁 4100 断言）
> **最终门禁**：`./run_headless_checks.sh` **23 步全绿，`combined_exit_code=0`，总断言 4136（Gate 2 结果），`SCRIPT ERROR = 0`**

---

## 一、各阶段状态

| 阶段 | 子 Agent | 状态 | Commit | 说明 |
| :--- | :--- | :--- | :--- | :--- |
| Wave 1（并行） | `Agent-Assets` | **DONE（未回滚）** | `25d87f2` | 素材盘点、2 个 Python 校验/抠图脚本、`logs/overnight_s1_assets.md`；故意不建重复 `mingyue.png` |
| Wave 1（并行） | `Agent-DataSim` | **DONE（未回滚）** | `25d87f2` | 溟月字段核对（与文档完全一致）、新建 `data/talents/protagonist_talents.json`、`import_skills.gd` 校验与只读快照 API |
| Gate 1（串行） | `Agent-Gate` | **PASS（一次过）** | `25d87f2` | 23 步门禁全绿，4100 断言，`scripts/combat/` 零改动，本地 commit，未 push |
| Wave 2（并行） | `Agent-Route` | **DONE（未回滚）** | `e5b4464` | 侧车新增 `current_route_id` / `current_node_id` 并双向兼容旧档；岔路 `bg_cave` 支线预览控件与 tooltip 补给/遇敌说明；`test_dungeon` 补 36 条断言 |
| Wave 2（并行） | `Agent-BattleUI` | **DONE（未回滚）** | `e5b4464` | 缺 CP / 缺补给右上角角标、BGM ducking（暴击/重击顿帧/S 技触发）、S 技与打断屏幕边缘闪光、`ATBar` 延迟 meta、脚底阴影固定贴地 |
| Gate 2（串行） | `Agent-Gate` | **PASS（一次过）** | `e5b4464` | 23 步门禁全绿，**4100 → 4136 断言**，`BattleScene.gd` 1387 行（在 1101..1449 区间），`scripts/combat/` 零改动 |
| Wave 3（串行） | `Agent-DataSim` | **DONE** | 无（只读） | 平衡压测报告 `logs/overnight_balance_report.md`（矩阵 100%、整轮分层胜率、模拟下界分析）；核心 3 项回归 29/19/77 全过 |
| Wave 3（串行） | `Agent-Gate` | **DONE** | 本文件对应 commit | 生成 `logs/overnight_blockers.md`（无阻塞无回滚）与本交接文档 |

> **防重复说明**：任务单中「双城固定主干线（城A→林1→岔路[锁]→林2→城B）」与「战斗布局重排/统一主题/悬停预览/置灰文案/飘字分型」在执行前已由仓库的 **V4-13 / R-04** 与 **V4-12** 批次落地。本任务 Wave 2 只做**增量收口**（规范侧车字段名 `current_route_id`/`current_node_id`、补岔路 `bg_cave` 展示、补右上角缺 CP/缺补给角标、补 BGM ducking 与边缘闪光、校准脚底阴影贴地），没有推倒重写已有实现。
> 按用户要求与任务单红线 5，本次全程**只做本地 commit，不 `git push`**，不写仓库外 memory 文件。

---

## 二、改动清单（按 Wave 归类）

### Wave 1（commit `25d87f2`）
- 新增 `data/talents/protagonist_talents.json`：`version=1`、`mode="read_only"`，含 `discipline`（执律）、`nightwatch`（守夜）、`dreamtrace`（溯梦）三分支，每系 4 个温和占位 modifier，**未接入战斗运行时**。
- 修改 `tools/import_skills.gd`：
  - 新增 `validate_protagonist_talents()`（分支/ID/`target_stat` 白名单/`op`/数值范围校验）与只读深拷贝快照 `protagonist_talent_modifier_snapshot()`。
  - 新增溟月武器与 `supplies_cost` 字段与 `docs/CHARACTER_MINGYUE.md` 的一致性自检（原 5 键 weapon、补给三态/fallback 白名单未动）。
  - 原导出行为完全不变（仍导出 16 技能 + 2 同伴 `.tres`，内容零 diff）。
- 新增 `tools/verify_assets_overnight.py`（PIL 离线帧表/透明/绿边/脚底 y=54/Nearest 与 `.import` 校验，PASS/WARN/FAIL 分级）。
- 新增 `tools/chroma_key_nearest_overnight.py`（默认 dry-run 零写入、拒绝覆盖已有文件，支持边界洪泛软抠图、去绿边与脚底锚点对齐导出）。
- 日志：`logs/overnight_s1_assets.md`、`logs/overnight_s1_datasim.md`。

### Wave 2（commit `e5b4464`）
- `autoload/SaveManager.gd`：`capture_session_snapshot` 增加 `current_route_id`、`current_node_id`（保留 `route_id`/`current_node`/`current_town_id` 兼容）；`apply_session_snapshot` 支持仅新字段恢复、显式 `current_node_id` 优先、非法 id 回退与 legacy 快照兼容。Meta 主档 `CycleStateData` 不写任何局内路线/补给字段。
- `scripts/dungeon/RouteTemplates.gd`：岔路 `side_branch` 增 `"preview_bg": "bg_cave"` 只读说明；5 节点主结构未变。
- `scripts/ui/DungeonMap.gd`：新增 `_side_preview_row` 支线预览（到岔路时显示 `bg_cave` 与「暂锁」提示），不改 `_bg_banner` 主背景切换与路线卡片数量；tooltip 明确林间遇敌 `encounter_id` 与补给 `-N`。
- `scripts/ui/UiTheme.gd` + `BattleScene.gd`：技能/S 技按钮右上角新增 `LockBadge`（「缺CP」/「缺补给」），原文本 `lock_note` 与 `HoverCatcher` 保留；S 技触发 `_fx.on_s_craft_burst()`。
- `scripts/ui/BattleFXLayer.gd`：`duck_bgm()`（动态取 `/root/AudioManager._bgm_player`，无头只计 `duck_count` 等逻辑状态不建节点；有设备时 tween 压低 10dB 再平滑恢复，不写 `audio_settings.cfg`，`cancel_transients()` 安全复位）；暴击、重击顿帧、S 技触发 duck；S 技紫边闪、打断红边闪。
- `scripts/ui/ATBar.gd`：槽位补 `at_tags` / `delayed_or_interrupted` meta（保持 ≤36px 高度）。
- `scripts/ui/PixelUnitSprite.gd` + `UnitView.gd`：阴影固定在 `foot_anchor` 地面投影点（`SHADOW_GROUND_OFFSET`），倒地/闪白/浮动不偏移旋转。
- `tools/test_dungeon_headless.gd`：新增侧车新字段、兼容与 Meta/Cycle Local 隔离测试，`Passed` 从 41 升至 **77**。

### Wave 3
- `logs/overnight_balance_report.md`（压测原始数据与结论）
- `logs/overnight_blockers.md`（无阻塞/回滚记录 + 非阻塞遗留缺口）
- `docs/OVERNIGHT_HANDOFF.md`（本文件）

---

## 三、测试与断言数

- **Gate 1**（commit `25d87f2`）：23 步全绿，`combined_exit_code=0`，总断言 **4100**，`SCRIPT ERROR = 0`。
- **Gate 2**（commit `e5b4464`）：23 步全绿，`combined_exit_code=0`，总断言 **4136**，`SCRIPT ERROR = 0`。
- **Wave 3 核心回归**：`test_combat` 29/29、`test_cycle_quest` 19/19、`test_dungeon` 77/77，均 0 `SCRIPT ERROR`。
- **压测速览**（`runs=50`，详表见 `logs/overnight_balance_report.md`）：
  - 满血单场矩阵：无天赋与 2 通用天赋下 30 格全部 **100%** 胜率（无天赋 Boss 余血 22%~46%）。
  - 整轮无天赋胜率（战士/法师/弓手）：单人 `98% / 100% / 34%`，双人（配溟月）`100% / 20% / 0%`。
  - 整轮初始 2 通用天赋胜率：单人 `100% / 100% / 100%`，双人 `100% / 96% / 14%`。
  - 说明：双人整轮低胜率主要是模拟下界（0 补给时模拟器不肯让溟月透支放 S 技；`cp_start=100` 时 6 组 Boss 胜率全 100%），未在本任务擅改数值。

---

## 四、早间 `O-02` 真机抽查清单（3 分钟）

启动真机（Git Bash）：

```bash
GODOT_BIN="C:/Users/Z/AppData/Local/WorkBuddy-Apps/Godot4.7.2/godot.cmd" ./run_game.sh
```

（或直接双击 `run_game.cmd`；无头门禁复跑：`GODOT_BIN="C:/Users/Z/AppData/Local/WorkBuddy-Apps/Godot4.7.2/godot.cmd" ./run_headless_checks.sh`）

请按顺序用真实鼠标核对：

1. **双城路线移动与补给**
   - 在据点/迷宫选择「双城官道」（`twin_city_road`），确认显示 5 张横向连线卡片（城邦A → 林间小径 → 岔路空地 → 林间小径 → 城邦B），只有下一格可点。
   - 点击推进：出发停留城邦A（补给不扣）→ 进林间小径 1 触发战斗并扣 1 补给 → 回迷宫到岔路空地：确认岔路节点下方/旁边出现 **洞穴 `bg_cave` 预览与「暂锁」提示**，主背景仍是 `bg_crossroad`，tooltip 有解锁提示。
   - 到岔路后点击「保存进度」，退出/切换后点「读取进度」：确认回到岔路位置、路线 `twin_city_road`、补给数量与所在城邦一致。
2. **战斗悬停与置灰角标（O-02 核心回归）**
   - 进入一场普通战：鼠标悬停「裂风钩锁/破阵钩锁」等战技，确认可达范围高亮、目标格出现 AoE 圈与推拉箭头、AT 条受影响槽位高亮；从按钮移向目标格预览不回跳成普攻。
   - 制造或观察低 CP 状态（或直接切到刚开局 CP 20 放不出 30 CP 技能的角色）：确认技能按钮既保留「（CP 不足 x/y）」文案，右上角还出现 **「缺CP」小角标**，tooltip 有 `⛔` 提示；溟月补给 <1 放耗粮技能时出现 **「缺补给」角标**。
   - 点选技能确认单位脚底与接触阴影贴合（移动、受击、倒地平躺时阴影始终贴地不飘起）。
3. **出招反馈与 BGM Ducking（需有声音输出设备）**
   - 战斗音乐播放中，打出暴击 / S-Craft（100 CP）或触发 `INTERRUPT!` 打断：应听到 BGM **短暂压低约 0.35 秒后恢复**，同时屏幕边缘有对应短促闪光（S 技紫边、打断红边）且顿帧/震屏正常；连续放技能后 BGM 音量不会越来越小（不漂移），撤退或战斗结束后音量恢复正常。
   - 无音频输出设备时报 `WASAPI` 初始化错误属宿主环境限制，不影响流程。
4. **存档双轨快速复核**
   - 主档 `user://save_slot_1.tres` 只含 Meta/轮回字段；`user://save_slot_1.session.json` 里能看到 `route_id`、`current_route_id`、`current_node`、`current_node_id`、`current_town_id` 与 `supplies`，且两者恢复一致。

---

## 五、`git log --oneline -n 10`（生成时快照，最终交接 commit 在其上方再加 1 条）

```text
e5b4464 feat(overnight-w2): 双城侧车契约与岔路预览 + 战斗角标/BGM ducking/锚点阴影校准 (Wave 2)
25d87f2 chore(overnight-w1): 素材校验/绿幕安全脚本与主角三系天赋只读骨架 (Wave 1)
1090065 docs(ledger): 记录V4-13/R-04双城闭环美术挂接批次并回填哈希
8a64bb8 feat(dungeon): 双城闭环R-04美术挂接——节点id/type/bg_key契约/背景占位横幅/节点图标/溟月头像行
7fc5320 docs(ledger): 记录V4-13固定双城城际主干线批次并回填哈希
87d5716 feat(dungeon): 固定双城城际主干线——双城官道路线/点击前进连线卡片/城邦委托板/侧车城邦字段(V4-13)
f6400f3 docs(ledger): 记录V4-12战斗交互重构批次并回填哈希
6dc07eb feat(ui): 战斗交互重构——布局重排/统一battle样式/悬停范围与置灰原因/飘字分型(V4-12)
013d8d5 docs(ledger): 记录V4-11溟月档案与字段契约批次并回填哈希
557fa47 feat(mingyue): 补溟月武器与supplies_cost字段契约并加强导表校验(V4-11)
```

---

## 六、后续台账收口（V4-14 ~ V4-17，交接之后追加）

- 溟月认错立绘 `assets/battle/heroes/hero_2_apology.png` 已正式入库并在 `tide_apology_state` / `tide_weak_rounds > 0` 时由战斗格子切换（带「·认错」标签），上文 O-02 中「认错变体尚未入库」的描述已过时。
- 城邦 A/B 市集差异、城邦背景缩略图与侧车 `market_purchases` 账本已实装；营火羁绊/剧情扩展台词与 Boss 横幅收束已实装；`balance_sim` 矩阵 `avgHp` 百分比列已修正。
- 门禁已由 23 步升至 **24 步**（新增 `test_v416_town_market`），最新一次全量门禁 24 步全绿、0 `SCRIPT ERROR`、测试断言合计 **4356**；资产校验更新为 `PASS=25 WARN=8 FAIL=0`。
