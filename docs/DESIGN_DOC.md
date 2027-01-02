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

#### `job_classes` 与 `talent_tree` 字段（数据驱动职业与天赋树，JSON Schema 示例）

`mvp_skills.json` 顶层 `job_classes` 数组（职业模板）与 `talent_tree` 对象（天赋经济、分支列与节点）是职业/天赋的**唯一配置源**；`tools/import_skills.gd` 负责严格校验，`JobTalentSystem`（纯逻辑 `RefCounted`）运行时读取缓存，UI（`JobTalentView`）与战斗选皮均按配置动态生成。

**主角视觉契约（设定 v3，2026-12-31 起，覆盖 v2 皮甲版）**：凯的战斗形象统一为**同一套游侠装束**——土棕色皮质护胸（双扣带，内衬白 Polo 黑领与左胸红徽外露）、深林绿色短斗篷披肩（**兜帽垂在脑后不戴头上**，深色低饱和绿约 #3A5A40，远离 #00FF00 背景绿以防抠图误删）、右肩小箭袋、皮护腕、深炭长裤与及膝皮靴；黑框方眼镜与深棕黑短发始终可见。切换职业**只更换手中的武器**——战士持骑士长剑、法师持青蓝水晶法杖、弓箭手持反曲猎弓。三职业贴图是同一身体的武器变体：`hero_1.png`（游侠装+铁剑）为母版，`hero_1_mage.png` / `hero_1_archer.png` 仅武器与武器驱动的攻击/防御动作不同，身体逐像素一致。当前仓库中的三张旧立绘（重甲/紫袍/绿披风）为旧设定占位，将在新游侠装母版出图后整体替换，替换时文件名与配置均不变。

`job_classes` 单项 schema：

```json
{
  "job_classes": [
    {
      "id": "mage",
      "name": "法师",
      "role": "job_mage",
      "role_label": "法师 · 术式轰炸",
      "skill_ids": ["kai_mage_arc_bolt", "kai_mage_frost_ring", "kai_mage_star_ward"],
      "skill_slot_count": 3,
      "s_craft_id": "kai_mage_celestial_nova_scraft",
      "sprite_sheet": "hero_1_mage.png",
      "max_hp": 36,
      "atk": 15,
      "speed": 12.0,
      "notes": "skill_slot_count 可选（默认 3，范围 1~6）；sprite_sheet 可选（支持 res:// 完整路径、heroes 目录下的文件名或不含扩展名的表名）。省略 sprite_sheet 时按约定取 heroes/hero_1_<id>.png（默认职业取 hero_1.png）。"
    }
  ]
}
```

`talent_tree` schema 示例：

```json
{
  "talent_tree": {
    "root_branch": "root",
    "economy": {
      "initial_points": 2,
      "quest_points": 1,
      "main_quest_extra_points": 1,
      "cycle_points": 2
    },
    "branches": [
      {"id": "root", "title": "通用根基（任意职业生效）", "label": "通用根基", "color": "#4fd8eb", "jobs": []},
      {"id": "warrior", "title": "战士系天赋", "label": "战士系天赋", "color": "#e8c66a", "jobs": ["warrior"]}
    ],
    "nodes": [
      {
        "id": "tal_war_atk",
        "name": "破阵重锋",
        "branch": "warrior",
        "cost": 1,
        "req": "tal_war_hp",
        "job": "warrior",
        "bonus": {"max_hp": 0, "atk": 3, "speed": 0.0, "crit_bonus": 0.0},
        "desc": "战士限定：攻击 +3"
      }
    ]
  }
}
```

字段约定与扩展规则：
- `branches[].jobs`：该分支归属的职业 ID 列表；`jobs: []` 表示全职业通用根基列。分支列在界面中按 `branches` 顺序动态生成（超出宽度自动横向滚动，根节点过多自动换行）。
- `nodes[].branch`：所属分支 ID。若节点引用了一个 `branches` 中未显式列出的分支 ID，或某职业有专属节点却缺少分支列，运行时会自动补出对应分支列，不会丢节点。
- `nodes[].req` / `reqs`：前置支持单个字符串（`"req": "tal_a"`）或多个前置数组（`"req": ["tal_a", "tal_b"]`）。导入校验强制前置引用必须存在且**无环（DAG）**。
- `nodes[].job` / `jobs`：生效职业范围；省略时继承所属分支的 `jobs`，空数组表示全职业生效。`bonus` 支持 `max_hp`（int）、`atk`（int）、`speed`（float）、`crit_bonus`（0~1 float）以及任意自定义数值字段（会汇总进 `entry["talent_bonuses"]` 供后续战斗扩展消费）。
- **新增职业步骤**：① 在 `skills` 中配好新战技与专属 S 技；② 在 `job_classes` 追加一项（按主角视觉契约 v2，新职业贴图只做**新武器变体**：服装与母版一致，仅换武器；设置 `sprite_sheet` 或放置 `hero_1_<id>.png` 到 `assets/battle/heroes/`）；③ 在 `talent_tree.branches` 与 `nodes` 中追加该职业分支与天赋；④ 运行 `godot --headless --path . --script res://tools/import_skills.gd` 导出 `.tres` 并自动校验 schema，无需修改任何 `.gd` 代码。若新职业贴图尚未出图，战斗格会自动回退到默认 `hero_1.png` 而不会空白。
- **新增天赋步骤**：只需在 `talent_tree.nodes` 追加节点并指定 `branch`、`cost`、`req`/`reqs`、`job`（或继承分支）与 `bonus` 即可；洗点与跨轮回继承自动覆盖新节点。

#### `companions` 队伍同伴（当前状态：凯 `hero_1` + 溟月 `hero_2` 双人队）

`companions` 现有 `hero_1`（凯，队伍种子与默认导表项）与 `hero_2`（溟月，海嗣术士，V4-01 接入）。原 `hero_3`（拜恩）、`hero_4`（希尔）及其专属技能、同伴 `.tres` 和立绘文件已移除。凯的三职业（`job_classes`）与天赋树（`talent_tree`）不受影响。当前导表结果为 **16 个技能 `.tres`（凯 9 战技 + 3 职业 S 技 + 溟月 3 战技 + 1 专属 S 技）+ 2 个同伴 `.tres`**。

```json
{
  "companions": [
    {
      "id": "hero_1",
      "name": "凯",
      "role": "vanguard_breaker",
      "role_label": "前排破甲",
      "skill_ids": ["breaker_shield_bash", "piercing_lunge", "iron_wall_counter"],
      "s_craft_id": "dawn_judgment_scraft",
      "max_hp": 44, "cp": 20, "stress": 0, "atk": 13, "speed": 11.0
    },
    {
      "id": "hero_2",
      "name": "溟月",
      "role": "tide_sorceress",
      "role_label": "海嗣术士 · 共鸣控场",
      "skill_ids": ["mingyue_tide_pull", "mingyue_tide_infusion", "mingyue_tide_stasis"],
      "s_craft_id": "mingyue_abyss_confluence_scraft",
      "max_hp": 32, "cp": 20, "stress": 0, "atk": 12, "speed": 12.5
    }
  ]
}
```

**溟月（`hero_2` · 海嗣术士）角色设定**
- **定位**：后排共鸣控场 / 读条施法 / 补给联动（推荐站位 `x = 0~2`）。核心资源绑定**队伍补给（白饭）**，复用 `GameSession.light_system.supplies`、`CampResolver` 与 `session.json` 侧车，不新造独立资源。
- **性格与状态反馈**：补给充足时主动辅助、动作轻快；补给不足（`<= 1`）或 CP 见底 / 强开透支时缩尾示弱认错，战斗日志与飘字「认错…」、状态栏/营地行显示「示弱认错」。
- **武器「潮汐汤勺杖」**：与身高相仿的修长银制法杖——**远看**像嵌着深海蓝宝石的精致长法杖，**近看**杖头是一把带鲸鱼浮雕与微光水珠的**大号银制饭勺 / 长柄汤勺**（深圆银勺碗 + 深海蓝宝石颈饰 + 藏青缠带握把 + 细白丝带），呼应「白饭 = 队伍补给」与女仆围裙。补给充足时勺碗里泛饱满的蓝色潮汐微光；补给见底 / 示弱认错时双手死死抱住空勺子缩成一团。战斗动作（表现层，纯视觉设定，不影响数值与核心公式）：施法 `cast` 为向前一舀甩出水波（溯流牵引）→ 高举汤勺搅出漩涡（渊沫滞留读条），受击 / 防御 `hurt`/`defense` 把汤勺横挡胸前发抖，倒地时汤勺杖平躺身侧（见 `docs` 外工作区 `MINGYUE_NANOBANANA_PROMPTS.md`）。
- **天赋「潮汐共鸣池」**（`scripts/town/TideResonanceSystem.gd`，纯逻辑 `RefCounted`，不改 `scripts/combat/` 任何核心数学）：
  - 补给充足（`>= 3`）时，溟月施法 / 调律行动后行动条微幅加速：`+6 AT`；羁绊 Lv.3 解锁「共鸣残响」后为 `+8 AT`。
  - 溟月在队且补给充足时，营地扎营降压收益 `+4`（`camp_bonuses_for` 叠加到 `CampResolver.resolve_rest` 的 `bonuses`）。
  - 补给见底（施法后余粮 `<= 1`）或强开透支时，溟月进入 `2` 回合**示弱认错态**：自身承受伤害 `+25%`（`amplify_weak_damage` 在表现层对 `CombatResolver` 事件后处理，必要时补 `downed`，不重复核心 `downed`）；状态栏/营地展示，回合重置 `tick_weak_round`，营地休整或撤离/暂离结算清除。
  - 主动取消读条（读条被 `>= 2` 格位移/眩晕打断）或撤离止损时返还部分 CP 消耗：读条被断返还 `50%`（`INTERRUPT_CP_REFUND_RATIO`），撤离 / 暂离止损一次性返还 `30%`（`RETREAT_CP_REFUND_RATIO`）。
- **轮回边界**：补给 / HP / CP / 压力 / 临时虚弱与认错态（`tide_weak_rounds`、`tide_apology_state`）属 **Cycle Local**，进入新轮回由 `CycleSummary` 调 `TideResonanceSystem.reset_cycle_local(session.roster)` 清空（战斗侧车快照同样持久化并在 `apply_session_snapshot` 恢复）；`hero_bond_levels["hero_2"]` 属 **Meta**，跨轮回保留，解锁认错台词（Lv.3「共鸣残响」新增 2 条）与被动加成，营地休整 `register_camp_bond` 每次 `+1`（上限 Lv.5）。
- **技能配置（`supplies_cost` / `supply_style` / `supply_fallback` / `ally_stress_relief` 为 V4-01 新增技能字段）**：

| 技能 | 类型 | CP | 补给 | 规则 | 要点 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 溯流牵引 `mingyue_tide_pull` | 战技 | 20 | 0 | `strict` | 直线 2 格，拉近 2 格 + 延迟 20 AT，2 格位移打断读条；`cp_gain_on_hit: 5` |
| 群潮灌注 `mingyue_tide_infusion` | 战技 | 25 | 1 | `optional` | 菱形 r1 友方（`ally_only` + `friendly_fire`）：降压 14、加速 +18 AT、+12% 速度 1 回合；补给不足自动降格为 `supply_fallback`：15 CP、降压 6、+8 AT、无速度 Buff、耗粮 0 |
| 渊沫滞留 `mingyue_tide_stasis` | 战技 | 30 | 1 | `strict` | 菱形 r1 读条（20 AT）压制：延迟 35 AT + 叠压 8；补给归零禁止施放，读条被断触发认错并返还 CP |
| 归墟合流·S `mingyue_abyss_confluence_scraft` | S 技 | 100 | 2 | `overdraft` | 菱形 r2 大范围共鸣（2.2 倍）、延迟 35 AT、插队释放、过载 12；`ally_stress_relief: 8` 全队稳压；缺粮仍可强开（耗尽余粮并进入示弱认错态） |

- **补给字段语义**：`supplies_cost` 为施放消耗的队伍补给数；`supply_style` 为 `strict`（不足禁止）/ `optional`（不足时按 `supply_fallback` 内的标量覆盖项降格，`supplies_cost` 归 0）/ `overdraft`（不足时仍可强开，扣除余粮并标记透支）；`ally_stress_relief` 为结算后对全体存活友方的固定降压。技能校验 / 降格 / 透支 / 认错飘字全部位于 `TideResonanceSystem` 与 `BattleScene` / `CampView` 表现调律层，`SkillData.to_spec()` 与 `tools/import_skills.gd` 负责导出与 schema 校验。
- **角色档案与字段契约（`docs/CHARACTER_MINGYUE.md`）**：溟月武器「潮汐汤勺杖」的元数据（`companions[].weapon` → `CompanionData.weapon`，可选键 `id` / `name` / `category` / `glow_min_supplies` / `apology_sheet`，不进入 roster/存档/战斗数学）与 `supplies_cost`（`0..2`）/ `supply_style`（`strict` / `optional` / `overdraft`）/ `supply_fallback`（白名单 `cp_cost` / `stress_delta` / `delay_at` / `haste_speed_pct` / `haste_rounds` / `supplies_cost`，`supplies_cost` 必为 `0`，仅 `optional` 可定义）/ `ally_stress_relief`（`>= 0`）的字段约定、校验规则与示例统一维护在该档案；`tools/import_skills.gd` 按同一白名单校验（`SUPPLY_MAX_COST=2`、`SUPPLY_FALLBACK_KEYS`、`WEAPON_KEYS`），不改 `scripts/combat/` 核心数学。
- **美术接入**：`assets/battle/heroes/hero_2.png` 为 `256×320` RGBA 帧表（`64×64` 单格、`4 列×5 行`、脚底锚点 `(32,54)`），**正式 5 行动作帧（含潮汐汤勺杖）已接入**：由 `MINGYUE_NANOBANANA_PROMPTS.md` 出图（纯绿幕 `#00FF00`）后经绿幕软抠图 + 缩放管线导出（站立高约 46px）——待机行左手提裙右手立持汤勺杖、小跑行提勺、施法行「前舀甩水波 → 高举汤勺搅漩涡」、防御行「汤勺横挡胸前 + 潮汐护膜」、受击/倒地行「抱勺站立受击 → 失衡 → 与汤勺杖一同水平平躺」；`PixelUnitSprite.sheet_path_for(&"hero_2")` 自动选择该表；「慌张认错」变体 `assets/battle/heroes/hero_2_apology.png` 已于 V4-14 入库并接入 `PixelUnitSprite.apology_mode`（缩身下蹲 + 泪痕 + 汗滴 + 羞红轮廓，脚底锚点保持 y=54），由 `UnitView` 在 `tide_apology_state` 或 `tide_weak_rounds > 0` 时切换。
- **战斗动态编队**：`BattleScene` 不再写死 `hero_1~hero_4` 上场，而是按 `session.roster` 实际成员动态摆位并注册 AT 队列（V4-03P 起站位由 `PartyFormation` 按职介/生命排前排后排，溟月在后排）（1 人单人队与凯 + 溟月双人队均可正常探索、扎营、战斗、转职与存读档；未来追加任意数量新同伴也会自动上场）。`GameSession._init_roster()` 直接加载 `data/skills/companions/` 下所有同伴 `.tres`（始终将 `hero_1` 排在首位），不再校验固定 4 人数量。
- **以后逐个加回新角色的步骤**：① 为新角色起一个不冲突的同伴 ID（如 `hero_3`，主角始终占 `hero_1`），在 `skills` 中配 3 个新战技 + 1 个专属 S 技（不同同伴间战技/S 技不重复，S 技需 `cp_cost=100`、`allow_interrupt_queue=true`、`overload_stress>0`）；② 在 `companions` 追加一项（含 `skill_ids`/`s_craft_id`/`max_hp`/`atk`/`speed` 等）；③ 将新角色的 256×320 透明立绘放到 `assets/battle/heroes/<同伴id>.png`（如 `hero_3.png`，运行时自动按 ID 选表）；④ 运行 `tools/import_skills.gd` 重新导出 `.tres`。无需改动 `BattleScene` 等战斗代码。
- **自动清理孤儿 `.tres`**：`import_skills.gd` 在全部 schema 校验通过后，会对比本次导出的技能 ID 与同伴 ID 列表，自动删除 `data/skills/` 与 `data/skills/companions/` 下已不再出现在 JSON 中的残留 `.tres`（校验失败时不会删除任何文件），因此从 JSON 删除角色后重跑导表即可彻底清干净资源。

主角职业与天赋持久化在 `CycleStateData` 跨轮回继承区（Meta）：`protagonist_job_id`（默认 `&"warrior"`）、`talent_points`（默认 `2`，新档初始值由 `economy.initial_points` 配置约束）、`unlocked_talents`（`Array[StringName]`）；HP/CP/压力仍存 `.session.json` 侧车快照。天赋树规则由纯逻辑 `scripts/town/JobTalentSystem.gd`（`RefCounted`）计算，不改 `CombatResolver` 核心公式；暴击天赋通过 `BattleScene._env_for_attacker` 只对 `hero_1` 生效。

### 2.5 敌人遭遇配置表（V4-02，`data/encounters/encounters.json`）

普通遭遇（敌人 + 地形）不再写死在 `BattleScene._setup_normal_encounter()`，改由 `data/encounters/encounters.json` 驱动，纯逻辑校验/归一化位于 `scripts/combat/EncounterTable.gd`（`RefCounted`，不改核心战斗数学）：

- **Schema**：顶层 `version`（当前 `1`）、`default_id`、`archetypes`（说明用）、`party_scaling[]`（V4-03 人数缩放档，见 2.6）、`encounters[]`。每个遭遇含 `id`（小写字母/数字/下划线）、`name`（战斗横幅标题）、`kind: "normal"`、`biome`、`description`、`terrain[]`（`{cell:[x,y], type}`，`type` ∈ `normal` / `wall` / `cover` / `hazard_fire` / `hazard_spike`，覆盖 7×3 网格，重复 cell 报错）、`units[]`（`id` / `name` / `archetype` / `hp` / `max_hp` / `atk` / `speed` / `cell`）。
- **兵种标签 `archetype`**：`shield`（前排盾，高生命低速居前）、`ranged`（远程，低生命高攻速居后）、`caster`（读条怪，低速高攻站桩）、`skirmisher`（游击）、`bruiser`（重击）。当前标签 + 属性/站位画像决定遭遇差异，AI 行为暂沿用统一普攻，后续在平衡批次扩展。`EncounterTable.normalize` 会把 `archetype_label`（前排盾/远程/读条怪/游击/重击）写进敌人 `unit_states`。
- **校验规则（`EncounterTable.validate`）**：至少 `3` 组遭遇且地形布局签名两两不同；敌人总数 `3~5`；敌方部署 `cell.x >= 3`（不占玩家左侧摆位）；敌方不可站在墙体格；同遭遇内单位 id / cell 唯一；单位 id 不得以 `hero_` / `boss_` 开头；`hp/max_hp > 0`、`atk >= 0`、`speed > 0`；全表必须覆盖 `shield` / `ranged` / `caster` 三种兵种；`default_id` 必须指向已存在遭遇；V4-03 起 `party_scaling` 必填且必须含 `party_size=2` 基准档，4 个倍率落在 `0.3~2.5`，`boss_add_count` 落在 `0~3`，`party_size` 取 `1~8` 且不重复。
- **内置遭遇**：`goblin_patrol`（**默认回归基准**，与旧硬编码完全一致：3 只哥布林 24/30/42 HP、掩体 (3,0)、尖刺 (4,2)、墙 (6,0)）；`shield_outpost`（哨所·盾卫阵：双盾卫 + 投石手，掩体 (4,0)/(4,1)、墙 (6,1)、尖刺 (3,2)）；`crag_skirmishers`（崖径游击：双投石手 + 斥候，尖刺 (3,0)/(3,2)、掩体 (2,1)、燃烧 (4,1)）；`abyss_cult`（深渊读经队：盾卫 + 双咒术师读条怪，掩体 (4,1)、燃烧 (5,1)、墙 (6,2)）。
- **路由**：`session.pending_encounter_id`（`GameSession`，写入 `session.json` 侧车并随新轮回 / 撤退清空）为选中的普通遭遇 id，空值或未知 id 回退到 `default_id` 基准。`DungeonMap` 按节点 `encounter_id` 字段设置（当前路线的「哨所·守卫」节点指向 `shield_outpost`，首战节点保持基准），营地暗光伏击指向 `crag_skirmishers`；`BattleScene.encounter_id` 暴露当前加载的遭遇，横幅显示 `name`。Boss 战不走遭遇表，仍使用 `BossPhaseController` 定义，但地形沿用默认基准遭遇（保持既有行为）。V4-03 起普通遭遇与 Boss 均在入场时按 `session.roster.size()` 套用 `party_scaling` 档位（2 人档 ×1.0 为中性基准，见 2.6）。
- **数据损坏兜底**：JSON 缺失 / 非法或 `default_id` 找不到时，`EncounterTable` 回退到内嵌的 `FALLBACK_ENCOUNTER`（即旧硬编码基准），确保战斗不会空场开打；无头测试覆盖所有非法 schema 拒绝路径。

### 2.6 队伍人数缩放与 Boss 曲线复核（V4-03）

V4-03 用真实战斗公式模拟器 `tools/balance_sim.gd`（直接复用 `GridBoard` / `ATQueue` / `CombatResolver` / `EncounterTable` / `BossPhaseController` / `TideResonanceSystem` / `CampResolver` / `LightSystem` / `JobTalentSystem`，固定种子 + 启发式贪心策略，**不入门禁**）复核了 1 人凯与 2 人队（凯 + 溟月）在 4 组普通遭遇与 `boss_abyss_warden` 上的表现。旧数值（Boss 180 HP / 14 ATK、随从 26 HP / 8 ATK、P2×1.1 / P3×1.25 / 反制×1.3）在模拟下是**死局**：1 人凯三职业连普通战都打不过（0%），2 人队普通战满血虽胜但每场消耗约 40~58% 队伍血量，且满血进 Boss 仍 0% 胜率。

- **`party_scaling`（`data/encounters/encounters.json` 顶层数组）**：按队伍人数选档。每档字段：`party_size`、`enemy_hp_mult`、`enemy_atk_mult`（普通遭遇 HP / ATK 倍率）、`boss_hp_mult`、`boss_atk_mult`（Boss 与随从 HP / ATK 倍率）、`boss_add_count`（Boss 随从数量，0~3）。倍率范围 `0.3~2.5`，必须定义 `party_size=2` 基准档；`EncounterTable.scaling_for(n)` 选取顺序为「精确档 → 不超过 n 的最大档 → 最小档」。
- **两档配置**：`party_size=2` = **中性基准**（全部 ×1.0，`boss_add_count=2`，普通遭遇与 V4-02 基准逐项一致，不改写既有回归断言）；`party_size=1` = 单人容错档（`enemy_hp_mult 0.60`、`enemy_atk_mult 0.60`、`boss_hp_mult 0.70`、`boss_atk_mult 0.60`、`boss_add_count=1`）。3 人及以上暂沿用 2 人基准（不做无上限的敌方强化）。
- **缩放 API（`EncounterTable`）**：`party_scaling_table()`（归一化 + 缺失回退中性档）、`scaling_for(party_size)`（返回副本）、`apply_scaling_to_units(units, party_size)`（`hp/max_hp` 与 `atk` 乘系数后 `roundi` 并 `maxi(1, …)`，不修改源数组）、`apply_scaling_to_boss(boss_def, adds, party_size)`（返回 `{boss, adds, scaling}`，随从按 `boss_add_count` 截断）。
- **布置接入**：`BattleScene._setup_normal_encounter()` 与 `_setup_boss_encounter()` 在写入 `unit_states` 前按 `session.roster.size()` 套档。单人档 Boss 战 = 凯 + 70 HP / 5 ATK Boss + 1 只 10 HP / 3 ATK 随从（3 单位）；双人档 = 凯 + 溟月 + 100 HP / 8 ATK Boss + 2 只 14 HP / 5 ATK 随从（5 单位）。

Boss 曲线调整（`scripts/combat/BossPhaseController.gd`；下表为 2 人队基准值，单人档再乘上表 `boss_*` 倍率）：

| 项 | V4-02 旧值 | V4-03 新值 | 说明 |
| :--- | :--- | :--- | :--- |
| Boss HP | 180 | **100** | 双人队约 4~5 回合击杀，契合 AT 队列节奏 |
| Boss ATK | 14 | **8** | 普攻 8 点，76 总 HP 的双人队可承受数轮 |
| 随从 HP / ATK（×2） | 26 / 8 | **14 / 5** | 单体普攻可一击清场，避免随从磨血拖垮溟月 |
| P2 攻击倍率 | 1.1 | **1.08** | 普攻 8 → 9（`round`） |
| P3 攻击倍率 | 1.25 | **1.18** | 普攻 8 → 9 |
| 反制伤害比 | 1.3 | **1.2** | 与阶段倍率相乘即反制倍率 |
| 阶段阈值 | 60% / 30% | 不变 | 100 HP 下 P2 ≤ 60 HP、P3 ≤ 30 HP |

- **P2 / P3 反制伤害容错**（按 `CombatResolver` 的真实取整 `round(atk × 倍率)`）：
  - 2 人基准（Boss ATK 8）：P2 反制 `8×1.08×1.2 = 10`，P3 反制 / 十字震荡 `8×1.18×1.2 = 11`。相对溟月 32 HP 占 34%，不会一击倒地（旧值 `14×1.25×1.3 = 23`，占 72%，一次反制即濒死）。
  - 单人档（Boss ATK 5）：P2 反制 `5×1.08×1.2 = 6`，P3 反制 `5×1.18×1.2 = 7`，相对最脆法师 36 HP 为 19%（≤20%）；P3 入场强制插队反制不再致命。
- **平衡证据**（模拟器，每格 `runs=40~60`；玩家开局即有 2 点天赋点，`talent_tree.economy.initial_points = 2`）：
  - **单场矩阵（满血开打、无天赋、40 种子）**：1 人凯三职业 × 4 组普通遭遇 + Boss、2 人队三职业 × 5 场全部 **100% 胜率**。剩余血量：单人普通战 15~72%（弓手对哥布林遭遇 15%、深渊读经队 18% 属高难但稳定），单人 Boss 23~30%；双人普通战 42~64%，双人 Boss 24~36%。没有任何一场 >85% 剩余，不存在无脑碾压。
  - **初始 2 天赋点**：通用 `tal_root_hp + tal_root_atk` 或职业分支（战士 `tal_war_hp + tal_war_atk` = +12 HP / +3 ATK、法师 `tal_mag_atk + tal_mag_spd`、弓手 `tal_arc_crit + tal_arc_spd`）下矩阵仍全部 100%，剩余血量 32~83%。
  - **残血容错（Boss、无天赋）**：双人 75% HP 入场 98~100%（余 11~12%）；65% 入场 95% / 100% / 0%（弓手对 Boss 极脆）；55% 入场仅 23~25%（战/法）。单人残血入场明显吃亏（战士 75% / 65% 仅 13%，法师 75% 100% / 65% 3%，弓手 75% 100% / 65% 25%）。
  - **整轮通关（走廊 → 营地休整 25% → 哨所 → 密室 → Boss，60 种子）**：无天赋 1 人 0~3%、双人 3~10%（自限挑战）；带 2 个初始通用天赋 1 人三职业 **100%**（余 15~29%）、双人法师 98% / 弓手 22% / 战士 2%；带 2 个职业分支天赋（`runs=40`）6 种编成 **95~100%**（双人战士 +3 ATK 跨过整数伤害阈值后由 2% → 100%，余 6%；双人法师/弓手余 12~13%，但补给耗尽且触发 3 次左右溟月认错态）。
- **遗留风险（V4-03 记录；溟月站位/保护与整数阈值已在 2.7 的 V4-03P 补丁处理）**：
  1. **战斗无中途回复 + 阵亡雪球（V4-08 已以战前恢复点 + 道具收尾）**：营地仅一次（哨所之前）且固定回复 25% 最大 HP，据点休整不回 HP，阵亡队员仅能靠营地回到 25% HP（0 HP → 8 HP）。2.7 已消除「溟月被集火」与「阵亡角色占位」两条放大因素；2.12（V4-08）在每条路线 Boss 前落地一次性恢复点（30% 最大 HP、含复活、-20 压力、0 补给/天数）与密室补给药/降压香，30 种子模拟证实六种编成配合补给药后整轮 100% 胜率。
  2. **整数伤害阈值敏感（已在 2.7 处理）**：`roundi` 取整曾使倍率在阈值附近出现断崖（如 0.58 / 0.64 时单人弓手对崖径游击从 100% 跌到 8%）；V4-03 取 `0.60` 为稳定点，V4-03P 改为 `CombatResolver.roll_damage` 小数进位后倍率差异按累计伤害连续生效，不再依赖整数稳定点。
  3. **战斗情报栏残留行（V4-03 已修）**：`BattleScene._refresh_dashboard()` 原先不会清理上一场战斗遗留的情报行（走廊敌人 `enemy_1..3` 在 Boss 战仍显示）。V4-03 顺手修复：按当前 `unit_states` 清理过期行并按参战顺序（我方在前、敌方按 HP 降序）重排。

### 2.7 编队保护、阵亡离场与伤害进位（V4-03P 补丁：V4-03 遗留 #2 / #3 收尾）

**#2 溟月站位与队友保护**
- **编队纯逻辑 `scripts/combat/PartyFormation.gd`**（`RefCounted`，无战斗数学）：`BACKLINE_ROLES = [tide_sorceress, caster, support, healer, ranged]`，`is_backline(hero)`（显式 `formation_row: "back" / "front"` 可覆盖角色）；`placement_order(roster)` 先排前线（`max_hp` 高者优先、原顺序破平）再排后排；`assign_cells(roster)` 单人队沿用 `(1,0)`（保持 V4-03 单人证据与弓手直线几何），2 人及以上 前排 `(1,1)→(1,0)→(1,2)`、后排 `(0,1)→(0,0)→(0,2)`、溢出 x=2 列，互不重复；最终仍由 `GridBoard.place_unit` 校验地形并在被挡时回退扫描 x<3。双人队 = 凯 `(1,1)` 前排 + 溟月 `(0,1)` 后排。
- **敌方目标规则 `PartyFormation.pick_enemy_target(origin, player_cells, unit_states)`**（`BattleScene._enemy_turn` 与 `balance_sim` 共用）：只选存活玩家（`hp > 0`）；曼哈顿最近；同距离优先 `max_hp` 更高者（前排承伤位）。四组遭遇中每个敌人到凯的距离严格小于到溟月（测试逐遭遇断言），因此凯存活时溟月不承受任何单体攻击；`_enemy_turn` 在无存活目标时判负（此前误判为胜利）。
- **阵亡角色不再占位**：`BattleScene.reset_battle` 摆位跳过 `hp <= 0` 的主角/同伴（不 `place_unit`、不注册 AT，仍保留在 `unit_states` 供情报栏显示 0 HP），避免上一场倒地的角色在下一场以尸体占住最近格、让敌方单体攻击全部打空（模拟器同步修复；这是本轮查到的真实漏洞）。`_sync_roster_from_battle` 照常回写 HP，营地/新轮回可复活。
- **溟月天赋「潮汐共鸣池」补强**：`TideResonanceSystem.camp_bonuses_for` 在溟月在队且补给充足（≥3）时除 `camp_stress_bonus +4` 外新增 `camp_heal_bonus +0.15`（`CAMP_HEAL_BONUS`）：营地休整回复 25%→40% 最大 HP，与疗养院设施加成叠加；补给不足或无溟月时不生效。`CampResolver.HEAL_RATIO` 核心常量不动。

**#3 整数伤害阈值：小数进位**
- `CombatResolver.roll_damage(target, raw)`（V4-03P）：对每个目标在战斗局部 `unit_states` 字典累积 `dmg_carry`，`dmg = floor(raw + carry + 0.5)`，回写 `carry = raw + carry - dmg`。首击与旧 `int(round(raw))` 完全一致；N 击总伤害 = `round(sum(raw))`，小数不再每击被抹平。旧 P2×1.08 与 P3×1.18 普通一击都取整为 9（10 击 90 vs 90）；现 10 击分别为 86（8/9 交替）与 94，倍率差异完整保留，调参不再出现「改 0.02 胜率断崖」。
- 仅主命中走进位；碰撞（`COLLISION_DAMAGE_RATIO`）与地形（火 0.25 / 尖刺 0.2）维持原取整。`dmg_carry` 不写存档/不回落 roster，每场 `reset_battle` 重新生成 `unit_states` 即清零。`TideResonanceSystem.amplify_weak_damage` 仍在事件层后处理。

**门禁**
- `test_v403_balance_headless.gd` 152→**209** 断言：新增 `_test_party_formation`（职介分类/显式覆盖/三人队/单人保留 (1,0)/逆序输入/四遭遇距离严格更近/目标选择 tie-break 与阵亡跳过）、`_test_damage_carry`（首击、10 击 8.64/9.44 总额 86/94 与 +8 差、零伤、目标隔离、真实 resolver 10 连击）、`_test_v404_formation_and_resilience`（实机 BattleScene 站位、`_enemy_turn` 只打凯、营地 +15%、阵亡角色离场与 AT 不入队）。
- 同步：`test_p2_companions` 营地叠加期望 0.1→0.25 并补 3 条潮汐营地回血断言（533→537）、F5/F7 目标格改为动态取溟月格；`test_o04_design` 营地界面 30%→45% 与朝向格动态；`test_o01_visual` 英雄格/闪白目标动态。

**复核证据（`tools/balance_sim.gd`，已镜像编队/目标规则/阵亡离场并修正尸体偏差）**
- 满血矩阵（40 种子，无天赋）：1 人三职业 × 4 普通遭遇 + Boss、2 人三职业 × 5 场仍 **30/30 全部 100% 胜率**；余血 单人普通 15~72% / 单人 Boss 23~30% / 双人普通 45~74% / 双人 Boss 36~46%；带 2 点通用天赋全部 100%，余血 42~78%，无碾压。
- 整轮 `mode=run`（60 种子，无天赋 / 2 通用天赋；40 种子，2 职业分支天赋）：
  - 无天赋：单人 0~10%；双人 战士 98% / 法师 0% / 弓手 0%。
  - 通用天赋：单人三职业 100%；双人 战士 97% / 法师 85% / 弓手 0%。
  - 职业分支天赋：单人三职业 100%；双人 战士 100% / 法师 33% / 弓手 0%。
  - 双人弓手整轮仍偏弱：根因已不是溟月被集火（溟月不再挨单体攻击且通常存活到 Boss），而是凯（弓手 46 HP）在「单营地（哨所之前）→ 哨所 → 密室 → Boss」路线中带约 40% HP 进 Boss；单独测试 `hp_start >= 0.60` 时双人弓手 Boss 胜率 100%。这属于 2.6 风险 #1（无中途回复 / Boss 前无恢复点，已在 2.12 / V4-08 以战前恢复点与道具处理）；模拟器贪心 AI 在临近阈值时也会放大波动。
- 实机截图：`downloads/v403p_duo_formation.png`（溟月 (0,1) 后排、凯 (1,1) 前排）、`downloads/v403p_down_hero_off_board.png`（凯 0 HP 离场仅情报栏显示 0/44，溟月照常在 (0,1)）。

### 2.8 敌方正式立绘与帧表管线（V4-04）

- **资产**：`assets/battle/enemies/goblin.png`（哥布林兵）与 `assets/battle/enemies/boss_warden.png`（终末守望者 Boss 与随从共用）由占位像素表替换为正式像素立绘帧表：4 列 × 5 行 64×64（整表 256×320 RGBA），Nearest / 无 mipmap / 无损导入（`.import` 维持 `compress/mode=0`、`mipmaps/generate=false`，项目默认纹理过滤为 0=Nearest）。`.import` UID 未变，`PixelUnitSprite` 映射无需改：`enemy_*` → `goblin.png`、`boss_*` → `boss_warden.png`。
- **帧序**：row0 idle、row1 run、row2 attack/cast、row3 defense、row4 hurt（前 2 帧站立）/ hurt-death（第 3 帧水平平躺），与凯/溟月共用 `PixelUnitSprite.STATE_PROFILES`。哥布林站立高 40px（矮于英雄 46px）、Boss 站立高 46px；脚底锚点 `(32, 54)`；每帧不触格边（测试逐帧断言 `max_y=54±1`、水平中心 `32±3`）。
- **管线（工作区外 `process_enemy_sheet.py`，与此前 `process_mingyue_sheet.py` 同源）**：输入 ImageGen 产出的 4×5 纯绿幕 `#00FF00` 帧表（`generated-images/v404/*.png`，提示词沿用 Nano Banana 的 4×5 帧序规范）→ 边界泛洪 + 软 alpha + 颜色反解抠绿 → 全像素去绿边（G ≤ max(R,B)+12，半透明边缘严格 clamp）→ 每格投影过滤孤立角点噪点求 bbox → 以 row0 站立高度中位数为统一缩放比例（目标 40/46px，单帧宽度超过 62px 时该帧等比收窄）→ premultiplied LANCZOS 缩放 → 贴入 64×64 单格（x 居中 32、脚底 y=54），缩放后再次 clamp 去绿。结果：不透明像素中 `g - max(r,b) > 0.16` 的绿边像素 **0**（处理前哥布林 38 / Boss 53，最大超量 149/175）。
- **实机截图**：`downloads/v404_goblin_patrol.png`（默认遭遇 3 哥布林）、`downloads/v404_shield_outpost.png`、`downloads/v404_goblin_solo.png`、`downloads/v404_boss_duo.png`（Boss 100 HP + 2 随从 14 HP）、`downloads/v404_boss_solo.png`（Boss 70 HP + 1 随从 10 HP）；放大检查无绿边、无切边。
- **门禁**：新增 `tools/test_v404_art_headless.gd`（**250 断言**）：表尺寸/透明度/零绿边、20 帧非空/不触格边/中心与脚底锚点、row4 末帧平躺判定、`.import` 无 mipmap/无损/过滤 Nearest、`PixelUnitSprite` 映射与实机 BattleScene 三敌及 Boss/随从纹理路径。接入 `run_headless_checks.sh` 第 16 步（bit `32768`）。顺手修 `test_t20_content_headless.gd` 一处偶发：对局前固定 `battle._rng.seed = 424242`（光照 bright 的 5% 暴击可能把 S 技打进 P3 带，导致 3 条断言偶发失败）。
- **遗留**：`shield/ranged/caster/skirmisher/bruiser` 兵种仍共用 `enemy_*` 一张哥布林表与 `boss_*` 一张 Boss 表；若要按兵种区分贴图，可在 `PixelUnitSprite.sheet_path_for` 前按 `unit_states` 的 `archetype`（V4-02 数据已带）映射并参数化重导。

### 2.9 基础音频系统（V4-05）

- **资产**：`assets/audio/` 新增 16 个确定性程序化合成的 8-bit 风格 WAV（22050 Hz / 16-bit / 单声道 PCM，共 1.6 MB；生成脚本为工作区外 `generate_v405_audio.py`）。12 个 SFX：`ui_click`、`ui_confirm`、`hit_light`、`hit_heavy`、`crit`、`interrupt`、`s_craft`、`downed`、`haste`、`status`、`victory`、`defeat`；4 个 8.0 秒无缝循环 BGM：`bgm_town`、`bgm_dungeon`、`bgm_battle`、`bgm_boss`。Godot 导入生成 `.import`（`AudioStreamWAV`），BGM 在运行时 `duplicate()` 后设 `loop_mode = LOOP_FORWARD`。V4-51：城镇 BGM `bgm_town` 换为全长 MP3（`bgm_town.mp3`，162.5 秒，导入为 `AudioStreamMP3`，运行时 `duplicate()` 后设 `loop = true`；原 8 秒 WAV 已移除）；`_load_stream` 对每个 id 依次探测 `.wav` / `.mp3`，其余 3 首循环 BGM 仍为 WAV。
- **纯表现层 autoload**：`autoload/AudioManager.gd` 注册于 `project.godot [autoload]`，只消费 EventBus 事件，不读写 `scripts/combat/` 战斗状态或存档（仅 `user://audio_settings.cfg` 存本机静音/音量）。6 个 `AudioStreamPlayer` 组成 SFX 池轮转复用，1 个 BGM player 切曲；同曲重复请求为 no-op；音量按 `20·log10(v)` 转 dB。
- **无头安全**：`DisplayServer.get_name() == "headless"` 时不创建任何 `AudioStreamPlayer`、不调用音频播放，仅维护 `_triggered` / `_last_sfx` / `_current_bgm` 逻辑计数，供门禁确定性验证事件路由。
- **映射**：`damage` 按 `crit` → `crit`、伤害 ≥16 → `hit_heavy`、否则 `hit_light`；`cast_interrupted` → `interrupt`（对应 INTERRUPT!）、`downed` → `downed`、`displaced`/`delay_*`/`stress_break` → `status`、`haste_*` → `haste`。`BattleScene._begin_turn()` 在 `turn_type == "s_craft"` 时播 `s_craft`（S 技插队），`_on_skill_selected()` 播 `ui_click`。`EventBus.battle_ended` → `victory`/`defeat` 并切回 `bgm_dungeon`；`cycle_started` → `ui_confirm` + `bgm_town`。`MainController.show_screen()` 播 `ui_click` 并按屏幕选 BGM：`town/job/cycle` → `bgm_town`、`dungeon/camp` → `bgm_dungeon`、`battle` → `bgm_battle`（`pending_boss_id` 非空时为 `bgm_boss`）。
- **静音开关**：`MainController._build_mute_button()` 在右上角（y=50..78，不遮挡顶栏立绘或委托按钮）创建常驻 `MuteButton`（「音效: 开 / 关」），点击调用 `AudioManager.toggle_mute()` 并同步文本；静音时停止全部 player 并拒绝新 SFX，解除静音后恢复当前 BGM；静音与 SFX/BGM 音量持久化到 `user://audio_settings.cfg`（ConfigFile）。
- **门禁与验证**：新增 `tools/test_v405_audio_headless.gd`（**178 断言**）接入第 17 步（bit `65536`）：WAV 头/导入/资源路径/8 秒循环/事件与屏幕映射/EventBus 路由/静音与音量持久化/MuteButton 与 live BGM。实机 `--path` 运行首次暴露 `_load_stream` 漏 `sfx_` 前缀导致 `Resource file not found`（headless 因跳过播放未捕获），已修正并补入资源解析断言；实机日志零资源错误、6 个 SFX player + BGM player 正常播放。截图 `downloads/v405_town_audio_toggle.png`、`v405_boss_bgm.png`。17 步门禁全绿（2509 断言，`combined_exit_code=0`）。
- **遗留**：音效为程序化芯片音，后续可替换为采样音源；本机无 WASAPI 输出设备时引擎会打印输出设备初始化错误（宿主环境限制，不影响无头门禁与有音频设备的机器）。
- **V4-10（O-08c）音源升级**：为收束「程序化芯片音」遗留，生成脚本改为乐器化合成（拨弦 / 模态 / 弦乐群 / 簧片 / 管风琴 / 滤波噪声鼓组 / 卷积混响，见 2.14），覆盖同名 16 个 WAV；采样率 / 位深 / 声道、SFX 时长上限 1.2 s 与 BGM 8.000 s 循环契约不变，`test_v405_audio` 178 断言保持全过。

### 2.10 营火对话动态化与轻量事件演出（V4-06）

- **纯逻辑对话层**：`scripts/dungeon/CampResolver.gd`（`RefCounted`）保留 `HEAL_RATIO` / `STRESS_RELIEF` / `resolve_rest()` 核心契约与 `rng` 注入，新增按队伍人数切换的对话视角与台词池：
  - `dialogue_mode(roster)`：`<=1` → `solo`（单人独白，凯自省）、`==2` → `duo`（双人互动，凯与溟月分工/节拍）、`>=3` → `squad`（小队闲谈）；`dialogue_mode_label()` 输出中文视角标签，`dialogue_pool()` 供 `resolve_rest()` 按注入 `rng` 确定性抽句（`SOLO_DIALOGUES` / `DUO_DIALOGUES` / `SQUAD_DIALOGUES` 各 3 条，保留旧 `DIALOGUES` 兜底）。
  - `role_lines(roster, supplies_left)`：按角色与休整后补给生成附加台词（溟月 ≥3 充足「共鸣频道已经对齐啦～」、≤1 低补给「对不起，白饭不够，潮汐要散掉啦……」、2 中性新句；单人凯高/低补给各一句；无溟月多人队通用同伴句），并作为 `resolve_rest()` 返回的 `role_lines` 与 `dialogue_mode` 一起输出（失败时 `dialogue_mode=&"none"`、`role_lines=[]`）。
  - `context_hint(context)`：纯函数按 `boss_pending > evolved_title > completed_title > urgent_title > calm` 优先级返回 5 类简短形势提示（`HINT_BOSS` / `HINT_EVOLVED` / `HINT_COMPLETED` / `HINT_URGENT` / `HINT_CALM`），不读写全局状态。
- **营火界面**：`scripts/ui/CampView.gd` 新增「对话视角」标签（`_mode_label`）与「火光形势」区（`_hint_label`）；`_camp_context()` 从 `session.event_log` 倒序提取最近的「危机演化：」/「委托完成：」标题，并从 `CycleStateData.quest_states` 取最紧的 active 倒计时，连同 `session.pending_boss_id` 组成上下文交给 `CampResolver.context_hint()`。`_on_rest()` 将「主台词 + `role_lines`」组合进 `_dialogue_label`，形势提示独立显示在「火光形势」区避免重复；替换原先写死在 UI 层的两句溟月条件台词（字符串保持一致，旧测试契约不破）。
- **轻量事件演出**：`EventBus` 新增 `quest_completed(quest_id, title)`、`quest_evolved(from_id, to_quest_id, title)`、`boss_announced(boss_id)` 三个信号。`QuestManager.complete_quest()` 与 `_expire_quest()` 的 `EVOLVE` 分支分别 emit 完成/演化信号；`MainController` 订阅并在右上角静音按钮下方（y=84..128，不遮挡顶栏与按钮、不拦截鼠标）以 `EventBannerPanel/EventBanner` 显示 5~6 秒短横幅，同时统一写入 `session.event_log`（委托完成日志由信号统一处理，避免与 `_on_battle_ended` 重复）。Boss 战前经 `show_screen(&"battle")` 且 `pending_boss_id` 非空时一次性触发「决战将至 · 终末守望者」横幅与战前日志（`_announced_boss_id` 去重），`_exit_tree()` 断开三个新信号避免残留实例回调。
- **门禁与验证**：新增 `tools/test_v406_camp_dialogue_headless.gd`（**105 断言**）接入 `run_headless_checks.sh` 第 18 步（bit `131072`）：覆盖三档视角/台词池/角色附加台词/形势提示优先级、`rng` 注入确定性与 30 种子池覆盖、核心回血与降压不回归、QuestManager 信号与危机演化自动接取、live MainController 横幅布局与三类事件、CampView 单人/双人视角切换与对话/提示联动。

### 2.11 `BattleScene.gd` 预览与特效模块拆分（V4-07）

- **拆分边界**：纯结构重构，`scripts/combat/` 核心数学、`scripts/dungeon/`、`data/` 与 `.tscn` 均未改动；`BattleScene.gd` 由 **1724 行瘦身为 1369 行**（委托层），不再持有预览与特效状态及算法。
- **`scripts/ui/BattlePreviewController.gd`**（`class_name BattlePreviewController extends RefCounted`）：承载 AT 悬停预览与网格目标预览（`hovered_skill_index` / `last_hovered_skill_index` / `hovered_cell` / `hover_at_tags` / `preview_aoe_cells` / `preview_arrow` / `preview_wall_damage` / `preview_destination`）及 `refresh_at_bar()`、`compute_hover_at_tags()`、`build_preview_queue()`、`apply_target_preview()`、`preview_displacement()`、`preview_qualifies_knock()`、`estimate_moved_tiles()`、`static dir_glyph()`。仅通过宿主 `Object.get()` / `callv()` 读取棋盘、AT 队列、单位快照与技能规格；预览在 `ATQueue` 克隆上推演，绝不写回 `GridBoard` / 真实 `ATQueue` / `unit_states`。
- **`scripts/ui/BattleFXLayer.gd`**（`class_name BattleFXLayer extends Control`）：通过 `set_script()` 挂到 `BattleScene.tscn` 原有的 `FxLayer` 节点（节点名、全屏 anchors、`z_index=20` 与鼠标穿透不变），承载 `on_combat_event()`、`trigger_hitstop()`、`run_hitstop_batch()`、`start_shake()`、`flash_target_cell()`、`spawn_float_text()`、`spawn_banner()`、`cancel_transients()` 及对应计数/状态（damage / interrupt / hitstop / shake / crit / back_attack / flash / paused tweens）。震屏 tween 作用于宿主的原始 `position` 并在结束时复位（不硬编码零）。
- **兼容契约**：`BattleScene` 实现 `_get()` / `_set()` 将全部既有下划线预览/FX 属性透明代理到两个子模块，并保留 `_on_combat_event()`、`_apply_target_preview()`、`_current_preview_skill_index()`、`_spawn_float_text()` 等薄转发方法；`EventBus` 连接与所有既有测试调用方式不变，`test_p1_feedback`（27 断言）与 `test_p0_wiring_feedback`（136 断言）逐项通过。
- **门禁与验证**：新增 `tools/test_v407_refactor_headless.gd`（**112 断言**）接入 `run_headless_checks.sh` 第 19 步（bit `262144`）：校验模块职责与零战斗数学调用、live `FxLayer` 节点复用与全屏覆盖、`_get`/`_set` 双向代理、悬停预览只读性（棋盘占用/AT 队列/单位快照前后不变）、顿帧冻结飘字与闪白释放、震屏结束、暴击/背击/打断飘字与对称横幅、`reset_battle()` 清理残留 FX 节点。19 步门禁全绿（**2726 断言**，`combined_exit_code=0`，0 SCRIPT ERROR），实机 `--path` 截图与 V4-06 一致无回归。

### 2.12 多路线迷宫模板、Boss 前恢复点与基础道具（V4-08）

- **纯逻辑路线模板 `scripts/dungeon/RouteTemplates.gd`（`RefCounted`）**：3 套 7 节点模板（`ROUTE_ORDER = standard_patrol / ruin_survey / abyss_ascent`），均含 `validate()`、`nodes_for()`（深拷贝）、`select_for_state(st)`、`route_label()`。每套统一在索引 `4` 放置 `shrine`（战前·恢复点）、索引 `5` 为 `boss`、索引 `6` 为 `exit`，差异在前段遭遇与密室道具：
  - `standard_patrol`「标准巡逻线」（推荐 `bounty_goblin_chief`）：走廊·遭遇 → 营火·休整 → 哨所·守卫（`shield_outpost`）→ 密室·补给（`calm_incense`）→ 战前·恢复点 → 守望者 → 出口。
  - `ruin_survey`「遗迹勘测线」（推荐 `survey_ruins`）：走廊·遭遇 → 营火·休整 → 崖径·斥候（`crag_skirmishers`）→ 密室·补给（`healing_draught`）→ 战前·恢复点 → 守望者 → 出口。
  - `abyss_ascent`「深渊突入线」（推荐 `main_abyss_gate`）：前庭·咒术（`abyss_cult`）→ 营火·休整 → 哨所·守卫 → 密室·遗物（`abyss_amulet`）→ 战前·恢复点 → 守望者 → 出口。
  - **按委托切换**：`select_for_state(st)` 依据 `quest_states` 中 active 委托选择路线（`crisis_*` / `main_abyss_gate` / `main_warden_showdown` → `abyss_ascent`；`survey_ruins` / `followup_ruin_echo` → `ruin_survey`；其余 → `standard_patrol`）；`GameSession.select_route()` 仅在非中途探索时自动切换，`DungeonMap` 的 `_route_picker` 支持手动切换且中途探索锁定以防节点倒退。
- **Boss 前恢复点（解决 2.6 风险 #1）**：`CampResolver` 新增 `can_use_shrine()` 与纯函数 `resolve_pre_boss_recovery(roster, bonuses)`：不消耗补给/天数，全队按 `PRE_BOSS_HEAL_RATIO = 0.30` 回复最大 HP（含 0 HP 倒地成员复活至 30%）、降低 `PRE_BOSS_STRESS_RELIEF = 20` 压力并清除溟月示弱/认错 Cycle Local 状态。`GameSession.claim_shrine_recovery(st)` 通过 `claimed_shrines[route_id:4]` 与 `shrine_cycle_number` 保证**每轮回每路线仅一次**，防止撤退重刷；`EventBus.shrine_restored(heal_pct)` 触发右上角 5 秒横幅与事件日志。
- **基础道具 `scripts/dungeon/ItemCatalog.gd`（`RefCounted`）**：3 件物品（`healing_draught` 补给药：全队 +30% 最大 HP 并救回倒地；`calm_incense` 降压香：全队 -25 压力；`abyss_amulet` 深渊护符：跨轮回遗物，战前恢复点额外 +10% 回复）。`apply_consumable()` 为纯函数（同 `CampResolver.resolve_rest` 就地修改 roster 并返回逐人增量），`shrine_bonuses(state)` 只读 Meta `carried_item_ids`。
- **Meta / Cycle Local 隔离与存档**：`GameSession.claim_node_item()` 复用 `claimed_treasures["item_<node>"]` 每轮回一次性守卫，金币闭环保持不变；遗物写入 `CycleStateData.carried_item_ids`（Meta，随 `.tres` 保存并跨轮回继承），消耗品写入 `GameSession.inventory_ids`（Cycle Local，随 `session.json` 侧车保存并在 `CycleSummary` 开启新轮回时清空）。`SaveManager` 的 `capture_session_snapshot()` / `apply_session_snapshot()` 同步 `route_id`、`inventory_ids`、`claimed_shrines`、`shrine_cycle_number`，读档后按 `route_id` 重建节点表再钳制 `current_node`。`DungeonMap` 提供道具快捷使用按钮与 `EventBus.item_used` 横幅；`CycleSummary` 分别展示 Meta 遗物与 Cycle Local 消耗品。
- **模拟证据与门禁**：`tools/balance_sim.gd` 的 `mode=run` 镜像战前恢复点（默认 `pre_boss_heal=0.30`，支持覆盖供敏感性分析）。30 种子整轮对比：无恢复点（`pre_boss_heal=0`）时 `solo:warrior` 13% / `solo:archer` 0% / `duo:mage+mingyue` 0% / `duo:archer+mingyue` 0%；启用 30% 恢复点后 `solo:warrior` 97% / `duo:mage+mingyue` 17%（0.35 时 100%），而 `duo:archer+mingyue` 仍需额外补给；以 `pre_boss_heal=0.60` 等效验证「30% 恢复点 + 一枚补给药（30%）」可令六种编成全部达到 100% 胜率（Boss 进场余血 77~94%），既解除低血死局又保留道具消耗决策。新增 `tools/test_v408_route_items_headless.gd`（**151 断言**）接入 `run_headless_checks.sh` 第 20 步（bit `524288`），覆盖三路线校验/深拷贝/委托路由、道具与恢复点纯计算、`GameSession` 单次领取与跨轮回刷新、存档侧车往返与 Meta 隔离、live 路线切换/密室道具/快捷使用/战前恢复横幅/进入 Boss。

### 2.13 整轮回真机通关验收与 V4-09 修复

- **验收方式**：Godot 4.7.2 真实窗口（非 `--headless`）实例化 `scenes/main/Main.tscn`，由工作区外驱动脚本 `capture_v409.gd` 逐个调用真实 UI 回调（`TownHub._on_accept_quest`/`_on_advance_day`/`_on_enter_dungeon`、`DungeonMap._on_advance`/`_on_camp`、`CampView._on_rest`、`BattleScene._on_basic_attack_selected`/`_on_skill_selected`/`_on_scraft_selected`/`_on_cell_pressed`/`_on_guard`、`CycleSummary._on_start_next_cycle`），走完「据点天赋 → 接悬赏 → 委托逾期演化危机 → 路线自动切 `abyss_ascent` → 7 节点推进 → 轮回结算 → 二周目继承」；战斗采用与 `tools/balance_sim.gd` 同源的贪心评分策略，固定伏击种子 `20261231` 与各战种子 `40961 + n`。产物：`downloads/v409_report.json` 与 11 张截图（`v409_01_town_start.png` ~ `v409_11_cycle2_town.png`）。
- **实测结果**（详见 `docs/PLAYTEST_ISSUES.md` 第五章）：整轮回 **12 天**，金币 **200→560**（两场普通战 +120、委托完成 +100、密室 +80、Boss +60），声望 20 → 遗产代币 0，溟月羁绊 Lv.2，Meta 遗物 `abyss_amulet`，天赋点 2→0→2（结算）→4（新轮回）；三场战斗（`abyss_cult` / `shield_outpost` / `boss_abyss_warden`）均 2 回合胜，Boss 触发 P3 强制插队与反制插队。二周目：cycle 2 / day 1 / 金币 200 / 天赋点 4 / 路线 `standard_patrol` / 补给 6 / 光照 100 / 队伍满 HP、CP 20、stress 0。
- **修复 4 项（P-12 ~ P-15）**：
  1. **P-12 二周目残血残压**：`GameSession` 新增 `STARTING_CP = 20` 与 `reset_roster_for_new_cycle()`（HP→`max_hp`、CP→20、stress→0），`CycleSummary._on_start_next_cycle()` 在 `apply_job_talents` 之后调用；修复前二周目继承 Boss 战后残值（凯 12/52、溟月 23/32、stress 20/8）。
  2. **P-13 BGM 不循环**：`AudioManager._load_stream()` 对 `duplicate()` 后的 `AudioStreamWAV` 同时写入 `loop_begin = 0` 与 `loop_end = int(round(wav.get_length() * wav.mix_rate))`；Godot 4.7.2 中 `loop_end` 默认 0 是空循环，实测 `playing` 在约 1 帧后回落 `false`。
  3. **P-14 日志区溢出 720px**：`TownHub._log_label.max_lines_visible = 4`（尾截断 3 行）、`DungeonMap` 5 行（尾截断 4 行）、`CampView` 6 行、`CycleSummary` 7 行；修复前满 6 行时 `TownHub` y=633..770、`DungeonMap` y=603..747 越界。
  4. **P-15 道具栏空提示竖排**：`DungeonMap._refresh_item_box()` 对前缀与空提示设 `autowrap_mode = TextServer.AUTOWRAP_OFF`，避免 `UiBuilder.add_label` 的 `AUTOWRAP_WORD_SMART` + `SIZE_SHRINK_BEGIN` 折成单字竖列。
- **门禁与观察项**：新增 `tools/test_v409_full_cycle_headless.gd`（**147 断言**）接入 `run_headless_checks.sh` 第 21 步（bit `1048576`），在无头 `Main.tscn` 中复刻同一整轮回（BGM 四曲循环点、天赋、逾期演化、7 节点、恢复点逐角色取整、轮回切换 Meta/Cycle Local、二周目满状态、10 个屏幕状态布局、音频计数）；21 步门禁全绿（**3028 断言**，`combined_exit_code=0`，0 SCRIPT ERROR）。观察项 O-05 ~ O-08（单轮回遗产代币 0、Boss/委托横幅与轮回结算首行短暂重叠、战斗节奏偏快、兵种 AI/贴图/采样音源遗留）登记于 `docs/PLAYTEST_ISSUES.md` 5.4 节，本批次不改战斗数值与 `scripts/combat/`。

---

### 2.14 试玩观察项收束：遗产累计进度、横幅收束、兵种 AI 与采样化音色（V4-10 / O-05 ~ O-08）

- **O-05 遗产代币累计进度**：`CycleStateData` 新增 Meta 字段 `legacy_progress: int = 0`（0..19，已折算但不足 1 枚遗产代币的声望余数，跨轮回保留，旧存档缺省 0 兼容）。`FacilitySystem.compute_reputation_inheritance()` 返回完整账本：`reputation` / `rate` / `inherited_reputation` / `legacy_gain` / `progress_before` / `progress_total`（= 结转 + 本轮折算）/ `progress_after` / `tokens_before` / `tokens_after` / `rep_per_token`；`settle_reputation_inheritance()` 同时写回 `legacy_tokens += legacy_gain`、`legacy_progress = progress_after` 并清零 `reputation`；`CycleManager.start_next_cycle()` 复制并 clamp `legacy_progress`（0..19）。`SaveManager.validate_state()` 新增 `invalid_legacy_progress`（<0 或 ≥20 拒绝存档）。界面：`CycleSummary` Meta 行显示「遗产代币 N（累计进度 x/20）」、Local 行显示「按 50% 折算 y，累加进度 a/20 → 本轮 +g 遗产代币，结算后进度 b/20」，切换轮回日志写明「折算 / 累计进度 / +g 代币 / 进度余」；`TownHub` 摘要行显示「遗产 N（x/20）」。示例：单轮 20 声望 = 折算 10 → 进度 10/20（0 枚代币但进度不丢）；下一轮再 20 声望 → 10 + 10 = 20 → +1 代币、进度归 0。
- **O-06 事件横幅收束**：`MainController.clear_event_banner()`（计时清零 + 面板隐藏）；`show_screen(&"cycle")` 开头调用，使 Boss/委托完成横幅不再压在结算首行 Meta 文字上；其他屏切换不主动清除（保留原 5 秒自动消失行为），清除后可再次 `show_event_banner()`。
- **O-07 / O-08a 兵种 AI 与读条施法**（不改 `CombatResolver` / `ATQueue` / `GridBoard` 核心数学）：新增纯逻辑 `scripts/combat/EnemyIntentSystem.gd`（`RefCounted`），`choose_intent(unit)` 按 `archetype` 输出符合既有 `resolve_action` 契约的 action spec；`ai_actions` / `ai_recast_block` 计数只存战场内 `unit_states`（不写档、不落 roster）。Boss 仍走 `BossPhaseController`，无/未知 archetype 回落普通攻击。

| 兵种 | 行动 | 倍率 / 形态 / 附加 |
| --- | --- | --- |
| `shield` 盾卫 | 每动「盾击」`shield_bash` | 0.95x 单体 + `delay_at 4`（AT 延迟） |
| `ranged` 投石手 | 每动「投石」`ranged_shot` | 1.0x `line` 直线 半径 2 |
| `skirmisher` 斥候 | 每动「扰袭」`skirmisher_harass` | 1.0x 单体 + `delay_at 2`（AT 延迟） |
| `bruiser` 头目 | 普攻 ↔「重砸」`bruiser_heavy` 交替（每第 2 个行动） | 普攻 1.0x；重砸 1.3x 单体 |
| `caster` 咒术师 | 读条「深渊咒炎」`enemy_cinder_glyph`：`ATQueue.begin_cast`（起始 AT 45）→ 下一 AT 回合 `cast_resolve` | 1.35x `diamond` 半径 1 + `stress_delta 10` |
| 未知 / 无 archetype | 普通攻击 | 1.0x 单体 |

  咒术师读条中被 2 格击退或眩晕打断（既有 `CombatResolver` → `ATQueue.cancel_cast_if_needed` → `cast_interrupted` 事件）后，`BattleScene._execute_action` 调 `EnemyIntentSystem.on_cast_interrupted()` 置 `ai_recast_block = 1`，下一动只能打弱化的「反噬」`caster_jab`（0.5x），随后恢复读条。`BattleScene._enemy_turn()` 改走 `EnemyIntentSystem.choose_intent`；`_begin_turn()` 收到 `cast_resolve` 交 `_resolve_enemy_cast()`；`_execute_action` 末尾对非玩家调用 `record_action()`。`tools/balance_sim.gd` 镜像同一逻辑（`turn_consumed` / `cast_resolve` / `_enemy_cast_resolve` / `cast_interrupted` 钩子）。倍率经与 HEAD 旧版基线对照调参：30 种子整轮无天赋胜率 `solo 战士 97% / 法师 100% / 弓手 30% / duo 战士 100% / 法师 17% / 弓手 0%`（旧版 `97/100/30/100/17/0` 一致）；`pre_boss_heal=0` 下两版同为 `13/3/0/100/0/0`；双通用天赋整轮全 100%。满血矩阵 12 种子 30 组合全 100%，回合数因读条/延迟/重砸而拉长（`abyss_cult` 约 3 回合、Boss 约 3~5 回合）。
- **O-08b 五兵种专属敌方帧表**：新增 4 张 256×320 RGBA 4×5 帧表（同一 `process_enemy_sheet.py` 管线，每帧 64×64，脚底锚点 (32,54)）：`assets/battle/enemies/goblin_shield.png`（塔盾盾卫）、`goblin_slinger.png`（兜帽投石手）、`goblin_warlock.png`（紫袍咒术师）、`goblin_brute.png`（巨棒头目）；`goblin.png` 保留为斥候/默认表。`PixelUnitSprite.ENEMY_ARCH_SHEET_PATHS` + `enemy_sheet_path_for(archetype)` + `sheet_path_for_unit(unit_id, job_id, archetype)` 映射 `skirmisher→goblin` / `shield→goblin_shield` / `ranged→goblin_slinger` / `caster→goblin_warlock` / `bruiser→goblin_brute`，未知 archetype 回落 `goblin.png`；`PixelUnitSprite.set_unit(..., archetype)` 把 archetype 纳入早退判定；`UnitView.setup/sync_unit_sprite` 增加可选 `archetype` 参数并透传；`BattleScene._refresh_ui()` 从 `unit_states[uid].archetype` 传入。`test_v404_art` 扩展为 6 张表契约 + 映射 + 4 套遭遇的实机贴图断言（250→732 断言）。
- **O-08c 音频采样化升级**：重写工作区外 `generate_v405_audio.py`（原芯片音版本备份为 `generate_v405_audio_chip_v1.py.bak`），改用乐器化合成音色：Karplus-Strong 拨弦（竖琴/鲁特/贝斯）、模态击弦（马林巴/木鱼/钟铃）、失谐加法弦乐群、簧片/管风琴叠层、滤波噪声鼓组（底鼓扫频 / 军鼓腔体+响弦 / 踩镲 / 沙锤 / 气扫）、合成脉冲卷积混响与零相位 FFT 音色塑形；**资产契约不变**：同名 12 SFX + 4 BGM、22050 Hz / 16-bit / 单声道 PCM、BGM 精确 8.000 s（176400 采样，首尾 4 ms / 30 ms 淡入淡出保证循环无缝）、SFX 时长 0.03~1.2 s。`test_v405_audio` 178 断言保持全过。
- **门禁与验收**：新增 `tools/test_v410_headless.gd`（**194 断言**）接入 `run_headless_checks.sh` 第 22 步（bit `2097152`），覆盖 `legacy_progress` 账本/存档校验/轮回结转/UI 文案与真实结算回调、横幅收束（含再次显示）、`EnemyIntentSystem` 五兵种契约 + bruiser 节奏 + caster 状态机 + 未知回落、`BattleScene` 实机 `abyss_cult` 读条 → 结算 → 击退打断 → 反噬 → 恢复读条全链路、按 archetype 的贴图绑定。22 步门禁全绿（`combined_exit_code=0`，0 SCRIPT ERROR，**3708 断言**）；`test_v409_full_cycle` 147→151 断言。实机窗口截图：`downloads/v410_01_battle_patrol.png`（斥候 / 盾卫 / 头目）、`v410_02_battle_shield_outpost.png`（盾卫×2 + 投石手）、`v410_03_battle_abyss_cult.png`（盾卫 + 咒术师×2）、`v410_04_town_legacy_progress.png`（据点「遗产 0（6/20）」）、`v410_05_cycle_progress_no_banner.png`（结算显示累计进度 6/20 且无横幅残留）。


### 2.15 战斗交互体验重构：布局重排、统一战斗主题、悬停预览强化与飘字分型（V4-12）

- **不改核心数学**：本批只改表现层 `scripts/ui/`，`scripts/combat/`、`data/` 与 `.tscn` 零改动；`BattleScene.gd` 仍为 1375 行（V4-28 起该文件的守门口径改为职责断言，不再锁行数区间）。
- **布局重排**（依据实测 1280×720 探针）：顶部单行薄 HUD `top_panel`（`BattleBanner` 16 号 GOLD 左 + `ActorStatus` 12 号 MUTED 右对齐，文案保留「当前行动：… · 补给 N · 光照 bright/dark（暴击 … / 敌压 ×…）」）→ 单行薄 AT 时间轴 `ATBar`（`PanelContainer`，`summary_label` + 槽位 chip + 右对齐 `highlight_label`，实测高 30px）→ 预览提示行 `PreviewHint`（18px）→ 中央放大 7×3 网格（单元格 `SIZE_EXPAND_FILL`，实测每格 174×126/127px、网格总高约 379px）→ `command_panel`（技能 4 按钮行 + 指令按钮行）→ 底部 `lower`（左「小队态势 / 敌方情报」`make_battle_section` + `_roster_box` 5 行精简行，右战斗记录默认折叠：`_log_label.visible=false`、`▸ 战斗记录` 开关 `_on_toggle_log` 切换 `▾/▸`，展开只显示提示 + 最近 6 行）。当前行动高亮：`_refresh_dashboard` 活跃行 `▶` + 名字 GOLD / 数值 TEXT、非活跃行 MUTED；活跃格金边 3px；`ATBar.setup(order, names, tags, round, active_uid)` 活跃槽 `active` meta + GOLD 槽框。
- **统一战斗 StyleBoxFlat**：`UiTheme` 新增色板 `BATTLE_PANEL`(0.086,0.114,0.176,0.88) / `BATTLE_PANEL_ALT` / `BATTLE_PANEL_DEEP` / `BATTLE_EDGE` / `BATTLE_EDGE_SOFT` 与 `battle_box()`、`battle_panel_box()`、`battle_slot_box(accent, emphasis)`、`style_battle_button(button, kind, font_size)`（normal/hover/pressed/disabled/focus 五态半透明深蓝灰底 + 1px 细描边，`kind ∈ normal/primary/danger/craft/ally`）、`make_battle_section(parent, title, accent)`。`BattleScene` 所有战斗按钮（普通攻击/3 技能/S 技/防御/暂离/撤退/日志开关）走 `style_battle_button`；顶栏、AT 面板、AT 槽位、指令栏、态势分区走 `battle_panel_box`/`battle_slot_box`/`make_battle_section`，不再调用 `UiTheme.panel_box`。
- **悬停预览强化**：技能按钮文案在 CP 不足/补给不足时追加 `（CP 不足 x/y）` / `（补给不足 x/y）` 且 `tooltip_text = 无法施放：…`（S 技同理），按钮 `disabled` 逻辑不变。`BattlePreviewController` 新增 `preview_range_cells`（整片可达范围）与 `_apply_skill_range_preview()`：只读遍历 7×3 非 WALL 格合并 `board.get_aoe_cells()` 得 `range_set`，对每格 `UnitView.apply_range_preview(true)` 画青色细高亮（不占 ◎ 前缀）；`push_distance != 0` 时对范围内存活非己单位调 `preview_displacement` 画 `dir_glyph` 箭头 + 落点青色 `preview_is_destination` + 撞墙估算 `round(atk × COLLISION_DAMAGE_RATIO)`。`skill_hover_hint(index)` 输出「技能预览：名（CP n / 推/拉格数）· 悬停目标格查看精确范围/推拉与 AT 影响」并追加补给不足/应急降格/透支强开/CP 不足原因；`refresh_at_bar` 把受影响 AT 槽位 tag 传入 `ATBar.setup`，`preview_at_tooltip` 追加补给不足提示。格子悬停仍走 `apply_target_preview` 精确 AoE `◎` 环、背击 ×1.25、推拉箭头/落点/撞墙预估并在 `desc` 追加补给降格/透支/不足文案；unhover 清除范围高亮、`preview_range_cells` 与提示。
- **飘字分型**：`BattleFXLayer.FLOAT_KINDS` 六类：`damage` 红 17 号 (0,-2)、`crit` 金 16 号 (16,-16)、`back` 橙 15 号 (-16,-14)、`wall` 琥珀 16 号 (26,-8)、`interrupt` 亮金 18 号 (-10,-18)、`supply` 冰蓝 14 号 (10,14)；`FLOAT_STAGGER` 4 槽 (0,0)/(22,-12)/(-20,-8)/(12,16)，同格每 4 条再上移一行 (-14px)；`spawn_float_text(cell, text, color, font_size, kind)` 记录 `last_float_kind`/`float_kind_counts[kind]`，Label 带 `float_kind`/`float_cell` meta。事件侧：`displaced` 且 `hit_wall || collided_with != ""` 时记 `_wall_pending[target_id]`，紧随的 `damage` 改文本「撞墙 -N」并标 `wall`；`back_attack` → `背击!` 标 `back`；`crit` → `CRIT!` 标 `crit`；`cast_interrupted` → `INTERRUPT!` 浮字标 `interrupt`（横幅 `spawn_banner("INTERRUPT!")` 不变）；`BattleScene` 三处补给状态飘字（认错台词 ×2、`稳压 -N`）传 `supply` 色与 kind。hitstop 冻结/释放、震屏、`reset_battle` 清理全部保持原契约。
- **测试与门禁**：`tools/test_v407_refactor_headless.gd` 新增 `_test_v412_sources()` 与实机 `_test_v412_ui_ux_live()`（布局坐标/层叠/日志开关、全部按钮与面板 StyleBoxFlat 断言、当前行动高亮、技能悬停范围/箭头/AT 槽/hint、格子悬停 AoE/推拉/补给文案、unhover 清理、CP/补给置灰文案、S 技文案、飘字分色/撞墙文本/错位/supply/计数/同格多飘字 lane/reset），断言 112→**200**；22 步门禁全绿（`combined_exit_code=0`，0 SCRIPT ERROR），总断言 3733→**3821**。

### 2.16 固定双城城际主干线（V4-13：城邦A → 森林 → 城邦B，洞穴支线预留）

- **不改核心数学**：本批只改 `scripts/dungeon/RouteTemplates.gd`、`scripts/ui/`（GameSession/DungeonMap/TownHub）、`autoload/SaveManager.gd` 与测试；`scripts/combat/` 与 `.tscn` 零改动。
- **路线数据**：`RouteTemplates` 新增固定主干线 `twin_city_road`（`structure: intercity`），5 节点：城邦A·晨风哨站（`town`，`departure`，补给 0）→ 林间小径·巡逻（`battle`，`encounter_id: goblin_patrol`，补给 -1）→ 岔路空地（`crossroad`，补给 -1，`side_branch = {id: cave_detour, label: 洞穴支线, bg: bg_cave, locked: true, unlock_hint: …}` **仅数据预留、暂不实现**）→ 林间小径·游袭（`battle`，`encounter_id: crag_skirmishers`，补给 -1）→ 城邦B·灰岩城（`town`，`arrival`，补给 0）。节点统一契约 `kind / label / bg（背景键） / supplies（补给消耗） / omen（预兆文案）` + 可选 `encounter_id / town_id / departure / arrival / side_branch / item_id`；`NODE_KINDS` 扩 `town`、`crossroad`；`validate()` 对 `intercity` 结构走 `_validate_intercity`（端点必须是注册城邦、遭遇 ID 必须存在于 `encounters.json`、补给 0..`MAX_NODE_SUPPLIES(3)`）；`ROUTE_ORDER` 扩至 4 条（旧迷宫路线行为不变，无 `supplies` 字段的节点不扣补给）。
- **城邦注册表**：`RouteTemplates.TOWNS` 登记 `city_a`（城邦A·晨风哨站，受理 `bounty_goblin_chief` / `survey_ruins` / `bond_campfire`）与 `city_b`（城邦B·灰岩城，受理 `bounty_smuggler_ring` / `followup_ruin_echo` / `main_abyss_gate`），各带 `bg` 与说明；配套 `is_valid_town / town_info（深拷贝）/ town_label / node_supplies_cost`。`GameSession.current_town_id` 默认 `city_a`，属 Cycle Local——`reset_economy_for_cycle`（轮回结算）重置回 city_a。
- **DungeonMap 点击前进**：节点卡片改为 Button，以 `──` 连线横向铺开（`_route_box` 子节点数 = 2×节点数-1），卡片显示类型图标（`NODE_ICONS`）、预兆（omen，tooltip 同步）与补给消耗标注；仅「下一格」可点击（`_on_route_card_pressed`，点其他格记日志拒绝），离开卡片播放 `_play_party_move` 闪光 tween 表现小队移动。`_on_advance` 在既有光照/天数步进后按节点数据扣除补给（日志「途经「X」消耗补给 n（a → b）」），并新增分支：`town` 节点出发仅记日志、抵达则写 `current_town_id`、`expedition_active = false` 并 `navigate(&"town")` 切 TownHub；`crossroad` 节点对 locked 支线记「暂未开放」日志（不导航）。
- **TownHub 城邦区分**：摘要标题按驻留城邦渲染（`城邦A·晨风哨站 据点 · 第 n 轮回 …` / `城邦B·灰岩城 据点 · …`，保留「据点」关键词）；委托板按 `TOWNS[current_town_id].quest_ids` 受理——他城委托行显示「（他城受理）」且接取按钮禁用为「他城」，已接取/已完成的进度行照常显示；回城邦 A 后门控自动反转。
- **存档**：`SaveManager` sidecar 快照新增 `current_town_id` 字段；读取时缺省（legacy 档）或非法值回落 `city_a`，路线/节点/补给随既有字段恢复，读档后位置与补给一致。
- **测试与门禁**：新增 `tools/test_v413_intercity_headless.gd`（**123 断言**）接入 `run_headless_checks.sh` 第 23 步（bit `4194304`）：模板/城邦契约、会话逻辑、侧车 JSON 往返 + legacy + 非法城邦回落，以及实机全旅程（点击推进 0→4、双林间遇敌路由、补给 6→0 逐段断言、岔路暂锁日志、城邦B 切据点、委托门控双向校验、点击拒绝与移动闪光）；适配 `test_v408`（4 条路线、卡片含连线 13、picker 5）与 `test_o01`（13）。23 步门禁全绿（`combined_exit_code=0`，0 SCRIPT ERROR），总断言 3821→**3952**。遗留：洞穴支线（`cave_detour`）仅预留字段（受 `test_v413` 暂锁契约保护）；城邦 B 市集差异已于 V4-16 补齐（见 2.17）。
- **R-04 美术挂接（双城闭环补充）**：`assets/dungeon/` 新增占位美术并接入 `DungeonMap`——`backgrounds/` 6 张 480×120 场景占位（`bg_town_a/bg_town_b/bg_forest_1/bg_forest_2/bg_crossroad/bg_cave`），顶部 `_bg_banner`（56px 高，KEEP_ASPECT_COVERED）随当前节点 `bg_key` 切换，未出发或文件缺失软回落；`icons/` 8 张 24px 节点图标经 `NODE_ICON_FILES` 挂到路线卡片 `Button.icon`（`icon_max_width=18`，缺失回落 `NODE_ICONS` 文本字形）；`portraits/` 凯（`hero_1.png`）与溟月（`mingyue.png`，取自 `hero_2` 帧表 64px 首帧 2× 最近邻放大）经 `PORTRAIT_FILES` 渲染到 `_party_portrait_row`。节点契约规范化：`nodes_for()` 为每个节点补 `id` 并合并 `type/bg_key/supplies_cost` 别名（保留 `kind/bg/supplies` 兼容旧读取），新增 `node_id/node_type/node_bg_key` 访问器，`_validate_intercity` 校验节点 `id` 非空。

### 2.18 第二批美术接线（batch2，已全部接线收口）

- **天赋图标（V4-18，已完成）**：`JobTalentView` 按 `TALENT_ICON_DIR = "res://assets/ui/talent_icons/"` 约定目录软加载`<talent_id>.png`（11 张，`btn.icon` + `expand_icon` + `icon_max_width=24`）；文件缺失时保持纯文本按钮，不阻断任何测试。
- **战斗半身像（V4-19，已完成）**：`BattleScene` 仪表盘左端 `HalfbodyPanel`（92×114，`TEXTURE_FILTER_NEAREST`、`STRETCH_KEEP_ASPECT_CENTERED`）按当前行动者软加载 `assets/battle/halfbody/`：凯按当前职业三态（warrior/mage/archer），溟月按认错契约（`tide_apology_state` 或 `tide_weak_rounds > 0` → 认错态），敌方回合回落第一名存活玩家，敌人/未知 ID 回落 null（文件缺失仅隐藏面板，不阻断测试）。
- **光照遮罩（V4-20，已完成，batch2 全部接线收口）**：`DungeonMap` `_setup_lighting_overlays()` 软加载`darkness_vignette.png` 为全屏 `DarknessVignette`（`TEXTURE_FILTER_LINEAR`、SCALE 拉伸、mouse IGNORE）按光照档位调`modulate.a`（bright 0 / dim 0.32 / dark 0.62）；`torch_halo.png` 为 ADD 混合 `TorchHalo` 叠加节点背景横幅，火把点燃且非 bright 档显示。至此 batch2 18 项资产（11 图标 + 5 半身像 + 2 光照）全部 wired。
- **洞穴支线开放（V4-21，已完成）**：`RouteTemplates` 将岔路 `side_branch` 置 `locked:false` 并携带 `branch_nodes`（洞穴入口·穴居巡逻 → 洞穴深处·晶簇宝箱 → 洞穴出口·斥候游袭，全 bg_cave，补给 toll 1/0/1）；开放支线经 `_validate_side_branch` 逐节点校验。`GameSession.take_cave_detour()` 在岔路把支线节点拼接进行程（`spliced_nodes` 纯函数、模板零改动），`SaveManager` 以 `side_branch_taken` 侧车字段持久化并在恢复时按 node id 重拼；`DungeonMap` 岔路显示「主路继续 / 探索洞穴支线」选择行，8 卡行宽契约通过卡片正文 omen/toll 移入 tooltip 与走廊 autowarp 收口。
### 2.17 过夜编排收口与 V4-14 ~ V4-17 台账遗留收口

- **过夜编排三波（本地 commit `25d87f2` / `e5b4464` / `a874177`）**：Wave 1 落地素材校验脚本（`tools/verify_assets_overnight.py`）、安全绿幕抠图脚本（`tools/chroma_key_nearest_overnight.py`）与主角三系天赋只读骨架（`data/talents/protagonist_talents.json`，执律/守夜/溯梦，`mode:"read_only"`，暂未接 `JobTalentSystem` 运行时）；Wave 2 落地双城侧车契约字段（`current_route_id`/`current_node_id`，兼容 legacy `route_id`/`current_node`）、岔路暂锁预览行（`bg_cave` 预览，不动 `side_branch` 解锁契约）、战斗缺 CP/缺补给角标、S 技/打断边缘闪光、`BattleFXLayer.duck_bgm` 计数接口（不直接依赖 `AudioManager`）与像素单位阴影贴地校准；Wave 3 输出压测报告与早间真机复查清单（`docs/OVERNIGHT_HANDOFF.md`），全程零回滚、零阻塞。
- **V4-14 溟月认错立绘换装**：新增 `hero_2_apology.png`（256×320 RGBA、Nearest/无损导入、认错缩身与泪痕/汗滴/羞红表现），`PixelUnitSprite.set_unit` / `UnitView.setup` 增加可选认错参数，`BattleScene._refresh_ui` 在 `tide_apology_state` 或 `tide_weak_rounds > 0` 时切换认错表并在格子标签加「·认错」，认错结束自动切回主表；`test_v404` 增加立绘表规格、导入参数、状态往返与 `LockBadge` 矩形内嵌断言（**766 断言**）。
- **V4-15 营火羁绊/剧情台词与 Boss 横幅收束**：`CampResolver` 新增 `BOND_LINES`（3 档羁绊）、`STORY_LINES`（危机/首领胜利/传承/补给充足）与 `bond_lines()`/`story_lines()`，仅当 `resolve_rest` 的 `bonuses` 显式传入 `bond_level`/`story_context` 时在 `role_lines` 后追加额外台词并返回 `bond_lines`/`story_lines` 键（原常量与 2 参 `role_lines` 完全不变）；`CampView` 从羁绊等级与最近剧情上下文构造 `_rest_narrative_bonuses()`，主 `dialogue` 仍居首行；`MainController` Boss 来袭仅写日志并短暂置 `_event_banner` 文本后立即收束面板（`visible=false`），进入战斗屏亦清理残留横幅，非 Boss 屏事件横幅逻辑不变（`test_v406` **149 断言**）。
- **V4-16 双城市集差异、城邦背景与侧车购买账本**：`ItemCatalog.MARKET_STOCK` 定义城 A（便携干粮、战地包扎）与城 B（商队口粮、清心薰香、城邦宴会、星砂护符）差异化商品与限购次数，`market_item_def`/`buy_market_offer` 提供统一购买与效果结算入口；`GameSession.market_purchases` 记录本轮已购次数（Cycle Local，轮回重置清空），并由 `SaveManager` 侧车读写；`TownHub` 头部行内嵌 `TownBgPreview`（城 A/B 切换 `bg_town_a/b.png`）并保留左侧标题，下方新增单行市集按钮栏，日志区压缩内联以保持 1280×720 内零越界；新增 `tools/test_v416_town_market_headless.gd`（**131 断言**）作为门禁第 24 步（bit `8388608`）。
- **V4-17 模拟器修正与第 3 人提案**：`tools/balance_sim.gd` 矩阵 `avgHp` 改为胜局存活 HP 均值百分比（`(100.0 * sum_surv_hp / wins) if wins > 0 else 0.0`）；新增 `docs/THIRD_COMPANION_PROPOSAL.md`（仅提案文档，未实装第 3 同伴；实装需同步调整锁定双人队伍的现有测试与 `scaling_for(3)`）。
- **视觉复查与门禁**：真机 1280×720 截图复查确认认错立绘切换与「·认错」标签、城邦标题左对齐+背景缩略图居中排布、Boss 战无残留横幅、缺 CP 角标完整落在按钮内部；`run_headless_checks.sh` 扩展为 **24 步门禁**，全绿（`combined_exit_code=0`，0 `SCRIPT ERROR`），23 个测试日志总断言 **4356**（另有 `import_skills` 校验通过），资产校验 `PASS=25 WARN=8 FAIL=0`。`scripts/combat/` 与核心技能数值保持零改动。

### 2.19 技术债收口：委托目录单一源、`TownHub.gd` 模块拆分与职责断言（V4-28）

- **委托目录单一源（消除双写）**：新增 `scripts/resources/QuestCatalog.gd`（`class_name QuestCatalog extends RefCounted`），把原先写在 `GameSession._init_quest_templates()` 里的 10 个 `QuestData` 全量迁入 `build_templates()`（逐字段一致），并派生 `quest_ids()`（`PackedStringArray`，供路由校验/测试比对，不再手抄 id 列表）、`has_quest()` 与 `find_template()`。`GameSession._init_quest_templates()` 退化为一行 `QuestCatalog.build_templates()`；`scripts/dungeon/RouteTemplates.gd` 删除手抄的 `KNOWN_QUEST_IDS` 常量，改调 `QuestCatalog.has_quest(qid)`。新增委托只需改 `QuestCatalog` 一处，`data/` 模板与存档键不变。
- **`TownHub.gd` 拆分为四个文件（节点名与调用契约零变化）**：沿用 V4-07 `BattleScene` 的委托层写法，`TownHub.gd` 由 **1283 行 / 54 函数**瘦身为 ~516 行的薄委托层，只保留屏幕状态（地图/楼层/门停顿/选中建筑）、地图行走状态机、室内外可见性与全部按钮回调；表现层拆入 `scripts/ui/TownHubHud.gd`（`class_name TownHubHud`，顶栏行 + 资源胶囊 + `TownBgPreview` + 队伍精灵条 + 日志条 + `TownDock` 主按钮与「更多」折叠菜单，含 `toggle_more()`/`toggle_sound()`）、`scripts/ui/TownHubInterior.gd`（`class_name TownHubInterior`，「是否进入」提示卡 + 建筑室内外壳与立绘/占位 + 递归 `set_panel_visible()`）、`scripts/ui/TownHubPanels.gd`（`class_name TownHubPanels`，6 个功能面板与 `refresh_quest_board`/`refresh_facilities`/`refresh_church`/`refresh_inn`/`refresh_house`/`refresh_gate`/`refresh_market`）。三个模块只持 Presentation，不触碰 `data/` 与 `scripts/combat/`。
- **兼容契约**：`TownHub` 实现 `_get()` 将旧下划线字段（`_quest_box` / `_market_title_label` / `_interior_panel` / `_enter_prompt` 等）透明代理到三个模块；模块各自提供 `get_legacy(name)` 并在**每次查询时重建映射**，因此 `refresh()` 中重建的节点（市集标题、折叠开关状态）不会读到过期引用。节点名（`TownDock` / `TownSoundButton` / `TownBgPreview` / `InnRestButton` / `EnterPrompt` / `InteriorArtFrame` 等）、meta 键（`building_id` / `asset_path` / `offer_id`）与外部调用（`MainController` 只调 `refresh()` 与 `set("session", …)`）全部不变。
- **行数契约改为职责断言**：`tools/test_v407_refactor_headless.gd` 删除 `BattleScene.gd` 的 1100..1450 行硬区间，改为按职责断言——`BattleScene` 源码不含 `create_tween(` / `preview_order(`，`BattleFXLayer` 含 `create_tween(`，`BattlePreviewController` 含 `preview_order(`；文件再增长时不会再因为「多写两行」触发门禁红灯，而职责越界仍会立刻失败。
- **门禁**：`test_v407` 214→**217 断言**（−1 行数断言 +4 职责断言），`test_dungeon` 270→**272 断言**（`QuestCatalog` id 与模板数一致性、全覆盖、`has_quest` 正/负例；`test_v416_town_market` 保持 131 断言）。26 步门禁全绿（`combined_exit_code=0`，0 `SCRIPT ERROR`，总断言 **4777**）。`scripts/combat/`、`data/`、`.tscn` 与存档双轨零改动。

### 2.20 城邦顶栏三段式通栏（V4-29）

- **通栏样式与挂载位置**：`UiTheme.make_town_nav_bar()` 返回 `TownNavBar`（`Panel`，高 60px，`clip_contents=true`，`z_index=20`），由 `TownHubHud.build_header(host)` 直接挂到 `TownHub` 根节点，使用 `PRESET_TOP_WIDE` 铺满宽度、贴屏幕顶边 `y=0`，不再缩在背景板 16px 内边距里。样式 = `town_nav_frame_box()` 暗金 2px 描边 + 内层 `NavGradient`（`GradientTexture2D`，`TOWN_NAV_TOP → TOWN_NAV_BOTTOM` 竖向暖木微渐变）。内容区 `MarginContainer.margin_top` 调为 `60 + 8 = 68`，主区地图与室内视图从顶栏下方开始排布。
- **三段式分区**（`TownNavSections` HBox，左右各由弹性 spacer 配平）：
  - 左段 `TownNameplate`：`TownNameLabel`（`城邦 · 据点`，15 号 GOLD）+ `summary_label`（`第 N 轮回 · 第 M 天`，10 号 MUTED）；铭牌 `custom_minimum_size.x = 132` 保证 CJK 字形不被压扁。
  - 中段 `TownNavCenter`：共享一张统一底色底板（`town_resource_bar_box()`），内部横排 4 个资源胶囊（`ResourcePills` 的 `gold_pill/rep_pill/legacy_pill/supply_pill`，字段与文本格式不变）+ 竖分隔线 + `QuickNav` 轻量按钮 `NavMapButton`（地图）/ `NavQuestButton`（委托）/ `NavFitButton`（整备）/ `NavMenuButton`（菜单 ▾/▴）。回调：地图 = 在室内时离开回地图，否则 `refresh()`；委托 = 直接进入公会 `guild`；整备 = 直接进入整备所 `shop`；菜单 = 打开顶栏右下方的溢出菜单下拉面板 `toggle_more()`（V4-30 起，存读档/轮回结算/菜单内音效均在该下拉内，见 2.21）。
  - 右段 `TownPortraitRow`：凯（`TownPortraitHero1`）与溟月（`TownPortraitMingyue`）两个 44×44 头像框 + 紧凑音效开关 `TownNavSoundButton`（`♪ 开`/`♪ 关`，与菜单内 `TownSoundButton` 和全局 `MuteButton` 同步）+ 齿轮 `TownNavGearButton`（`≡`，同菜单回调）。
- **严禁立绘溢出的实现**：城镇不再挂载 64px 高的 `PartySpriteStrip`（旧实现把精灵台挂在顶栏上沿外，脚底贴在顶栏底边）；营地 / 迷宫 / 转职界面保持原样。头像框使用普通 `Panel`（而非 `PanelContainer`，后者会强制子控件铺满尺寸导致手动裁剪失效）+ `clip_contents=true`；内部 `PortraitArt` 用半身立绘 `assets/battle/halfbody/hero_1.png`（按 `job_id` 选 `hero_1_mage.png` / `hero_1_archer.png`）与 `hero_2.png`，固定放大偏移到头部/肩部构图，再被 44×44 框精确裁切。成员缺失或阵亡仅压暗（`modulate.a=0.52`），不消失也不改变框位。
- **移除项与城邦切换**：删除 `TownBgPreview` 缩略图与 `AvatarReserve` 空白占位；城邦切换由 `_sync_town_map_backdrop()` 只调 `_town_map.set_town(...)`，换地图主底图 `assets/env/town_a_map.png` / `town_b_map.png` 并同步铭牌标题。
- **门禁**：`test_o01_visual` 111→112、`test_v417_town_map` 202→225（新增通栏高度/贴顶/三段存在/无缩略图/头像裁剪与包含/快捷跳转/音效同步等 23 条），`test_v413_intercity` 与 `test_v416_town_market` 同步改读铭牌标题与地图主底图。26 步门禁全绿（`combined_exit_code=0`，总断言 **4805**，0 `SCRIPT ERROR`）。`scripts/combat/`、`data/`、`scenes/town/TownHub.tscn`（头部纯代码构建，场景无需改）与双轨存档零改动。

### 2.21 城邦溢出菜单下拉化（V4-30）

- **问题**：V4-29 顶栏的「菜单」按钮与右侧 `≡` 齿轮复用了底部 `TownDock` 里的 `MoreButton` / `more_box` 显隐——点顶栏按钮，菜单却在屏幕最底部展开，且底部还留着一个重复的「更多 ▾」入口。
- **现在的结构**：`more_box` 改为 `VBoxContainer`（`MoreMenu`），放进 `TownMoreDropdown`（`PanelContainer`，`UiTheme.town_dropdown_box()` 暖木深底 + 暗金 2px 描边，`z_index=40`，高于顶栏 20），挂在 `TownHub` 下锚定右上角（左偏移 -180、右偏移 -12，顶边 `60+3=63`px），宽 168px，正好贴在齿轮正下方并右对齐。内容竖排 4 项：`保存进度`（`SaveButton`）→ `读取进度`（`LoadButton`）→ `轮回结算` → `音效：开`（`TownSoundButton`，与顶栏 `♪ 开` 及全局 `MuteButton` 联动）。底部 `MoreButton` 移除，底部主操作坞只保留「推进一天 / 转职·天赋 / 出城 / 返回迷宫」。
- **开关与收起契约**：
  - 顶栏 `菜单 ▾/▴`（`NavMenuButton`）与 `≡`（`TownNavGearButton`）都调 `toggle_more()` → `_set_more_open()`，同步切换面板、内部列和所有按钮的 `visible`（沿用布局检查器按控件自身 `visible` 判定的约定），并切换「菜单 ▾ / 菜单 ▴」文案。初始化走 `_set_more_open(false)`，保证背景框一并隐藏。
  - `TownHub._input` 监听鼠标左键：落在下拉框矩形或 `NavMenuButton` / `TownNavGearButton` 矩形内的点击不拦截（避免「先被外部点击关掉、紧接着 `toggle_more` 又开回来」的抖动）；其它区域点击调用 `close_more()` 但不 `set_input_as_handled()`，让底下的建筑/按钮正常收到这次点击。
  - Esc（`ui_cancel`）在 `_unhandled_input` 里优先收起下拉并 `set_input_as_handled()`；菜单开着时按一次 Esc 只关菜单，不会顺便退出室内视图或取消「是否进入」提示。
  - `_on_save_game` / `_on_load_game` 发出信号前先 `close_more()`，存读档后自动收起菜单。
- **门禁**：`test_v417_town_map` 225→**241 断言**，26 步门禁全绿（`combined_exit_code=0`，总断言 **4819**，0 `SCRIPT ERROR`）。`scripts/combat/`、`data/`、`.tscn` 与双轨存档零改动。

---

## 三、 探索、委托与轮回系统

### 3.1 探索循环（暗黑地牢味）
* **光照与补给**：探索步数消耗天数与光照；亮度影响遇敌率、暴击/压力增幅与隐藏事件检定。
* **营地休整**：消耗天数与补给进行回血/降压，并按队伍人数/角色与补给触发动态营火对话（V4-06），结合委托完成/危机演化/Boss 战前形势提示补充羁绊感。
* **多路线与战前恢复点（V4-08）**：3 套 7 节点路线模板按委托自动切换或手动选择；Boss 前一格固定为一次性「战前·恢复点」（0 补给/0 天数、30% 最大 HP、可救回倒地成员、-20 压力，每轮回一次），密室一次性掉落消耗品或跨轮回遗物，可在走廊界面快捷使用消耗品。
* **撤退与保留**：允许随时撤退保留大部分战利品，但委托倒计时仍按消耗天数推进；战前恢复点与密室奖励按轮回防重刷。

### 3.2 委托系统（`QuestData` 静态配置 + `QuestRuntime` 动态存档）
* **分类**：悬赏讨伐（`BOUNTY`）、迷宫勘测（`SURVEY`）、人物羁绊（`CHARACTER`）、主线（`MAIN`）。
* **时间演化**：通过 `GameState.advance_days(n)` 发出 `EventBus.days_advanced(n)`，由 `QuestManager` 统一扣减 `days_left`。归零时按 `ExpireAction` 执行：
  * `FAIL`：写入 `fail_flags` 并标记失败。
  * `EVOLVE`：过期后自动激活 `evolve_to_quest_id`（例如“未及时讨伐 → 演变为村庄遭袭防御战”）。
  * `PERSIST`：无期限委托（`duration_days == 0`），不随天数过期。

### 3.3 轮回与继承隔离（`CycleStateData`）
| 区域 | 字段 | 轮回重置行为 |
| :--- | :--- | :--- |
| **跨轮回继承区（Meta Progression）** | `cycle_number`、`unlocked_endings`、`permanent_flags`、`building_levels`、`hero_bond_levels`、`legacy_tokens`、`legacy_progress`、`carried_item_ids`、`protagonist_job_id`、`talent_points`、`unlocked_talents` | **永不清空**，`cycle_number + 1`，字典执行深拷贝；新轮回 `talent_points + 2` |
| **当前轮回状态区（Cycle Local）** | `current_day`、`gold`、`reputation`、`world_flags`、`roster_runtime`、`quest_states` | **每次轮回重置**，天数归 `1`，清空委托与当周目标记 |

> V4-08 补充：`carried_item_ids` 中增加的 `abyss_amulet` 属 **Meta**（跨轮回遗物，提供战前恢复点 +10% 回复）；`GameSession.inventory_ids`（补给药/降压香）与 `claimed_shrines` / `shrine_cycle_number`（战前恢复点每轮回一次守卫）属 **Cycle Local**，随 `session.json` 侧车保存并在新轮回重置。

> V4-09 补充：队伍 HP/CP/stress 同属 **Cycle Local**——新轮回由 `CycleSummary._on_start_next_cycle()` 调用 `GameSession.reset_roster_for_new_cycle()` 重置为满 HP、`CP = STARTING_CP (20)`、`stress = 0`（保留已学天赋带来的 `max_hp`/`atk` 加成），不再继承上一轮回 Boss 战后的残值。

> V4-10 补充：`legacy_progress`（0..19，已折算但不足 1 枚遗产代币的声望余数）属 **Meta**——`FacilitySystem.settle_reputation_inheritance()` 在轮回结算时写入、`CycleManager.start_next_cycle()` 结转并 clamp；`SaveManager.validate_state()` 拒绝越界值（`invalid_legacy_progress`）。旧存档缺省 0，兼容。

> V4-01 补充：溟月（`hero_2`）的临时「示弱认错」态（`tide_weak_rounds` / `tide_apology_state` / `tide_apology_reason`）与 `tide_last_cp_spent` 属 **Cycle Local**——写入 `session.json` 战斗侧车并在 `apply_session_snapshot` 恢复，进入新轮回由 `CycleSummary` 调用 `TideResonanceSystem.reset_cycle_local(session.roster)` 清空，营地休整/撤离止损同样清除；`hero_bond_levels["hero_2"]`（溟月羁绊等级，营地休整 `+1`，上限 Lv.5，Lv.3 解锁「共鸣残响」）属 **Meta**，跨轮回保留。

---

## 四、 Godot 4 MVP 目录结构

```text
res://
├── AGENTS.md                       # AI 协作规范、命名约定与 WorkBuddy 门禁约束
├── autoload/                       # 全局单例：EventBus / GameState / QuestManager / CycleManager / SaveManager / AudioManager（音频表现层）
│   ├── EventBus.gd                 # days_advanced / battle_ended / cycle_started / combat_event / quest_completed / quest_evolved / boss_announced / shrine_restored / item_used
│   ├── GameState.gd                # CycleStateData 持有者与天数推进
│   ├── CycleManager.gd             # 轮回结算、重置、继承隔离
│   └── QuestManager.gd             # 委托接取、倒计时监听、演化与叙事事件发出
├── data/skills/mvp_skills.json     # 技能静态配置源（由脚本批量导成 .tres）
├── data/encounters/encounters.json # V4-02 普通遭遇配置表（敌人 + 地形）
├── scripts/
│   ├── resources/                  # QuestData.gd / CycleStateData.gd / SkillData.gd / QuestCatalog.gd（委托模板单一源）
│   ├── combat/                     # ATQueue.gd / GridBoard.gd / CombatResolver.gd / EncounterTable.gd / PartyFormation.gd / EnemyIntentSystem.gd（纯 RefCounted）
│   ├── dungeon/                    # LightSystem.gd / CampResolver.gd / RouteTemplates.gd / ItemCatalog.gd（纯 RefCounted）
│   └── ui/                         # GameSession.gd / BattleScene.gd、TownHub.gd（瘦身为委托层）/ BattlePreviewController.gd / BattleFXLayer.gd / TownHubHud.gd / TownHubInterior.gd / TownHubPanels.gd / UiTheme.gd / UnitView.gd / ATBar.gd / DungeonMap.gd / CampView.gd
├── scenes/                         # 按“大循环层”隔离：main / town / dungeon / battle / cycle
├── tools/                          # import_skills.gd / balance_sim.gd / test_combat_headless.gd / test_v408_route_items_headless.gd / test_v409_full_cycle_headless.gd / test_v410_headless.gd / test_v413_intercity_headless.gd
├── docs/                           # DESIGN_DOC.md / CHARACTER_MINGYUE.md / WORKBUDDY_TASK_LEDGER.md
├── run_headless_checks.sh          # 一键无头门禁（26 步；位掩码见脚本尾部说明）
└── run_game.sh / run_game.cmd      # 一键启动真机窗口（Git Bash / Windows 双击；GODOT_BIN 可覆盖）
```

---

## 五、 MVP 开发里程碑（T-01 ~ T-12）

1. **M0 · 基建与无头门禁（T-01 ~ T-03）**：`AGENTS.md`、Autoload 注册、`SkillData.gd` + 技能导表、`run_headless_checks.sh` 返回 `0`。
2. **M1 · AT 网格战斗内核（T-04 ~ T-06）**：`ATQueue.gd`、`GridBoard.gd`、`CombatResolver.gd` 通过 `test_combat_headless.gd`。
3. **M2 · 轮回与委托状态机（T-07 ~ T-08）**：`QuestData.gd`、`CycleStateData.gd` 及 4 个 Autoload 单例通过 `test_cycle_quest_headless.gd`。
4. **M3 · 单区域探索闭环（T-09 ~ T-10）**：光照与营地逻辑、`DungeonMap.tscn` / `CampView.tscn` 撤退闭环。
5. **M4 · 最小可玩表现层（T-11 ~ T-12）**：`BattleScene.tscn` / `UnitView.tscn`、据点委托板 `TownHub.tscn` / `CycleSummary.tscn`。