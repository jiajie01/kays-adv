# Godot 4 单机回合制 JRPG（MVP）设计文档

> **项目定位**：结合《暗黑地牢》的探索压迫感与站位风险、《空之轨迹》的 AT 时间轴与范围走位、《轮回与梦之旅人》的群像委托与轮回主线，打造一款 **Godot 4** 驱动的轻奇幻单机回合制 JRPG。

---

## 一、 核心设计融合（取与舍）

为了避免“又肝又碎”以及冷硬绝望与王道羁绊的基调冲突，采用**光暗双层架构**：

| 维度 | 核心借鉴 | 保留与改造 | 避坑原则 |
| :--- | :--- | :--- | :--- |
| **探索层** | 《暗黑地牢》 | 节点走廊、火把/光照衰减、补给消耗、营地生火（回血/降压 + 触发同伴短对话）、随时撤退止损 | 去掉纯随机跳脸挫败感，改为可预判的机关与敌方意图 |
| **战斗层** | 《空之轨迹》 | AT 行动时间轴、网格走位、AoE 范围几何、读条技打断、CP 与 S-Craft 插队抢拍 | 结合推拉换位与压力过载，防止无脑连携秒杀；把集火权完全交还给玩家 |
| **剧情/委托/主线** | 《轮回与梦之旅人》 | 多角色群像委托板、时间推进与死线压力、据点经营、跨轮回继承（Meta） | 核心主角团采用“重伤退场/周期休整”替代永久删档，不可逆代价放在 NPC 命运与分支关闭上 |

---

## 二、 战斗系统：AT 时间轴 + 网格走位 + CP/压力双轨

### 2.1 AT 时间轴与插队/延迟规则

| 机制 | 规则定义 | 数值/公式建议 | 战术意义 |
| :--- | :--- | :--- | :--- |
| **行动槽（AT）** | 每单位维护 `at_progress`（`0 ~ 100`），达到 `100` 获得行动权；结算后重置并保留少量溢出 | 每次推进 `speed * delta_factor`；行动后保留 `15%` 溢出 | 速度影响出手频率，但可通过延迟压制慢速重甲 |
| **出手延迟（Delay）** | 命中带延迟词条的技能时，回退目标 `at_progress` | 轻延迟 `-25` 进度；重延迟 `-45`（单场同一目标上限 2 次） | 打断敌人读条/蓄力，抢出集火窗口 |
| **加速/抢拍（Haste）** | 提升推进速率或直接拉升 `at_progress` | 加速 `+30%` 速度，或瞬移 `+35` 进度 | 提前给残血补盾、推怪进陷阱 |
| **S-Craft 插队** | 消耗 **100 CP**，无视当前 AT 顺序立即插入当前行动者之前结算 | 每回合全队最多触发 **1 次插队**；附带 `12` 点过载压力 | 保留“抢槽反杀”爽感，防止无限插队锁死 AI |
| **读条技（Arts/Cast）** | 进入 `casting` 态，在 AT 条显示预计落地格与范围红圈 | 读条期被击退/拉拽 `>= 2` 格或受眩晕即打断 | 把“看红圈走位/推拉”变成硬核交互 |

### 2.2 网格规则表（建议 $7 \times 3$ 场域，4 人小队）

| 维度 | 规则定义 | 数值/判定建议 | 联动效果 |
| :--- | :--- | :--- | :--- |
| **阵型与朝向** | 场域分 $x$ 列（`0..6`）、$y$ 行（`0..2`）；我方默认朝右，敌方默认朝左 | 常规单位占 $1 \times 1$ | 决定直线贯穿、扇形朝向与背击判定 |
| **位移（推/拉/换位）** | 推（Push）、拉（Pull）、互换（Swap）；遇障碍格或单位触发碰撞 | 撞墙/撞单位额外造成 $0.35 \times \text{ATK}$ 钝击 + 触发地形效果 | 把后排脆皮拉进前排集火，或把怪推上火药/尖刺格 |
| **范围几何（AoE）** | 单体、直线贯穿、十字、菱形、扇形 | 中心格 `100%` 伤害，边缘格 `65%` 伤害（可配友伤开关） | 配合拉扯聚怪后再吃高倍导力技 |
| **地形格（Hazard）** | 燃烧、尖刺、掩体、墙体 | 掩体提供 `25%` 减伤；燃烧/尖刺踏入或被推入时结算一次 | 探索层光照与机关可影响部分战场的初始地形 |

### 2.3 CP / 压力（Stress）联动表

| 触发源 | CP 变化 | 压力（Stress）变化 | 联动规则与上限 |
| :--- | :--- | :--- | :--- |
| **常规普攻/命中** | `+15` | `+0` | 稳定攒槽，保证循环不断 |
| **受击（HP 受损）** | `+12` | `+8`（受撞墙额外 `+6`） | 挨打加快 S 技充能，同时逼近崩溃阈值 |
| **释放普通战技** | `-20 ~ -45` | `+0 ~ +4` | 常规控场与位移出口 |
| **S-Craft 插队释放** | `-100` | `+12`（过载代价） | 避免无脑连发 |
| **压力达到 100（检定）** | 觉醒：`+30`；崩溃：归 `0` | 觉醒：归 `40`；崩溃：归 `60` | 35% 概率觉醒（Virtuous），65% 概率崩溃（Afflicted） |

### 2.4 3 个核心验证技能（对应 `data/skills/mvp_skills.json`）
1. **破阵钩锁（`gale_hook_break`）**：直线拉拽（`push_distance: -2`），打断读条并触发撞墙/地形联动。
2. **星辉导力阵（`astral_nova_cast`）**：菱形 AoE 读条技（`cast_time_at: 25.0`，开启友伤），需要看红圈规避或用位移聚怪。
3. **晓光断罪·S（`dawn_judgment_scraft`）**：消耗 `100 CP` 插队抢拍的扇形必杀，带眩晕与 `12` 点过载压力。

#### `job_classes` 字段（主角凯三职业模板，JSON Schema 示例）

`mvp_skills.json` 顶层新增 `job_classes` 数组（与 `skills` 并列），由 `tools/import_skills.gd` 校验其 3 个非 S 战技与专属 S 技（完整镜像既有同伴套装的默认战士除外），供 `JobTalentSystem` 读取：

```json
{
  "job_classes": [
    {
      "id": "mage",
      "name": "法师",
      "role": "job_mage",
      "role_label": "法师 · 术式轰炸",
      "skill_ids": ["kai_mage_arc_bolt", "kai_mage_frost_ring", "kai_mage_star_ward"],
      "s_craft_id": "kai_mage_celestial_nova_scraft",
      "max_hp": 36,
      "atk": 15,
      "speed": 12.0,
      "notes": "凯法师职业模板；skill_ids 固定 3 个非 S 战技，s_craft_id 指向 100 CP 插队 S 技。"
    }
  ]
}
```

主角职业与天赋持久化在 `CycleStateData` 跨轮回继承区（Meta）：`protagonist_job_id`（默认 `&"warrior"`）、`talent_points`（初始 `2`）、`unlocked_talents`（`Array[StringName]`）；HP/CP/压力仍存 `.session.json` 侧车快照。天赋树规则由纯逻辑 `scripts/town/JobTalentSystem.gd`（`RefCounted`）计算，不改 `CombatResolver` 核心公式；暴击天赋通过 `BattleScene._env_for_attacker` 只对 `hero_1` 生效。

---

## 三、 探索、委托与轮回系统

### 3.1 探索循环（暗黑地牢味）
* **光照与补给**：探索步数消耗天数与光照；亮度影响遇敌率、暴击/压力增幅与隐藏事件检定。
* **营地休整**：消耗天数与补给进行回血/降压，并触发同伴短对话补充羁绊感。
* **撤退与保留**：允许随时撤退保留大部分战利品，但委托倒计时仍按消耗天数推进。

### 3.2 委托系统（`QuestData` 静态配置 + `QuestRuntime` 动态存档）
* **分类**：悬赏讨伐（`BOUNTY`）、迷宫勘测（`SURVEY`）、人物羁绊（`CHARACTER`）、主线（`MAIN`）。
* **时间演化**：通过 `GameState.advance_days(n)` 发出 `EventBus.days_advanced(n)`，由 `QuestManager` 统一扣减 `days_left`。归零时按 `ExpireAction` 执行：
  * `FAIL`：写入 `fail_flags` 并标记失败。
  * `EVOLVE`：过期后自动激活 `evolve_to_quest_id`（例如“未及时讨伐 → 演变为村庄遭袭防御战”）。
  * `PERSIST`：无期限委托（`duration_days == 0`），不随天数过期。

### 3.3 轮回与继承隔离（`CycleStateData`）
| 区域 | 字段 | 轮回重置行为 |
| :--- | :--- | :--- |
| **跨轮回继承区（Meta Progression）** | `cycle_number`、`unlocked_endings`、`permanent_flags`、`building_levels`、`hero_bond_levels`、`legacy_tokens`、`carried_item_ids`、`protagonist_job_id`、`talent_points`、`unlocked_talents` | **永不清空**，`cycle_number + 1`，字典执行深拷贝；新轮回 `talent_points + 2` |
| **当前轮回状态区（Cycle Local）** | `current_day`、`gold`、`reputation`、`world_flags`、`roster_runtime`、`quest_states` | **每次轮回重置**，天数归 `1`，清空委托与当周目标记 |

---

## 四、 Godot 4 MVP 目录结构

```text
res://
├── AGENTS.md                       # AI 协作规范、命名约定与 WorkBuddy 门禁约束
├── autoload/                       # 全局单例（只管状态与事件总线，不写具体表现）
│   ├── EventBus.gd                 # days_advanced / battle_ended / cycle_started
│   ├── GameState.gd                # CycleStateData 持有者与天数推进
│   ├── CycleManager.gd             # 轮回结算、重置、继承隔离
│   └── QuestManager.gd             # 委托接取、倒计时监听与演化
├── data/skills/mvp_skills.json     # 技能静态配置源（由脚本批量导成 .tres）
├── scripts/
│   ├── resources/                  # QuestData.gd / CycleStateData.gd / SkillData.gd
│   ├── combat/                     # ATQueue.gd / GridBoard.gd / CombatResolver.gd（纯 RefCounted）
│   └── dungeon/                    # LightSystem.gd / CampResolver.gd
├── scenes/                         # 按“大循环层”隔离：main / town / dungeon / battle / cycle
├── tools/                          # import_skills.gd / test_combat_headless.gd / test_cycle_quest_headless.gd
├── docs/                           # DESIGN_DOC.md / WORKBUDDY_TASK_LEDGER.md
└── run_headless_checks.sh          # 一键无头门禁（位掩码：1=导表, 2=战斗, 4=轮回委托）
```

---

## 五、 MVP 开发里程碑（T-01 ~ T-12）

1. **M0 · 基建与无头门禁（T-01 ~ T-03）**：`AGENTS.md`、Autoload 注册、`SkillData.gd` + 技能导表、`run_headless_checks.sh` 返回 `0`。
2. **M1 · AT 网格战斗内核（T-04 ~ T-06）**：`ATQueue.gd`、`GridBoard.gd`、`CombatResolver.gd` 通过 `test_combat_headless.gd`。
3. **M2 · 轮回与委托状态机（T-07 ~ T-08）**：`QuestData.gd`、`CycleStateData.gd` 及 4 个 Autoload 单例通过 `test_cycle_quest_headless.gd`。
4. **M3 · 单区域探索闭环（T-09 ~ T-10）**：光照与营地逻辑、`DungeonMap.tscn` / `CampView.tscn` 撤退闭环。
5. **M4 · 最小可玩表现层（T-11 ~ T-12）**：`BattleScene.tscn` / `UnitView.tscn`、据点委托板 `TownHub.tscn` / `CycleSummary.tscn`。