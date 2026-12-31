# 角色档案 · 溟月（`hero_2` · 海嗣术士）

> 本文是溟月（`hero_2`）的**武器设定**与**补给字段（`supplies_cost` / `supply_style` / `supply_fallback` / `ally_stress_relief`）契约**的唯一说明文档。
> 数据源：`data/skills/mvp_skills.json`（`companions[hero_2]` 与 4 个 `mingyue_*` 技能）→ `tools/import_skills.gd` 校验并导出 `data/skills/companions/hero_2.tres`、`data/skills/mingyue_*.tres`。
> 红线：以上字段只属于 DATA 与表现/调律层（`TideResonanceSystem.gd`、`BattleScene.gd`、`CampView.gd`），**不改 `scripts/combat/` 任何核心数学**（`ATQueue` / `GridBoard` / `CombatResolver` 公式零改动）。

---

## 一、 基础档案

| 项 | 值 |
| :--- | :--- |
| 同伴 ID / 名称 | `hero_2` / 溟月 |
| 职业定位 | `tide_sorceress` · 海嗣术士 · 共鸣控场（后排，推荐站位 `x = 0~2`，`PartyFormation` 后排） |
| 基础数值 | `max_hp 32` / `cp 20` / `stress 0` / `atk 12` / `speed 12.5`（先于凯 11.0 行动） |
| 战技（3） | `mingyue_tide_pull` 溯流牵引 · `mingyue_tide_infusion` 群潮灌注 · `mingyue_tide_stasis` 渊沫滞留 |
| 专属 S 技 | `mingyue_abyss_confluence_scraft` 归墟合流·S（100 CP / 插队 / 过载 12 / `ally_stress_relief 8`） |
| 立绘帧表 | `assets/battle/heroes/hero_2.png`（256×320 RGBA，4×5 帧，脚底锚点 `(32,54)`，站立高约 46px） |
| 核心资源 | **队伍补给（白饭）**：复用 `GameSession` 的 `supplies` / `CampResolver` / `session.json` 侧车，不新造独立资源 |
| 羁绊 | Meta `hero_bond_levels["hero_2"]`（营地休整 `+1`，上限 Lv.5；Lv.3 解锁「共鸣残响」`+8 AT` 与 2 条认错台词） |

---

## 二、 武器「潮汐汤勺杖」

### 2.1 设定与外观
- **名称**：潮汐汤勺杖（`tidal_soup_ladle`，分类 `staff`）。
- **外观**：与身高相仿的修长银制法杖——远看像嵌着深海蓝宝石的精致长法杖，近看杖头是一把带鲸鱼浮雕与微光水珠的**大号银制饭勺 / 长柄汤勺**（深圆银勺碗 + 深海蓝宝石颈饰 + 藏青缠带握把 + 细白丝带），呼应「白饭 = 队伍补给」与女仆围裙。
- **光效与状态**：补给充足（`supplies >= glow_min_supplies = 3`）时勺碗里泛饱满的蓝色潮汐微光；补给见底（`<= 1`）或进入示弱认错态（强开透支 / 读条被断 / CP 见底）时双手死死抱住空勺子缩成一团。
- **动作表现**（纯视觉设定，不影响数值与核心公式）：

| 帧行 | 表现 |
| :--- | :--- |
| `idle` 待机 | 左手提裙、右手立持汤勺杖；补给充足时勺碗泛蓝潮汐微光 |
| `run` 小跑 | 提勺小跑（进入走廊/换位/位移反应） |
| `cast` 施法 | 向前一舀甩出水波（溯流牵引）→ 高举汤勺搅出漩涡（渊沫滞留读条 / 归墟合流·S） |
| `defense` 防御 | 汤勺横挡胸前 + 潮汐护膜，微微发抖 |
| `hurt/death` 受击倒地 | 抱勺站立受击 → 失衡 → 与汤勺杖一同水平平躺 |

### 2.2 数据字段约定：`companions[].weapon`（可选对象）

在 `data/skills/mvp_skills.json` 的 `companions[]` 条目中可附带一个 `weapon` 对象；缺省 / `{}` 表示该同伴没有固定武器（如凯 `hero_1` 的武器随职业切换，不写 `weapon`）。

| 键 | 类型 | 必填 | 约束 | 说明 |
| :--- | :--- | :--- | :--- | :--- |
| `id` | string | 当 `weapon` 非空时必填 | 非空、snake_case、全表唯一 | 武器标识，如 `tidal_soup_ladle` |
| `name` | string | 当 `weapon` 非空时必填 | 非空 | 显示名，如 `潮汐汤勺杖` |
| `category` | string | 可选 | 字符串（约定 `staff` / `sword` / `bow`） | 武器类别，默认 `staff` |
| `glow_min_supplies` | int | 可选 | 非负整数 | 补给达到该值时武器泛潮汐微光（溟月 = `3`，与「补给充足」阈值一致） |
| `apology_sheet` | string | 可选 | 必须以 `res://` 开头 | 示弱认错态（抱空勺）变体帧表的预留路径，溟月为 `res://assets/battle/heroes/hero_2_apology.png`（V4-14 已入库，由 `PixelUnitSprite` 在 `tide_apology_state` 或 `tide_weak_rounds > 0` 时切换加载，格子文本同步显示「·认错」） |

**校验与导出**
- `tools/import_skills.gd`：`weapon` 必须是对象；仅允许上表 5 个键（未知键报错）；非空时必须含非空 `id`、`name`；`glow_min_supplies` 必须为非负整数；`apology_sheet` 必须以 `res://` 开头。
- 导出到 `CompanionData.weapon: Dictionary`（深拷贝写入 `data/skills/companions/<id>.tres`）。
- **不进入**运行时 `to_roster_entry()`、`session.json` 存档侧车、战斗 `unit_states` 与任何核心公式；仅作表现/状态反馈（如待机光效、认错变体贴图切换）的元数据。

**溟月示例（`data/skills/mvp_skills.json`）**
```json
"weapon": {
  "id": "tidal_soup_ladle",
  "name": "潮汐汤勺杖",
  "category": "staff",
  "glow_min_supplies": 3,
  "apology_sheet": "res://assets/battle/heroes/hero_2_apology.png"
}
```

---

## 三、 `supplies_cost` 字段约定（技能补给元数据）

以下 4 个字段挂在 `data/skills/mvp_skills.json` 的 `skills[]` 条目上，经 `SkillData.to_spec()` 进入技能 spec；规则判定在 `scripts/town/TideResonanceSystem.gd`（纯逻辑 `RefCounted`），表现层在 `BattleScene` / `CampView`。

### 3.1 字段表

| 字段 | 类型 | 默认 | 约束 | 语义 |
| :--- | :--- | :--- | :--- | :--- |
| `supplies_cost` | int | `0` | `0..2`（`import_skills.gd` 拒绝 `<0` 或 `>2`） | 施放时消耗的队伍补给数；`0` 表示不耗粮 |
| `supply_style` | string | `"strict"` | `strict` / `optional` / `overdraft` | 补给不足时的处理方式，见 3.2 |
| `supply_fallback` | object | `{}` | 仅 `optional` 可定义且必须非空；其余样式必须为空；键白名单见 3.3；值必须为标量；`supplies_cost` 若出现必须为 `0` | 降格施放的标量覆盖项 |
| `ally_stress_relief` | int | `0` | `>= 0` | 结算后对全体存活友方的固定降压；非潮汐技能必须为 `0`（`test_p2_companions` 断言） |

补充约束：
- `supply_style != "strict"` 时 `supplies_cost` 必须 `>= 1`（`optional` / `overdraft` 不能写 0 耗粮）。
- 非潮汐技能（`role_tag` 非 `tide_sorceress*`）约定 `supplies_cost = 0`、`supply_style = "strict"`、`supply_fallback = {}`、`ally_stress_relief = 0`（`test_p2_companions_headless.gd` 逐技能断言）。
- 当前 `supplies_cost` 全表上限为 `2`（溟月 S 技）；如未来需要更高耗粮，先同步修改 `import_skills.gd` 的 `SUPPLY_MAX_COST` 与本文档。

### 3.2 `supply_style` 三态矩阵

设当前队伍补给为 `s`，技能 `supplies_cost = c`，`TideResonanceSystem.prepare_skill(spec, s)` 返回 `{ allowed, spec, supplies_cost, downgraded, overdraft, style, reason }`：

| `supply_style` | 条件 | 结果 | 实际扣粮 |
| :--- | :--- | :--- | :--- |
| `strict` | 任意 `c` | `s >= c` 允许；`s < c` 拒绝（`allowed=false`，不扣 CP/不扣粮、不占行动） | `c`（允许时） |
| `optional` | `s >= c` | 正常施放（原 spec） | `c` |
| `optional` | `s < c` | 自动降格：按 `supply_fallback` 的标量键覆盖原 spec，`downgraded=true`，`supplies_cost` 归 `0`，`supply_style` 置回 `strict` | `0` |
| `overdraft` | `s >= c` | 正常施放 | `c` |
| `overdraft` | `s < c` | 仍可强开：`overdraft=true`，扣除全部余粮（`min(s, c)`），并触发 2 回合示弱认错态 | `min(s, c)` |
| `strict`（`c = 0`） | 任意 `s` | 永远允许，不耗粮 | `0` |

降格 / 透支后的示弱认错与 CP 返还等后续状态（`weak_rounds_for` / `apply_apology` / `refund_cp`）同样位于 `TideResonanceSystem`，不在本文档的字段契约内，详见 `docs/DESIGN_DOC.md` 2.4 节。

### 3.3 `supply_fallback` 白名单（`SUPPLY_FALLBACK_KEYS`）

仅允许以下 6 个标量覆盖键（`tools/import_skills.gd` 与 `docs/CHARACTER_MINGYUE.md` 同步维护）：

| 键 | 说明 |
| :--- | :--- |
| `cp_cost` | 降格后的 CP 消耗 |
| `stress_delta` | 降格后的压力变化（友方为负） |
| `delay_at` | 降格后的 AT 变化（负值为加速） |
| `haste_speed_pct` | 降格后的速度 Buff 百分比（`0` 表示无速度 Buff） |
| `haste_rounds` | 降格后的速度 Buff 回合数（`0` 表示无） |
| `supplies_cost` | 降格后的耗粮，**必须为 `0`** |

未列入白名单的键（如 `shape` / `radius` / `damage_ratio` / `allow_interrupt_queue`）一律拒绝——降格只调标量，不改几何与插队规则。

### 3.4 溟月四技能现行值

| 技能 | `cp_cost` | `supplies_cost` | `supply_style` | `ally_stress_relief` | `supply_fallback` |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 溯流牵引 `mingyue_tide_pull` 战技 | 20 | 0 | `strict` | 0 | `{}` |
| 群潮灌注 `mingyue_tide_infusion` 战技 | 25 | 1 | `optional` | 0 | `cp_cost 15` / `stress_delta -6` / `delay_at -8.0` / `haste_speed_pct 0.0` / `haste_rounds 0` / `supplies_cost 0` |
| 渊沫滞留 `mingyue_tide_stasis` 战技 | 30 | 1 | `strict` | 0 | `{}` |
| 归墟合流·S `mingyue_abyss_confluence_scraft` S 技 | 100 | 2 | `overdraft` | 8 | `{}` |

示例：群潮灌注满值效果（降压 14、`+18 AT`、`+12%` 速度 1 回合）与降格效果（15 CP、降压 6、`+8 AT`、无速度、耗粮 0）的差异全部由 `supply_fallback` 覆盖项表达；S 技在补给 0 时仍可强开（`overdraft`、扣 0 粮）并触发示弱认错。

---

## 四、 校验、运行时落点与验证命令

| 环节 | 文件 | 职责 |
| :--- | :--- | :--- |
| 数据唯一源 | `data/skills/mvp_skills.json` | `companions[hero_2].weapon` 与 4 个技能的补给字段 |
| Schema 校验 + 导出 | `tools/import_skills.gd` | `SUPPLY_MAX_COST=2`、`SUPPLY_STYLES`、`SUPPLY_FALLBACK_KEYS`、`WEAPON_KEYS`；写入 `CompanionData.weapon` / `SkillData` 字段 |
| 资源模板 | `scripts/resources/CompanionData.gd`、`SkillData.gd` | `@export var weapon: Dictionary`、`supplies_cost` / `supply_style` / `supply_fallback` / `ally_stress_relief` |
| 运行时规则（纯逻辑） | `scripts/town/TideResonanceSystem.gd` | `prepare_skill` 校验 / 降格 / 透支；不触碰 `scripts/combat/` |
| 表现层 | `scripts/ui/BattleScene.gd`、`CampView.gd` | 技能按钮「/ 粮N」「→应急降格」、扣粮、认错飘字、武器光效/变体读取点 |
| 回归断言 | `tools/test_p2_companions_headless.gd` | 武器元数据 5 键 + 导出 + 不进 roster；`supplies_cost` 0..2、三态、fallback 白名单与 `supplies_cost=0` |

**修改字段后的固定流程**
```bash
# 1) 只改 data/skills/mvp_skills.json，然后重新导表
GODOT_BIN="C:/Users/Z/AppData/Local/WorkBuddy-Apps/Godot4.7.2/godot.cmd" "$GODOT_BIN" --headless --path D:/code/kays-adv --script res://tools/import_skills.gd
# 2) 全量门禁（22 步，期望 combined_exit_code=0、无 SCRIPT ERROR）
GODOT_BIN="C:/Users/Z/AppData/Local/WorkBuddy-Apps/Godot4.7.2/godot.cmd" ./run_headless_checks.sh
```
