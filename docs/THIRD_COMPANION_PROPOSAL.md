# 第 3 名同伴设计提案：`hero_3` 燧星（磁暴游斗 · 击退延迟控场）

> 状态：**提案（未实施，属后续独立批次）**。本批（V4-16/V4-17）只交付本设计文档，不改 `mvp_skills.json`、不导出 `.tres`、不加入 `hero_3.png`，也不改锁定双人队的测试。
> 所有参数均对照现有代码核对：`tools/import_skills.gd`（同伴与 S-Craft 硬校验）、`scripts/resources/SkillData.gd` / `CompanionData.gd`、`scripts/combat/CombatResolver.gd` / `ATQueue.gd` / `GridBoard.gd` / `PartyFormation.gd`、`scripts/ui/BattleScene.gd` / `GameSession.gd` / `PixelUnitSprite.gd` / `PartySpriteStrip.gd`。

---

## 1. 定位与现有队伍差异

### 1.1 现有阵容与机制锚点
- **凯（`hero_1`，主角，三职业切换）**：
  - 战士 `warrior`（`vanguard_breaker`）：HP 44 / ATK 13 / SPD 11.0，前排破甲（单点推 1 + 延迟、直线贯穿、十字推 2）。
  - 法师 `mage`（`job_mage`）：HP 36 / ATK 15 / SPD 12.0，十字霜环延迟、菱形星爆与团队护盾稳压。
  - 弓手 `archer`（`job_archer`）：HP 38 / ATK 12 / SPD 14.0，直线远射、单体钩索拉 `-2` 格、疾风引弦团队提速。
- **溟月（`hero_2`，海嗣术士 `tide_sorceress`）**：HP 32 / ATK 12 / SPD 12.5，`role` 在 `PartyFormation.BACKLINE_ROLES` 中，固定后排开局；核心绑定**队伍补给（白饭）**：溯流牵引拉拽对齐撞墙、群潮灌注耗粮降压提速（可缺粮降格）、渊沫滞留耗粮读条压制；S 技「归墟合流·S」`supplies_cost: 2 / overdraft`，缺粮强开会进入 2 回合示弱认错态（`weak` 承伤放大）。

### 1.2 `hero_3` 提案定位
- **名字（暂定）**：燧星（`hero_3`），称号「磁暴游斗 · 击退延迟」。
- **职业 `role`**：`&"spark_duelist"`，`role_label`：`"磁暴游斗"`。
  - `spark_duelist` **不在** `PartyFormation.BACKLINE_ROLES`（`tide_sorceress/caster/support/healer/ranged`）中，因此 `PartyFormation.is_backline()` 判定为前排，无需给 `CompanionData` 增加新字段（`CompanionData.to_roster_entry()` 也不会透传额外键）。
- **三人三角差异**：
  1. **站位互补**：`hero_3` 作为第二前排（侧翼游斗位）填补凯切法师/弓手或溟月固定后排时前排厚度不足的缺口，并把敌人向墙边或己方火力线驱赶。
  2. **控制手段互补**：凯主打「直线贯穿 / 钩索拉拽 / 重推撞墙」，溟月主打「补给绑定的潮汐拉扯与读条压制」，燧星主打**不耗补给的「磁极拉拽 + 十字眩晕打断 + 范围推撞延迟」**。
  3. **资源互补**：4 个技能全部 `supplies_cost: 0`（`supply_style: "strict"`、`supply_fallback: {}`），**不与溟月争夺队伍补给（白饭）**，形成「溟月吃补给换强控与降压、燧星零耗粮靠 CP 循环与站位打断」的分工。不新增独立能量条等私有资源，复用现有 `cp` / `stress` / `delay_at` / `push_distance` / `stun` 字段。
- **风险与克制**：自身压力手段少、群体稳压交给溟月与城邦整备；控制受既有反无限控制规则约束——
  - `ATQueue.MAX_DELAY_PER_TARGET = 2`：同一目标整场战斗最多被正向 `delay_at` 延迟 **2 次**，之后返回 `delay_capped`（`delay_at < 0` 走 Haste 加速，不受此上限）。
  - 击退/拉拽打断：`CombatResolver` 在实际位移 `moved_tiles >= interrupt_on_knockback_tiles`（默认 2）或撞墙（`hit_wall`）时把 `queue_knock` 提到 `>=2`，或 `stun == true` 时调用 `at_queue.cancel_cast_if_needed(...)` 取消读条，并给攻击者回 10 CP（`cast_interrupted`）。
  - 对敌 `stress_delta` 实际结算：`CombatResolver` 对非同一阵营目标额外 `+8`（`stress_gain = stress_delta + 8`），下表「对敌实加压力」已计入该 `+8`（再乘光照 `enemy_stress_mult` 四舍五入）。

---

## 2. 基础属性与编队落点

### 2.1 `companions[]` 条目（可直接并入 `mvp_skills.json`）

```json
{
  "id": "hero_3",
  "name": "燧星",
  "role": "spark_duelist",
  "role_label": "磁暴游斗",
  "hp": 40,
  "max_hp": 40,
  "cp": 20,
  "stress": 0,
  "atk": 13,
  "speed": 12.0,
  "skill_ids": ["sui_arc_lunge", "sui_magnet_hook", "sui_overload_ring"],
  "s_craft_id": "sui_thunder_verdict_scraft",
  "notes": "磁暴游斗：电光突刺直线推2打断，磁极回钩单体拉2聚怪，环流震爆十字眩晕打断读条；全程0补给消耗，不与溟月争粮。S技霆罚天坠·S为100 CP插队菱形2倍率爆发+推2+延迟30，自付12点过载压力。定位前排侧翼，补凯三职业与溟月后排补给控场之间的中前排控制位。"
}
```

> 说明：`hp` 仅作文档/JSON 语义标注，导出器读取 `max_hp` 写入 `CompanionData.max_hp`，运行时 `to_roster_entry()` 令 `hp = max_hp`。`weapon` 为可选字段；本提案不挂专属发光/认错立绘，故省略 `weapon`（或只填 `id/name/category` 等白名单键，键集合受 `WEAPON_KEYS` 限制）。

### 2.2 开局落点（`PartyFormation.assign_cells` 自动推导）
- 前排排序规则：`is_backline == false` 优先，组内按 `max_hp` 降序（同 HP 按 roster 下标），落点依次尝试 `FRONT_ORDER = [(1,1), (1,0), (1,2)]`；后排溟月走 `BACK_ORDER = [(0,1), (0,0), (0,2)]`。
- 典型三人组合：
  - 凯（战士，HP 44）+ 溟月 + 燧星（HP 40）：凯 `(1,1)`、燧星 `(1,0)`、溟月 `(0,1)`。
  - 凯（弓手 HP 38 或法师 HP 36）+ 溟月 + 燧星（HP 40）：燧星 HP 最高成为主坦拿 `(1,1)`，凯 `(1,0)`，溟月 `(0,1)`。
- 若偏好固定 `(1,0)` 侧翼位而不抢 `(1,1)`，可将 `max_hp` 降到 `36` 以下（如 `36` 与弓手并列时靠 roster 文件名顺序：`hero_1` 先于 `hero_3`，凯仍排前）。本提案推荐 `max_hp = 40`，保留「辅助前排/副坦」弹性。

---

## 3. 战技 3 个 + S 技 1 个参数草案

### 3.1 汇总表

| 字段 | 战技1 `sui_arc_lunge`（电光突刺） | 战技2 `sui_magnet_hook`（磁极回钩） | 战技3 `sui_overload_ring`（环流震爆） | S 技 `sui_thunder_verdict_scraft`（霆罚天坠·S） |
| --- | --- | --- | --- | --- |
| `kind` | `skill` | `skill` | `skill` | `s_craft` |
| `role_tag` | `spark_duelist` | `spark_duelist_control` | `spark_duelist` | `spark_duelist` |
| `cp_cost` | 20 | 25 | 30 | **100** |
| `cp_gain_on_hit` | 10 | 10 | 5 | 0 |
| `damage_ratio` | 1.25 | 1.10 | 1.15 | 2.35 |
| `stress_delta` | 2（对敌实加 10） | 0（对敌实加 8） | 4（对敌实加 12） | 12（对敌实加 20） |
| `overload_stress` | 0 | 0 | 0 | **12**（加在释放者自身） |
| `shape` / `radius` | `line` / 2 | `single` / 1 | `cross` / 1 | `diamond` / 2 |
| `push_distance` | **2**（沿攻击方向推 2） | **-2**（向自身拉近至多 2） | 0 | **2**（范围推撞 2 格） |
| `delay_at` | 15.0 | 10.0 | 20.0 | 30.0 |
| `stun` | false | false | **true**（取消读条打断） | false |
| `haste_speed_pct` / `haste_rounds` | 0.0 / 0 | 0.0 / 0 | 0.0 / 0 | 0.0 / 0 |
| `friendly_fire` / `ally_only` | false / false | false / false | false / false | false / false |
| `cast_time_at` | 0.0 | 0.0 | 0.0 | 0.0 |
| `interrupt_on_knockback_tiles` | 2 | 2 | 2 | 2 |
| `allow_interrupt_queue` | false | false | false | **true** |
| `supplies_cost` | 0 | 0 | 0 | 0 |
| `supply_style` / `supply_fallback` | `strict` / `{}` | `strict` / `{}` | `strict` / `{}` | `strict` / `{}` |
| `ally_stress_relief` | 0 | 0 | 0 | 0 |

补充规则说明：
- **CP 循环**：`cp_gain_on_hit` 命中后回复（打断读条另由 `CombatResolver` 额外奖励 10 CP）；开局 `cp = 20`（与 `GameSession.STARTING_CP`、溟月一致），战技1可开局直放，约 2~3 次行动攒满 100 CP。`MAX_CP = 100` 封顶。
- **S 技插队与上限**：`cp_cost = 100`、`allow_interrupt_queue = true`、`overload_stress = 12` 满足 `import_skills.gd` 与 `test_p2_companions` 的 S-Craft 契约（同时所有未分配的 `s_craft` 会被导入器以 `S-Craft ... is not assigned` 拒绝，因此必须挂在 `hero_3.s_craft_id` 上）。`overload_stress` 在结算时由 `CombatResolver` 施加到**攻击者自身**压力（+12，压力到 100 触发压力崩溃结算，见 `CombatResolver`）。调用方（`BattleScene`）仍需先检查 `cp >= 100` 与每轮插队次数上限后再调 `ATQueue.request_s_craft_interrupt()`。
- **AoE 权重**：`GridBoard.get_aoe_cells` 中 `line`/`cross` 主格权重 `1.0`、溅射格 `0.65`；`diamond` 按半径菱形格结算（具体权重由 `GridBoard` 常量决定，不另写新公式）。

### 3.2 `skills[]` 条目（4 段 JSON，可直接并入 `mvp_skills.json`）

```json
[
  {
    "id": "sui_arc_lunge",
    "name": "电光突刺",
    "kind": "skill",
    "role_tag": "spark_duelist",
    "cp_cost": 20,
    "cp_gain_on_hit": 10,
    "damage_ratio": 1.25,
    "stress_delta": 2,
    "overload_stress": 0,
    "shape": "line",
    "radius": 2,
    "push_distance": 2,
    "delay_at": 15.0,
    "haste_speed_pct": 0.0,
    "haste_rounds": 0,
    "stun": false,
    "friendly_fire": false,
    "ally_only": false,
    "cast_time_at": 0.0,
    "interrupt_on_knockback_tiles": 2,
    "allow_interrupt_queue": false,
    "supplies_cost": 0,
    "supply_style": "strict",
    "ally_stress_relief": 0,
    "notes": "燧星战技1：直线2格磁暴突刺（后续格权重0.65），推2格并延迟15 AT；位移达到2格或撞墙可打断敌方读条，全程0补给。"
  },
  {
    "id": "sui_magnet_hook",
    "name": "磁极回钩",
    "kind": "skill",
    "role_tag": "spark_duelist_control",
    "cp_cost": 25,
    "cp_gain_on_hit": 10,
    "damage_ratio": 1.10,
    "stress_delta": 0,
    "overload_stress": 0,
    "shape": "single",
    "radius": 1,
    "push_distance": -2,
    "delay_at": 10.0,
    "haste_speed_pct": 0.0,
    "haste_rounds": 0,
    "stun": false,
    "friendly_fire": false,
    "ally_only": false,
    "cast_time_at": 0.0,
    "interrupt_on_knockback_tiles": 2,
    "allow_interrupt_queue": false,
    "supplies_cost": 0,
    "supply_style": "strict",
    "ally_stress_relief": 0,
    "notes": "燧星战技2：单体磁极牵引（push_distance -2）向自身拉近至多2格并延迟10 AT，便于把后排弓手/咒术师拖入前线集火或制造撞墙；实际位移足够或撞墙可打断读条。"
  },
  {
    "id": "sui_overload_ring",
    "name": "环流震爆",
    "kind": "skill",
    "role_tag": "spark_duelist",
    "cp_cost": 30,
    "cp_gain_on_hit": 5,
    "damage_ratio": 1.15,
    "stress_delta": 4,
    "overload_stress": 0,
    "shape": "cross",
    "radius": 1,
    "push_distance": 0,
    "delay_at": 20.0,
    "haste_speed_pct": 0.0,
    "haste_rounds": 0,
    "stun": true,
    "friendly_fire": false,
    "ally_only": false,
    "cast_time_at": 0.0,
    "interrupt_on_knockback_tiles": 2,
    "allow_interrupt_queue": false,
    "supplies_cost": 0,
    "supply_style": "strict",
    "ally_stress_relief": 0,
    "notes": "燧星战技3：十字半径1范围震爆，stun=true触发即时读条打断判定并延迟20 AT，对敌附带12点压力（4+8）；不靠位移也能打断贴脸读条。"
  },
  {
    "id": "sui_thunder_verdict_scraft",
    "name": "霆罚天坠·S",
    "kind": "s_craft",
    "role_tag": "spark_duelist",
    "cp_cost": 100,
    "cp_gain_on_hit": 0,
    "damage_ratio": 2.35,
    "stress_delta": 12,
    "overload_stress": 12,
    "shape": "diamond",
    "radius": 2,
    "push_distance": 2,
    "delay_at": 30.0,
    "haste_speed_pct": 0.0,
    "haste_rounds": 0,
    "stun": false,
    "friendly_fire": false,
    "ally_only": false,
    "cast_time_at": 0.0,
    "interrupt_on_knockback_tiles": 2,
    "allow_interrupt_queue": true,
    "supplies_cost": 0,
    "supply_style": "strict",
    "ally_stress_relief": 0,
    "notes": "燧星专属S技：100 CP插队释放，菱形半径2大范围2.35倍爆发并推2格、延迟30 AT；范围推撞/撞墙可群体打断读条。释放者自付12点过载压力（overload_stress），全程0补给。"
  }
]
```

---

## 4. 立绘与像素帧表规格

| 项目 | 规格 |
| --- | --- |
| 文件路径 | `assets/battle/heroes/hero_3.png`（仓库相对路径，位于项目根目录下的英雄立绘目录中；本批尚未生成该文件） |
| 逻辑路径解析 | `PixelUnitSprite.sheet_path_for(&"hero_3")` 通过 `HERO_SHEET_PATH = "res://assets/battle/heroes/%s.png"` 自动得到 `res://assets/battle/heroes/hero_3.png`，`sheet_path_for_unit` 对非 `hero_1` 单位直接走该默认路径，**无需改 `PixelUnitSprite.gd`** |
| 画布尺寸 | **256 × 320 px**，RGBA PNG（含透明 alpha 通道），4 列 × 5 行，每帧 **64 × 64 px** |
| 行布局（与 `PixelUnitSprite` 及 `test_o01` 行映射一致） | row 0 `idle`（待机，可 4 帧循环）、row 1 `run`（移动/突进步）、row 2 `attack`/`cast` 共用、row 3 `defense`（防御/格挡）、row 4 `hurt-death`（受击→倒地定格） |
| 脚底锚点 | 每帧 **(32, 54)**（`PixelUnitSprite.FEET_Y = 54.0`、`PartySpriteStrip.STRIP_FOOT_ANCHOR = Vector2(32.0, 54.0)`），脚底阴影不随受击偏移 |
| 抠图与透明规范 | 透明底、四角 `(2,2)/(61,2)/(2,61)/(61,61)` alpha `< 0.05`；无残留绿幕边（参考 `test_v404_art` 的色度绿边标准：`g - max(r,b) <= 0.16`，边缘 alpha 过渡干净）；`fimg.get_used_rect()` 可见高度建议 `>= 40`、宽度 `>= 20` |
| 采样与导入 | 项目默认 `rendering/textures/canvas_textures/default_texture_filter = 0`（Nearest），`Sprite2D` 使用 `hframes=4`、`vframes=5`、`TEXTURE_FILTER_NEAREST`；不另做整数倍以外缩放（舞台默认 `pixel_scale = 1.0`） |
| 特殊状态图 | `hero_3` **不需要** `hero_2_apology.png`：`PixelUnitSprite.apology_sheet_for_unit` 仅特判 `hero_2`，燧星无示弱认错机制；缺粮强开逻辑也不触发（`supplies_cost = 0`） |

---

## 5. 三步接入流程（后续实施批次执行）

> 当前导入器与运行时已经支持任意数量同伴与动态编队，标准接入只需「改 JSON → 跑导入器 → 放 PNG」三步，无需修改战斗核心或 `.tscn`。

### 第 1 步：编辑 `data/skills/mvp_skills.json`（唯一 authoring 源）
1. 在 `companions` 数组追加上文 `hero_3` 对象（不改动 `hero_1` / `hero_2` 与 `job_classes` 既有条目）。
   - 导入器硬性约束：`skill_ids` 必须恰好 **3** 个且都存在于 `skills`、不能为 `kind == "s_craft"`；`s_craft_id` 非空、唯一（不能被其他同伴或 `job_classes` 复用，除非整套路技能完全镜像该同伴的复用特例）、对应技能 `kind == "s_craft"`。
   - S-Craft 必须 `cp_cost == 100`、`allow_interrupt_queue == true`、`overload_stress > 0`；并且每个 `kind == "s_craft"` 的技能都必须被某个同伴或职业认领，否则报 `is not assigned`。
2. 在 `skills` 数组追加上文 4 个技能对象（不改动溟月契约字段，因为导入器 `validate_mingyue_doc_contract` 只锁定 `hero_2.weapon` 与溟月 4 技能的指定字段，新增 `hero_3` 不影响它）。
   - 补给字段约束：`supplies_cost` 范围 `0..2`；`supply_style` 只能是 `strict/optional/overdraft`；非 `strict` 时要求 `supplies_cost > 0`；`supply_fallback` 只允许 `SUPPLY_FALLBACK_KEYS` 内的标量键，且 `optional` 必须非空、非 `optional` 必须为空 `{}`；若 `supply_fallback` 带 `supplies_cost` 必须为 `0`。
   - 若未来要新增 `SkillData` 之外的字段，按 `AGENTS.md` 需同批更新 JSON 与 `scripts/resources/SkillData.gd`（或 `CompanionData.gd`）的 `@export` 属性及 `to_spec()`；本提案全部使用现有字段，**无需改 Resource 脚本**。

### 第 2 步：运行导入器自动导出 `.tres` 并清理孤儿
- 在项目根用 Godot 4.7.2 执行（本批任务按要求未运行）：
  ```
  godot.cmd --headless --path "D:/code/kays-adv" --script res://tools/import_skills.gd
  ```
- `tools/import_skills.gd` 行为：
  - 在**所有 schema 校验全部通过后**，写出 4 个 `data/skills/sui_*.tres`（含 S 技 `.tres` 共 4 个新技能文件，总数 `16 → 20`）与 `data/skills/companions/hero_3.tres`（同伴 `.tres` 数 `2 → 3`）。
  - `_cleanup_stale_tres` 清理 `data/skills/` 与 `data/skills/companions/` 中不在本次写入清单里的陈旧 `.tres`（孤儿资源自动移除；若某项校验失败会提前 `return 1`，不会误删旧资源）。
  - **禁止手改 `.tres` 文本**（`AGENTS.md` 规则）；导入后确认日志打印 `Imported 20 skills and 3 companions ...`。
  - 若导入环境新增了未 `.import` 的 PNG，正常编辑器打开或一次标准资源导入流程会生成 `hero_3.png.import`（本批严禁运行 `--import`）。

### 第 3 步：放入 `hero_3.png`，自动加载 roster 与战斗编队上场
- 将符合规格的 `hero_3.png` 放到 `assets/battle/heroes/hero_3.png`。
- 运行时链路（均已存在，零场景改动）：
  1. `GameSession._init_roster()` 扫描 `res://data/skills/companions/` 下所有 `.tres` 并按文件名排序（`hero_1.tres`、`hero_2.tres`、`hero_3.tres`），调用 `CompanionData.to_roster_entry()` 入队，再把 `hero_1` 提到队首（因此三人顺序为 `hero_1, hero_2, hero_3`；职业天赋同步 `apply_job_talents` 只作用于 `hero_1`）。
  2. `BattleScene` 初始化遍历 `session.roster` 构建 `unit_states`（叠加锻造 `forge_atk` 增益），调用 `PartyFormation.assign_cells(session.roster)` 分配站位，跳过 HP≤0 的倒地成员后 `board.place_unit` 与 `at_queue.register_unit`；`unit_states`、仪表盘行、技能按钮与 S 技列表均按 `roster` 动态生成。普通战与 Boss 战按 `session.roster.size()` 调 `EncounterTable.apply_scaling_to_units/boss` 做人数缩放。
  3. `PixelUnitSprite` 通过 `sheet_path_for_unit` 找到 `hero_3.png` 并建 4×5 像素舞台；`PartySpriteStrip` 按 `roster` 动态增减 `Stage_hero_3` 并更新宽度（3 人宽度约 `3*64+2*2 = 196px`，右上角 header 内可容纳）。
  4. 存档侧车 `SaveManager.capture_session_snapshot` 遍历 `session.roster` 保存每人的 `id/hp/cp/stress/tide_*`；`apply_session_snapshot` 按 `id` 匹配回写，因此旧档（只有 2 行 `hero_1/hero_2`）载入时 `hero_3` 保持模板默认满状态，新档三人行都能恢复。

---

## 6. 接入时必须同步更新的既有测试与平衡清单

以下测试当前**硬编码了 2 人队 / 16 技能 / 移除 `hero_3` 的契约**，因此在它们更新并通过前，**第 3 人接入必须作为独立批次执行**（不能塞进 V4-16/V4-17 这种限定白名单的小批次里）：

| 文件 | 当前锁死断言（核对位置/内容） | 接入 `hero_3` 时需调整为 |
| --- | --- | --- |
| `tools/test_p2_companions_headless.gd` | `REMOVED_COMPANIONS := ["hero_3", "hero_4"]` 并要求对应 `.tres` 不存在；`companions.size() == 2`；技能 `catalog.size() == 16`；6 个战技去重（2×3）；`session.roster.size() == 2`；`battle_catalog.size() == 16`；`live_states` 不含 `hero_3` 且 `board.get_unit_cell(&"hero_3") == (-1,-1)`；sidecar `snap_rows.size() == 2` | 从 `REMOVED_COMPANIONS` 移除 `hero_3`（仅留 `hero_4` 或改为未知 id），验证 `hero_3.tres` 存在且字段符合本提案；人数 `2→3`、技能 `16→20`、战技 `6→9`、棋盘存在 `hero_3` 且站位符合 `PartyFormation` 规则、sidecar `snap_rows.size() == 3`；补 `hero_3` 4 个技能的纯逻辑与 S 技契约断言 |
| `tools/test_o01_visual_headless.gd` | `camp._party_box.get_child_count() == 2`；战斗 `roster_box.get_child_count() == 5`、`roster_rows.size() == 5`（2 友 + 3 敌）；小队条位置与脚底基线检查 | 营地 3 行、战斗 6 行（3 友 + 3 敌）及 `roster_rows.size() == 6`（注意具体遭遇敌人数量随 `pending_encounter_id` 变，按实际敌人数算）；复测 3 人 `PartySpriteStrip` 仍在右上角（`position.x > 900`）且所有屏 1280×720 不溢出 |
| `tools/test_v409_full_cycle_headless.gd` | `session.roster.size() == 2`；`roster[0] max_hp 44`、`roster[1] max_hp 32`；战斗自动通关与血量期望；营地 `_mode_label` 含「双人互动」；城镇满日志 `_layout_overflow` | 改为 3 人队（`roster[2]` 为 `hero_3`，`max_hp 40`）；重算战斗胜率/血量和全流程掉落或回合期望；核对营地三人互动文案与模式标签（依赖 `CampResolver`/`CampView` 对 3 人模式的支持，若未实现需在该批次一并定案） |
| `tools/test_v403_balance_headless.gd` | `session.roster.size() == 2` 多处；战斗 `unit_states.size() == 5`、Boss 战 `5`（2 英雄 + Boss + 2 小兵）、`roster_rows.size() == 5`；`EncounterTable.scaling_for(3).party_size == 2`（3 人回退到双人档） | 重新设计 3 人队基准：`data/encounters/encounters.json` 的 `party_scaling` 目前只有 `solo` 与 `duo` 两档，`party_size == 3` 现回落到 `duo`（等于 3 人打 2 人强度敌人，明显偏简单）。需决定新增 `trio` 缩放档或明确固定系数，并同步更新 `scaling_for(3)` 断言、场上单位数（3 友 + 敌数）与 Boss 曲线 |
| `tools/test_t20_content_headless.gd` | `data/skills/` 下 `tres_count == 16`；战斗断言 `states` 含 `hero_1/hero_2` 且不含 `hero_4` | `tres_count` 改为 `20`；保留 `not states.has(&"hero_4")` 即可，另核对涉及队伍人数/战力的关卡进度断言 |
| `tools/test_v406_camp_dialogue_headless.gd` / `test_save_headless.gd` / `test_ui_playthrough_headless.gd` / `test_p0_wiring_feedback_headless.gd` | 营地 `role_lines` 角色组合与双人对话分支假设；侧车 `roster` 行数与读取后 HP/CP 断言；UI 流程自动战斗/营地步数断言 | 逐一回归（本批 `test_save` 不锁同伴 `.tres` 数量，但若断言固定 `roster.size()` 或默认侧车行数需适配为 `roster.size()`）；`CampResolver` 对 `role == "spark_duelist"` 的营地台词池兜底需在接入批次确认不报错且有专属台词 |

### 数值与工具复核
- `tools/balance_sim.gd` 当前 `setups` 只有 `solo:<job>` 与 `duo:<job>+mingyue` 两组 6 个配置；接入 `hero_3` 的批次应新增 `trio:<job>+mingyue+sui` 配置，用修正后的 `win%` 与 `avgHp` 列重新跑矩阵和 `mode=run`，校准 3 人队强度后再定稿 `party_scaling` 第三档。
- 本提案定位与数值为**首版可执行草案**：接入后重点观察「十字眩晕打断（`stun`）+ 多段位移打断」是否令敌人读条（如咒术师/守望者技能）失效过强，必要时优先把 `sui_overload_ring` 的 `delay_at` 从 `20` 降到 `10` 或取消 `delay_at` 保留纯眩晕打断，把延迟名额留给 S 技。
