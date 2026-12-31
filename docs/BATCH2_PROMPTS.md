# BATCH 2 生图 Prompt 清单（第二批美术资产）

> 编写日期：2026-12-31 · Agent-AssetsV2
> 适用范围：第二批生图执行者、绿幕抠图/后处理执行者、后续运行时挂接负责人。
> 本文件只做规划与提示词交付，**不创建资产 PNG、不改脚本、不改 JSON、不运行 Godot `--import`**。
> 风格基线：仓库内已确认**不存在** `docs/MINGYUE_NANOBANANA_PROMPTS.md` 或任何 `*PROMPT*` 文档；本手册沿用仓库台账与设定文档中的 Nano Banana 纯绿幕帧表经验（`docs/V0_4_TASK_LEDGER.md` V4-04/V4-14、`docs/CHARACTER_MINGYUE.md`）以及 `tools/chroma_key_nearest_overnight.py` 的「边界泛洪软抠绿 + 软 alpha + 预乘缩放」口径。

---

## 0. 路径与命名红线（先读再出图）

1. **禁止把非帧表 PNG 放进 `assets/battle/heroes/` 根目录**：`tools/verify_assets_overnight.py` 会 glob 该目录下全部 `*.png` 并按 256×320 帧表校验，放入 256×320 以外的半身像会直接造成既有校验 FAIL；同时 `PixelUnitSprite.HERO_SHEET_PATH`（`scripts/ui/PixelUnitSprite.gd:25`）把 `<unit_id>.png` 解析为战斗帧表。
2. **禁止把天赋图标放进 `assets/dungeon/icons/`**：该目录是迷宫路线卡片 24×24 节点图标（`scripts/ui/DungeonMap.gd:15,259-273` `ICON_DIR` / `NODE_ICON_FILES`），语义与显示尺寸都不同。
3. **不要用半身像覆盖 `assets/dungeon/portraits/hero_1.png` 或 `mingyue.png`**：这两张 128×128 头像已由 `_party_portrait_row` 以 34×34 缩略图显示（`DungeonMap.gd:300-326`），测试 `tools/test_v413_intercity_headless.gd:261-265` 锁定路径。战斗半身像使用新的独立目录。
4. 当前三个规划目录均已核实**不存在**（`ls` 确认），因此在本文全部标注为 **「规划路径，需后续批次挂接」**。先出图入库、再由对应表现层负责人接线；不要为对齐早期占位文档去移动 `assets/dungeon/` 下已接线资产。
5. **绿幕标准**：除纯渐变遮罩外，出图背景必须为均匀平涂纯绿 **`#00FF00` / `RGB(0,255,0)`**（100% 满幅、无径向暗角、无光照衰减、无地面、无投影、无白边/黑框）。角色服饰、光效和图标主体不得使用 `#00FF00` 或高饱和荧光绿，避免误抠。
6. **`.import` 与 Nearest 口径**：项目默认过滤为 Nearest（`project.godot:34` `default_texture_filter=0`）。Godot 4 `.import` 不存 Nearest 字段，离线必须核对 `compress/mode=0`（或 `lossless`）与 `mipmaps/generate=false`；UI 帧表/图标 Sprite2D 或 TextureRect 按需显式 `TEXTURE_FILTER_NEAREST`。平滑光照遮罩则建议在使用节点上显式 `TEXTURE_FILTER_LINEAR`。

---

## 1. 全局优先级与交付总表

排序依据：先看是否对应**正在运行的界面/数据契约**、接入成本、以及是否会被现有测试或全表校验误伤。

| 批次优先级 | 内部序号 | 类别 | 目标文件（仓库相对路径） | 数量 | 路径状态 | 当前代码读取点 | 负责模块（后续挂接） |
| :--- | :--- | :--- | :--- | :---: | :--- | :--- | :--- |
| **P0** | T01~T11 | 天赋树节点图标 | `assets/ui/talent_icons/<talent_id>.png` | 11 | **规划路径，需后续批次挂接** | **无**（按钮只有文字） | `scripts/ui/JobTalentView.gd`（UI 负责人） |
| **P1** | H01~H05 | 战斗半身像 | `assets/battle/halfbody/<sheet_basename>` | 5 | **规划路径，需后续批次挂接** | **无**（仅有 128×128 迷宫头像与 64px 战斗帧表） | `scripts/ui/BattleScene.gd`（BattleUI 负责人）；可选 `JobTalentView.gd` |
| **P2** | L01~L02 | 光照 / 黑暗遮罩与火把光晕 | `assets/dungeon/lighting/*.png` | 2 | **规划路径，需后续批次挂接** | **无**（只有数值、进度条与文字档位） | `scripts/ui/DungeonMap.gd`、`scripts/ui/BattleScene.gd`；数值只读引用 `scripts/dungeon/LightSystem.gd` |

**不在第二批缺口内、不要重复生成的资产**：
- 6 张背景 `assets/dungeon/backgrounds/bg_*.png`（480×120）已全部存在且已接线（`bg_cave` 也已接进岔路预览），当前只是几何色块风格的占位美术，未来重绘属于画质升级，不是文件缺失或断链。
- 8 张节点图标 `assets/dungeon/icons/node_*.png`（24×24）全部存在并通过 `DungeonMap.NODE_ICON_FILES` 接线。
- 4 张兵种哥布林变体 `goblin_shield/slinger/warlock/brute.png` 已全部存在并按 `archetype` 接线，不是“缺失立绘”。
- `data/talents/protagonist_talents.json` 中的 18 个修正器（`discipline / nightwatch / dreamtrace` 各 6 个，每支 tier/req 骨架）是 `mode="read_only"` 只读蓝图，**不属于**当前运行的 11 节点天赋树，第二批不为其生产图标，以免两套分支体系混淆。

---

## 2. P0 · 天赋树节点图标（11 张，T01~T11）

### 2.1 路径、尺寸与挂载契约

- **目录**：`assets/ui/talent_icons/` —— **规划路径，需后续批次挂接**（当前不存在）。
- **命名规则**：`<talent_id>.png`，ID 逐一取自 `data/skills/mvp_skills.json` `talent_tree.nodes`（`data/skills/mvp_skills.json:138-304`）和 `JobTalentSystem.get_talent_ids()`（`scripts/town/JobTalentSystem.gd:325-327`）。
- **成品规格**：**64×64 px，RGBA PNG**，透明背景；推荐在 `Button.icon` 中以主题常量 `icon_max_width=24`（`add_theme_constant_override`）与 `expand_icon=false` 显示，或放入 32×32 `TextureRect`（64→32 为精确 1/2 缩放）。
- **画面安全框**：出图阶段主体占画布中央约 68%~76%；缩至 64×64 后主体 bbox 落在 `x=6..57, y=6..57` 内，中心 `x=32±2`，不触格边；粗深描边，2~5 个平涂色阶，确保缩到 20~24px 仍能一眼辨认。
- **分支主色**（来自 `mvp_skills.json:103-136`）：
  - `root` 通用根基：`#4FD8EB`（青蓝）
  - `warrior` 战士系：`#E8C66A`（金）
  - `mage` 法师系：`#4FD8EB`（青蓝；图标造型需与 root 明显区分，辅以少量银白/紫晶点缀）
  - `archer` 弓手系：`#6FD67C`（叶绿；深叶绿色阶控制在 `#2E7D4F`~`#6FD67C`，严禁荧光纯绿）

**现有代码读取点与后续接线点**：
- 现有按钮生成处：`scripts/ui/JobTalentView.gd:218-236`（`_refresh_talent_buttons`）只拼接 `text` 并调 `UiBuilder.add_button`（`scripts/ui/UiBuilder.gd:41-47`），**没有任何 `btn.icon` 或图标纹理加载**。
- 重要机制：`JobTalentSystem` 在 `scripts/town/JobTalentSystem.gd:189-200` 用**固定白名单键**重建 `node` 字典（`id/name/branch/cost/req/reqs/job/jobs/bonus/desc`），即使只往 JSON 加 `"icon"` 字段也会被这里丢弃。
- **推荐最小接线（约定优于配置，不改 JSON schema / `.tres` / 导表器）**：只在 `JobTalentView.gd` 新增 `const TALENT_ICON_DIR := "res://assets/ui/talent_icons/"` 和 `_talent_icon_for(tid)`（内部 `ResourceLoader.exists(path)` 后 `load(path) as Texture2D`，缺失返回 `null` 并保留当前纯文本按钮软回落），然后在 L230~236 对 `btn` 设置 `btn.icon = tex`、`btn.expand_icon = false`、`btn.add_theme_constant_override("icon_max_width", 24)`（与 `DungeonMap.gd:367-369` 的主题常量写法一致；`icon_max_width` 不是 Button 直接属性）。保留按钮节点名 `TalentButton_<tid>`、文本、禁用态与 tooltip 不变。
- 备选 JSON `icon` 字段方案（仅在团队坚持显式字段时采用）：除上述 UI 外，必须同步修改 `JobTalentSystem.gd:189-200` 透传白名单、`tools/import_skills.gd` 的 `talent_tree` 校验、JSON schema 示例，并由 GateV2 重跑导表与门禁。
- **责任方**：`scripts/ui/JobTalentView.gd`（天赋/转职 UI 负责人）；测试回归由 GateV2 串行执行（涉及天赋按钮的 `tools/test_t20_content_headless.gd` 等）。

### 2.2 全局 Negative prompt（T01~T11 共用，已逐条附在各项下便于复制）

- **中文 Negative**：`文字，汉字，英文字母，数字，水印，logo，多张图标，4x4 网格，精灵表，卡片外框，徽章底座外框，复杂背景，场景，渐变绿背景，暗角绿幕，荧光绿服饰，#00FF00 色块主体，主体触边，裁切，模糊，细碎线条，写实照片，3D 渲染噪点，投影在背景上`
- **English Negative**：`text, Chinese characters, letters, numbers, watermark, logo, multiple icons, grid layout, sprite sheet, card frame, outer badge border, complex background, scenery, green gradient background, vignette on green screen, neon green clothing, #00FF00 subject color, subject touching border, cropped icon, blurry, tiny filigree details, photorealistic, noisy 3D render, drop shadow on background`

### 2.3 逐项 Prompt

> 每项生成单张正方形原图（推荐 `1024×1024`），平涂 `#00FF00` 纯绿底。把下面代码块作为完整正文提交给生图模型（Negative 用各分类或上节共用文本）。

#### T01 · `tal_root_hp.png` · 体魄淬炼（root，HP +8，JSON L140）

- 仓库相对路径：`assets/ui/talent_icons/tal_root_hp.png`（**规划路径，需后续批次挂接**）
- 优先级：**P0 · T01**

中文 Prompt：
```text
单枚奇幻游戏天赋图标，正面居中构图，纯平涂 #00FF00（RGB 0,255,0）纯绿幕背景，背景无渐变无投影。主体是一颗饱满的心形宝石与交叉银色护带，象征体魄与生命淬炼：深绯红与暖红高光 #E85D6A、银灰金属边 #D8E2EA，外圈仅用少量青蓝 #4FD8EB 几何星芒点缀，绝不用荧光绿。粗深炭色像素风描边，清晰大块面，2~5 个平涂色阶，像素艺术徽章质感，主体占画面宽度约 70%，四周留出充足纯绿安全边距，主体不接触画布边缘。无文字、无数字、无外框底座、无阴影投射到绿幕。
```

English Prompt:
```text
A single fantasy game talent node icon, front-facing and centered, on a completely flat solid #00FF00 (RGB 0,255,0) chroma-key green background with no gradient and no cast shadow. Motif: a plump faceted heart gem bound by crossed silver guard bands, symbolizing vitality and body tempering; deep crimson and warm red highlights #E85D6A, silver-gray metal #D8E2EA, with only tiny cyan #4FD8EB geometric spark accents around it, never neon green. Bold dark charcoal pixel-art outline, clean chunky shapes, 2 to 5 flat color shades, crisp pixel-art emblem feel. The icon fills about 70% of the square canvas with generous pure green margin on all sides and never touches the canvas border. No text, no numbers, no outer card or badge frame, no shadow cast onto the green screen.
```

Negative prompt（本项）：`文字, 汉字, 字母, 数字, 水印, 多图标, 网格, 卡片外框, 背景投影, 渐变绿底, #00FF00 主体色, 触边, 模糊, tiny details, text, letters, numbers, watermark, multiple icons, outer frame, cast shadow on background, gradient background`

后处理与导入：边界洪泛抠除 `#00FF00`（仅去与画布外边界连通的绿，保留主体内部绿色点缀）→ 软 alpha + 仅边缘去绿 spill → 预乘 Alpha LANCZOS 缩至 `64×64 RGBA` → 检查 alpha 范围 0..255、bbox 在 6..57、纯 `#00FF00` 像素 0 → `.import` `compress/mode=0`、`mipmaps/generate=false`、`process/fix_alpha_border=true`。
挂载点：无现有读取点；按 2.1 在 `scripts/ui/JobTalentView.gd` 约定目录软加载。

---

#### T02 · `tal_root_atk.png` · 磨砺锋芒（root，ATK +2，JSON L155）

- 仓库相对路径：`assets/ui/talent_icons/tal_root_atk.png`（**规划路径，需后续批次挂接**）
- 优先级：**P0 · T02**

中文 Prompt：
```text
单枚奇幻游戏天赋图标，正面居中构图，纯平涂 #00FF00（RGB 0,255,0）纯绿幕背景，无渐变无投影。主体是一把斜置的精钢长剑正在深灰磨刀石上打磨出锋利剑锋，剑锋旁有三颗简洁明亮的青蓝 #4FD8EB 与银白色星火花，长剑用银白 #E6EEF5、钢蓝灰 #7C93A8、深炭描边。粗深描边、像素艺术图标风、色块大而清楚，缩到 20px 也能认出长剑与火花，主体宽约 70% 画布，四周纯绿边距充足，不碰边，无文字数字外框，无地面投影。
```

English Prompt:
```text
A single fantasy game talent icon, front-facing and centered, on a flat solid #00FF00 (RGB 0,255,0) green screen with no gradient and no cast shadow. Motif: a polished steel longsword angled diagonally across a dark-gray whetstone, with three crisp cyan #4FD8EB and silver-white sparks bursting from its sharpened edge. Palette: silver white #E6EEF5, steel blue-gray #7C93A8, dark charcoal outline. Chunky pixel-art icon style with bold readable silhouettes at 20 pixels. Icon occupies about 70% of canvas width with generous pure green margin, never touching edges. No text, numbers, frame, or shadow on the background.
```

Negative prompt（本项）：同 T01 共用 Negative（额外禁 `复杂剑纹，花体刻字` / `engraved letters, intricate filigree`）。

后处理与导入：同 T01（`64×64 RGBA`、安全边距、`compress/mode=0`、`mipmaps/generate=false`）。
挂载点：同 T01（`JobTalentView.gd` 约定目录加载，需后续接线）。

---

#### T03 · `tal_war_hp.png` · 重装血脉（warrior，HP +12，JSON L170）

- 仓库相对路径：`assets/ui/talent_icons/tal_war_hp.png`（**规划路径，需后续批次挂接**）
- 优先级：**P0 · T03**

中文 Prompt：
```text
单枚奇幻游戏天赋图标，正面居中，纯平涂 #00FF00（RGB 0,255,0）纯绿幕背景，背景完全均匀无投影。主体是一面厚重的骑士钢盾，盾面中央嵌一枚鲜红的血脉心核与金色十字铆钉纹，象征重装生命：钢盾铁灰蓝 #596B7E、亮钢高光 #B9C8D6、战士系金色包边 #E8C66A、深红心核 #C93B4B。粗深炭描边、硬朗像素艺术块面、极少色阶，正面略带对称感，主体宽约 70% 画布，不触边，无文字数字徽章外框，无地面投影。
```

English Prompt:
```text
A single fantasy game talent icon, centered and nearly symmetrical, on a flat solid #00FF00 (RGB 0,255,0) chroma green background with no gradient or shadow. Motif: a heavy knight steel shield bearing a vivid crimson blood-heart core and a simple gold cross-rivet motif, symbolizing armored vitality. Palette: iron blue-gray #596B7E, bright steel highlight #B9C8D6, warrior gold rim #E8C66A, deep crimson core #C93B4B. Bold dark charcoal pixel-art outline, chunky clean color blocks readable at 20 pixels. Icon about 70% of canvas width with generous green margin, not touching edges. No text, numbers, outer card frame, or floor shadow.
```

Negative prompt（本项）：同 T01 共用 Negative（额外禁 `金色细线花纹过多` / `excessive filigree`）。

后处理与导入：同 T01。
挂载点：同 T01（`JobTalentView.gd` 约定目录加载，需后续接线）。

---

#### T04 · `tal_war_atk.png` · 破阵重锋（warrior，ATK +3，前置 tal_war_hp，JSON L185）

- 仓库相对路径：`assets/ui/talent_icons/tal_war_atk.png`（**规划路径，需后续批次挂接**）
- 优先级：**P0 · T04**

中文 Prompt：
```text
单枚奇幻游戏天赋图标，正面居中，纯平涂 #00FF00（RGB 0,255,0）纯绿幕背景，无渐变无投影。主体是一柄宽厚双手重剑自上向下劈开半面破裂木铁盾，断口呈清晰 V 形，金色 #E8C66A 与暖橙色冲击火星向外短促飞散，重剑为深钢蓝与银白刃口，强调破阵重击感。像素艺术图标风，粗深炭描边，大块面强对比，不要细碎木屑，主体宽约 72% 画布并留足绿边，不触边，无文字数字外框。
```

English Prompt:
```text
A single fantasy game talent icon, centered on a flat solid #00FF00 (RGB 0,255,0) green screen with no gradient and no cast shadow. Motif: a broad heavy greatsword cleaving downward through a cracked half-shield, opening a bold V-shaped split, with short bursts of warrior-gold #E8C66A and warm orange impact sparks. Deep steel-blue blade body with bright silver edge. Pixel-art icon style, bold dark charcoal outline, chunky high-contrast shapes, no tiny splinters. Icon about 72% of canvas width with generous green margin and never touching borders. No text, numbers, or outer frame.
```

Negative prompt（本项）：同 T01 共用 Negative（额外禁 `大量碎屑飞溅出框` / `tiny debris flying out of frame`）。

后处理与导入：同 T01。
挂载点：同 T01。

---

#### T05 · `tal_war_master.png` · 不灭战意（warrior 宗师，cost 2，JSON L200）

- 仓库相对路径：`assets/ui/talent_icons/tal_war_master.png`（**规划路径，需后续批次挂接**）
- 优先级：**P0 · T05**

中文 Prompt：
```text
单枚奇幻游戏天赋宗师图标，正面居中，纯平涂 #00FF00（RGB 0,255,0）纯绿幕背景，无渐变无投影。主体是一柄竖直插在雄狮徽章前方的金色巨剑，剑柄上方燃烧一簇凝练的金色 #E8C66A 与琥珀橙 #F29E38 战意之火，两侧仅用两片简洁金叶月桂环绕，体现宗师威势但轮廓干净。粗深炭像素描边，深棕金与亮金层次，2~5 色阶，主体宽约 72% 画布，火焰不碰画布边缘，无文字数字、无卡片外框、无背景阴影。
```

English Prompt:
```text
A single master-tier fantasy talent icon, centered on a flat solid #00FF00 (RGB 0,255,0) green screen with no gradient or cast shadow. Motif: an upright golden greatsword planted in front of a stylized lion-head crest, crowned by one compact flame of warrior will in gold #E8C66A and amber orange #F29E38, flanked by only two simple laurel leaves. Clean heroic silhouette despite master-tier detail. Bold dark charcoal pixel-art outline, deep bronze-gold to bright gold shading, 2 to 5 color shades. Icon about 72% of canvas width; flame never touches canvas edges. No text, numbers, card frame, or background shadow.
```

Negative prompt（本项）：同 T01 共用 Negative（额外禁 `写实狮头照片，复杂鬃毛细丝` / `photorealistic lion, thin hair strands`）。

后处理与导入：同 T01。
挂载点：同 T01。

---

#### T06 · `tal_mag_atk.png` · 星辉专注（mage，ATK +3，JSON L215）

- 仓库相对路径：`assets/ui/talent_icons/tal_mag_atk.png`（**规划路径，需后续批次挂接**）
- 优先级：**P0 · T06**

中文 Prompt：
```text
单枚奇幻游戏天赋图标，正面居中，纯平涂 #00FF00（RGB 0,255,0）纯绿幕背景，无渐变无投影。主体是一枚锋利的六角星晶与向前聚焦射出的青蓝 #4FD8EB 魔弹光束，星晶用浅青白高光与深蓝紫切面，尾迹凝练成 2 条干净的青蓝弧线，避免与 #00FF00 背景混淆。像素艺术图标风，粗深靛蓝炭色描边，块面锐利，主体宽约 70% 画布，四周绿边充足不触边，无文字数字外框。
```

English Prompt:
```text
A single fantasy game talent icon, centered on a flat solid #00FF00 (RGB 0,255,0) green screen with no gradient and no cast shadow. Motif: a sharp six-point star crystal focusing a forward cyan #4FD8EB arcane bolt, with pale ice-cyan highlights, deep blue-violet crystal facets, and two clean compact arc trails. Colors stay cyan-blue and blue-violet, never neon green. Pixel-art icon style with bold dark indigo-charcoal outline and crisp geometric shapes. Icon about 70% of canvas width with generous pure green margin, never touching edges. No text, numbers, or outer frame.
```

Negative prompt（本项）：同 T01 共用 Negative（额外禁 `绿色魔法光，青色荧光绿` / `green magic glow, lime-green light`）。

后处理与导入：同 T01（重点确认主体青色光效没有被绿幕阈值误伤，纯 `#00FF00` 像素为 0）。
挂载点：同 T01。

---

#### T07 · `tal_mag_spd.png` · 疾咏心智（mage，SPD +1.5 / HP +4，前置 tal_mag_atk，JSON L230）

- 仓库相对路径：`assets/ui/talent_icons/tal_mag_spd.png`（**规划路径，需后续批次挂接**）
- 优先级：**P0 · T07**

中文 Prompt：
```text
单枚奇幻游戏天赋图标，正面居中，纯平涂 #00FF00（RGB 0,255,0）纯绿幕背景，无渐变无投影。主体是一本展开并生出两侧银白风翼的深蓝魔导书，书页上方悬浮一枚简洁青蓝 #4FD8EB 沙漏，三道流线型青色疾风尾迹向后拉出，表达疾咏施法与行动加速。粗深炭蓝像素描边，平涂大色块，银色页边，不要真实小字，书页上完全无字母符号乱码，主体宽约 72% 画布，不触边，无卡片外框，无绿幕投影。
```

English Prompt:
```text
A single fantasy game talent icon, centered on a flat solid #00FF00 (RGB 0,255,0) green screen with no gradient and no cast shadow. Motif: an open deep-blue grimoire with silver-white wind wings on both sides and a simple cyan #4FD8EB hourglass hovering above its pages, trailing three sleek cyan wind streaks to suggest rapid casting and action speed. Bold dark blue-charcoal pixel-art outline, flat chunky shapes, silver page edges, and completely blank rune-free pages (no letters or glyph gibberish). Icon about 72% of canvas width, never touching borders. No card frame, no background shadow.
```

Negative prompt（本项）：同 T01 共用 Negative（额外禁 `书页乱码字母` / `glyph gibberish on pages`）。

后处理与导入：同 T01。
挂载点：同 T01。

---

#### T08 · `tal_mag_master.png` · 天陨咏唱（mage 宗师，cost 2，JSON L245）

- 仓库相对路径：`assets/ui/talent_icons/tal_mag_master.png`（**规划路径，需后续批次挂接**）
- 优先级：**P0 · T08**

中文 Prompt：
```text
单枚奇幻游戏天赋宗师图标，正面居中，纯平涂 #00FF00（RGB 0,255,0）纯绿幕背景，无渐变无投影。主体是一颗拖着宽大青蓝 #4FD8EB 与深紫 #6C4FA1 尾焰的陨星核心，斜向坠落在一圈简洁银白奥术环中央，尾焰边缘用深蓝紫收束，整体明亮但绝不使用荧光绿。像素艺术图标风，粗深炭紫描边，星核明亮银白高光，造型宏大而轮廓清晰，主体宽约 72% 画布并留足绿边不触边，无文字数字外框，无背景投影。
```

English Prompt:
```text
A single master-tier fantasy talent icon, centered on a flat solid #00FF00 (RGB 0,255,0) green screen with no gradient and no cast shadow. Motif: a blazing meteor core falling diagonally into the center of one clean silver-white arcane ring, trailing broad cyan #4FD8EB and deep violet #6C4FA1 flames bounded by dark blue-violet outlines, never neon green. Pixel-art icon style with bold dark plum-charcoal outline and a bright silver-white star core, grand but clean silhouette. Icon about 72% of canvas width with generous green margin and never touching canvas edges. No text, numbers, outer frame, or background shadow.
```

Negative prompt（本项）：同 T01 共用 Negative（额外禁 `绿色尾焰` / `green flame trails`）。

后处理与导入：同 T01。
挂载点：同 T01。

---

#### T09 · `tal_arc_crit.png` · 鹰眼锐目（archer，ATK +2 / 暴击 +8%，JSON L260）

- 仓库相对路径：`assets/ui/talent_icons/tal_arc_crit.png`（**规划路径，需后续批次挂接**）
- 优先级：**P0 · T09**

中文 Prompt：
```text
单枚奇幻游戏天赋图标，正面居中，纯平涂 #00FF00（RGB 0,255,0）纯绿幕背景，无渐变无投影。主体是一只锐利的苍鹰眼睛与叠在瞳孔前的一支金色箭镞准星，鹰眼虹膜用琥珀金 #E8C66A，羽眉用深叶绿色阶 #2E7D4F 与 #6FD67C（低饱和叶绿，绝对远离荧光 #00FF00），金色准星环简洁粗线。粗深棕炭描边，像素艺术图标风，轮廓锐利醒目，主体宽约 70% 画布，不触边，无文字数字外框，无背景投影。
```

English Prompt:
```text
A single fantasy game talent icon, centered on a flat solid #00FF00 (RGB 0,255,0) chroma-key green background with no gradient and no cast shadow. Motif: a keen hawk eye with a crisp arrowhead crosshair overlaid in front of its pupil. Amber-gold iris #E8C66A, feathered brow in desaturated leaf greens #2E7D4F and #6FD67C (well away from neon #00FF00), simple thick gold crosshair ring. Bold dark brown-charcoal pixel-art outline, sharp memorable pixel-art silhouette. Icon about 70% of canvas width with generous pure green margin, never touching borders. No text, numbers, outer frame, or background shadow.
```

Negative prompt（本项）：同 T01 共用 Negative（额外禁 `荧光绿羽毛，#00FF00 羽色` / `neon green feathers, lime #00FF00 plumage`）。

后处理与导入：同 T01。**弓手系绿图标抠绿必须用边界连通洪泛而非全图颜色替换**，保留内部 `#6FD67C/#2E7D4F` 羽毛绿；验收纯 `#00FF00` 残留为 0。
挂载点：同 T01。

---

#### T10 · `tal_arc_spd.png` · 风行疾步（archer，SPD +2.0，前置 tal_arc_crit，JSON L275）

- 仓库相对路径：`assets/ui/talent_icons/tal_arc_spd.png`（**规划路径，需后续批次挂接**）
- 优先级：**P0 · T10**

中文 Prompt：
```text
单枚奇幻游戏天赋图标，正面居中，纯平涂 #00FF00（RGB 0,255,0）纯绿幕背景，无渐变无投影。主体是一只带银色小风翼的棕色皮靴向前疾奔，后方叠着两支平行飞驰的叶绿 #6FD67C 箭矢与三道白色疾风线，动感强烈但形状概括。皮靴暖棕 #8C5A36 与深棕边，叶片绿 #6FD67C 配深叶绿 #2E7D4F 暗面（避开荧光纯绿），粗深炭描边像素图标风，主体宽约 72% 画布，四周纯绿边距充足不触边，无文字数字外框，无地面阴影。
```

English Prompt:
```text
A single fantasy game talent icon, centered on a flat solid #00FF00 (RGB 0,255,0) green screen with no gradient and no cast shadow. Motif: a brown leather boot with a small silver wing dashing forward, backed by two parallel leaf-green #6FD67C flying arrows and three white wind streaks, conveying swift movement with bold simple shapes. Warm brown leather #8C5A36 with dark umber trim; leaf green #6FD67C shaded with deep leaf #2E7D4F, never neon lime. Bold dark charcoal pixel-art outline. Icon about 72% of canvas width with generous pure green margin, never touching edges. No text, numbers, frame, or ground shadow.
```

Negative prompt（本项）：同 T01 共用 Negative（额外禁 `荧光绿鞋面，动作残影模糊` / `neon green leather, motion-blur smear`）。

后处理与导入：同 T09（边界洪泛保护内部叶绿，缩至 `64×64 RGBA`）。
挂载点：同 T01。

---

#### T11 · `tal_arc_master.png` · 追猎神射（archer 宗师，cost 2，JSON L290）

- 仓库相对路径：`assets/ui/talent_icons/tal_arc_master.png`（**规划路径，需后续批次挂接**）
- 优先级：**P0 · T11**

中文 Prompt：
```text
单枚奇幻游戏天赋宗师图标，正面居中，纯平涂 #00FF00（RGB 0,255,0）纯绿幕背景，无渐变无投影。主体是一张对称上扬的精致反曲猎弓拉满弓弦，一支带金色 #E8C66A 星芒箭头的长箭水平直指右侧靶心，弓臂为深叶绿 #2E7D4F 与叶绿色阶 #6FD67C 包裹金线，靶心仅用一枚简洁银环加金点。粗深棕炭像素描边，块面利落，宗师金绿配色远离 #00FF00，主体宽约 74% 画布且弓臂两端不触边，无文字数字外框，无背景投影。
```

English Prompt:
```text
A single master-tier fantasy talent icon, centered on a flat solid #00FF00 (RGB 0,255,0) green screen with no gradient and no cast shadow. Motif: a symmetric recurve hunting bow drawn taut with a long arrow aimed right toward a simple silver-ring bullseye with a gold center dot. The arrowhead shines with warrior-style gold #E8C66A starlight; the bow limbs combine deep leaf #2E7D4F, leaf-green #6FD67C and clean gold binding lines, never neon #00FF00. Bold dark brown-charcoal pixel-art outline, crisp geometry. Icon about 74% of canvas width with both limb tips safely inside margins and never touching borders. No text, numbers, outer frame, or background shadow.
```

Negative prompt（本项）：同 T01 共用 Negative（额外禁 `复杂瞄准镜文字，荧光绿弓身` / `scope text, neon green bow limbs`）。

后处理与导入：同 T09（`64×64 RGBA`、预乘 LANCZOS、`compress/mode=0`、`mipmaps/generate=false`）。
挂载点：同 T01。

---

## 3. P1 · 战斗半身像（5 张，H01~H05）

### 3.1 现状与路径选择

- **现状**：
  - 战斗中棋盘单位加载的是 64×64 单格、256×320 整张的像素精灵表（`scripts/ui/PixelUnitSprite.gd:13-27,174-179`）；战斗下方仪表盘 `_create_roster_row` 只有名字、HP 条与数值文本（`scripts/ui/BattleScene.gd:693-715`），顶部 `_status_label` 也只有文字（`BattleScene.gd:377-384,517-520`）。全仓没有任何 `battle half-body` / 战斗半身像贴图读取点。
  - 现有 `assets/dungeon/portraits/hero_1.png`（前景 bbox 56×98）与 `mingyue.png`（前景 bbox 90×96）是从 64px 全身帧 2× 放大得到的**全身小像**，在迷宫侧栏以 34×34 显示（`DungeonMap.gd:318-326`），不是头肩或半身立绘。
- **目标目录**：`assets/battle/halfbody/` —— **规划路径，需后续批次挂接**（当前不存在）。
- **为何独立成目录**：避开 `PixelUnitSprite.HERO_SHEET_PATH`（`res://assets/battle/heroes/%s.png`）与 `verify_assets_overnight.py` 对 `heroes/*.png` 的全表帧规格检查。文件名刻意沿用对应精灵表文件名，映射直观。
- **成品规格**：**256×320 px，RGBA PNG**（4:5 胸腰半身像母版），UI 中建议以 **128×160 px**（精确 1/2 缩放）或 **96×120 px** 的 `TextureRect` 展示，`expand_mode = TextureRect.EXPAND_IGNORE_SIZE`、`stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED`、`mouse_filter = Control.MOUSE_FILTER_IGNORE`。
- **构图基准**：正面略偏 3/4 侧（朝画面右侧一点，贴合我方朝向），头顶位于画布局部 `y=14..24`，躯干在腰部自然水平裁切于 `y=306..316`（底边主体连续 alpha≈255），左右最宽处（含贴近身体的武器）落在 `x=10..246`，四角 alpha=0，**不画腿部以下、不画地面阴影、不加边框牌底**。这是单张立绘，不是 4×5 帧表，因此不要求 `(32,54)` 脚底锚点。
- **后处理通用要求**（H01~H05 共用）：
  1. 原图推荐 `1024×1280`（4:5）纯色 `#00FF00` 绿幕生成；边界种子洪泛软抠绿（参考 `tools/chroma_key_nearest_overnight.py:78-188` 的边界洪泛 + 软 alpha，而非全图按绿色阈值硬切）。
  2. **凯专属防误伤**：凯的深林绿短斗篷为 `#3A5A40`（`docs/DESIGN_DOC.md:59`），其中 `G - max(R,B)` 约 26。`tools/chroma_key_nearest_overnight.py` 的 `clean_resized()`（L191-201）会对所有保留像素做 `G <= max(R,B)+spill_tol` 全局压制（默认 `spill_tol=4`），直接套用会把凯斗篷灰化！本批后处理必须只在**邻接被删绿幕边缘 2~3px 环带**做去 spill，斗篷内部保留原色相；若复用该脚本，先生成内部保护区 mask 或临时调 `spill_tol` 并逐像素核对斗篷 RGB。
  3. 预乘 Alpha LANCZOS 缩放至 `256×320 RGBA`；透明像素 RGB 归零（避免透明绿底在双线性采样时串色）；检查四角 alpha<13、前景高度 ≥200、bbox 底 ≥300、无格框。
  4. 绿幕残留验收：纯 `#00FF00` 像素 = 0；高不透明亮绿（`a≥250, g≥140, g>max(r,b)+40`）>50 判 FAIL；少量叶绿/青绿主体像素须人工目视确认属于本体或技能光效而非背景。
  5. 由 GateV2 在串行窗口执行 Godot 资源导入生成 `.import`（本批禁止并行 `--import`）。核对 `.import` `compress/mode=0`、`mipmaps/generate=false`（`process/fix_alpha_border=true`）。Nearest 由 `project.godot:34` 与 UI 节点 `texture_filter` 决定，不在 `.import` 中。完成后用 `python -B tools/verify_batch2_assets_v2.py` 复核（若尚未接代码，状态应为 `present_unwired` + WARN 而非规格 FAIL）。

**H01~H05 共用 Negative prompt**（各小节仍列出增量约束，可直接与下方合并）：
- **中文 Negative**：`绿幕渐变，背景暗角，背景场景，地砖，地面投影，外发光绿边，全身照，膝盖以下腿部，脚部，切头顶，切武器尖端，多个角色，重复手臂，多余手指，肢体融合，手指畸形，模糊，水彩脏边，过曝白雾，文字，字幕，水印，签名，UI 卡片框，精灵表网格，荧光绿服饰，#00FF00 绿色布料或高光`
- **English Negative**：`green background gradient, vignette on green screen, background scenery, floor tiles, cast shadow on ground, green outer glow rim, full body shot, legs below the knees, feet, cropped top of head, cropped weapon tip, multiple characters, duplicate arms, extra fingers, fused limbs, deformed hands, blurry, muddy watercolor edges, overexposed white haze, text, subtitles, watermark, signature, UI card frame, sprite sheet grid, neon green outfit, #00FF00 green cloth or highlights`

---

#### H01 · `hero_1.png` · 凯（战士武器态：游侠装 + 骑士长剑）

- 仓库相对路径：`assets/battle/halfbody/hero_1.png`（**规划路径，需后续批次挂接**）
- 优先级：**P1 · H01**
- 对应设定：主角设定 v3 游侠装契约（`docs/DESIGN_DOC.md:59`），对应 `job_classes` 的 `warrior`（`sprite_sheet: "hero_1.png"`，`data/skills/mvp_skills.json:43-57`）。当前职业名虽叫战士，但服装必须沿用游侠装母版，**不要画成重甲骑士或紫袍法师**。

中文 Prompt：
```text
奇幻像素艺术风格的角色战斗半身像立绘，单角色正面略偏右 3/4 胸腰构图，纯平涂 #00FF00（RGB 0,255,0）纯绿幕背景，满幅均匀纯绿，无渐变无暗角无地面无投影。角色是年轻男主“凯”：戴黑框方眼镜，深棕黑短发清爽利落，神情沉稳专注。身穿统一游侠装：土棕色皮质护胸带两条双扣皮带，内衬白色 Polo 衫领口和左胸红色小徽标清晰可见；深林绿色短斗篷披肩（颜色精确接近低饱和暗绿 #3A5A40，兜帽垂在脑后、不戴在头上），右肩背一只小箭袋（箭羽露出少量但不出画）；戴棕色皮护腕。手中持一把骑士长剑斜护在胸前，剑身银亮、护手金铜色，剑尖完整留在画布安全框内。只画头顶到腰部上方，腰部在画面底端自然整齐裁切。头顶距画布顶边约 5%~7%，人物与剑最外侧距左右边至少 4%，黑色或深炭色干净描边，柔和赛璐璐与像素块面结合上色，主体内部不得使用 #00FF00 或荧光绿。不要全身腿和靴子，不要文字水印边框。
```

English Prompt:
```text
A waist-up battle half-body character portrait in crisp fantasy pixel-art illustration style, one character in a front-facing three-quarter view turned slightly to the right, on a completely flat uniform #00FF00 (RGB 0,255,0) chroma-key green background with zero gradient, zero vignette, zero scenery and zero cast shadow. Character: young male hero Kai, black rectangular-framed glasses, neat short dark brown-black hair, calm focused expression. He wears his signature unified ranger outfit: tan-brown leather chest piece with two double-buckle straps, white polo collar and small red emblem on the left chest clearly visible underneath; a short dark forest-green shoulder cape (desaturated deep green around #3A5A40, hood resting down behind his neck, NOT worn over his head); a small quiver on his right shoulder with a few arrow fletchings kept inside the frame; brown leather bracers. He holds a knight longsword diagonally across his chest, bright silver blade and warm bronze-gold guard, the sword tip fully inside the canvas safe area. Show only head to above the waist, cleanly cropped horizontally at the waist near the bottom of the canvas. Leave about 5% to 7% pure green space above the hair and at least 4% margin left and right of the widest body or weapon pixels. Clean dark-charcoal outline, cel-shaded planes with crisp pixel-art texture, absolutely no #00FF00 or neon-green fabric or rim light on the character. No legs below waist, no boots, no text, no watermark, no border.
```

Negative prompt（本项增量）：共用 3.1 Negative，另加 `重型板甲，头盔，紫色法师袍，兜帽戴在头上，绿色眼镜框` / `heavy plate armor, helmet, purple mage robe, hood on head, green glasses frames`。

挂载映射与接线：无现有读取点，需后续接线。责任方 `scripts/ui/BattleScene.gd`：按当前 `active_actor`（`unit_states[active_actor]`）且 `hero_1` 的 `job_id == &"warrior"`（或空 job）选 `res://assets/battle/halfbody/hero_1.png`。建议在 `BattleScene` 顶部行动者横幅/状态区（`_status_label` 附近，`BattleScene.gd:377-384`）新增 96×120 或 128×160 `TextureRect` 并保留原文本；如改 `_create_roster_row`（L693-715）加 48×60 行首小半身像，需同步检查依赖行子节点布局的视觉测试（`tools/test_o01_visual_headless.gd`）。不要替换棋盘格上的 `PixelUnitSprite` 64px 帧表。

---

#### H02 · `hero_1_mage.png` · 凯（法师武器态：游侠装 + 青蓝水晶法杖）

- 仓库相对路径：`assets/battle/halfbody/hero_1_mage.png`（**规划路径，需后续批次挂接**）
- 优先级：**P1 · H02**
- 对应设定：与 H01 **同一身体、同一张脸、同一套游侠装**，只换武器与施法手势（`mvp_skills.json:59-74` `sprite_sheet: "hero_1_mage.png"`）。建议以 H01 成图作为参考图/img2img 低重绘强度或角色参考生成，保持眼镜、斗篷、红徽位置一致。

中文 Prompt：
```text
奇幻像素艺术风格角色战斗半身像立绘，单角色正面略偏右 3/4 胸腰构图，纯平涂 #00FF00（RGB 0,255,0）纯绿幕背景，满幅均匀纯绿，无渐变无暗角无地面无投影。角色严格保持与凯战士版相同的身份与服装：黑框方眼镜、深棕黑短发、土棕双扣皮带皮质护胸、白 Polo 红徽外露、#3A5A40 深林绿短斗篷（兜帽垂后）、右肩小箭袋、皮护腕。本张为法师武器态：右手持一柄修长银木法杖贴近身体竖直握持（杖顶为一颗清澈的青色 #3EC8F0 与冰蓝多面水晶，带少量冰蓝星芒，绝不用荧光绿），左手在胸前结出简洁奥术引导手势，指尖泛一点青蓝微光，表情睿智专注。只画头顶到腰部上方并在底端整齐裁切，法杖顶端距画布顶边至少 4%、不裁尖，法杖与手距左右边至少 4%。干净深色描边，像素块面与赛璐璐结合，无文字水印边框。
```

English Prompt:
```text
A waist-up battle half-body character portrait in crisp fantasy pixel-art illustration style, one character front-facing in three-quarter view slightly turned right, on a flat uniform #00FF00 (RGB 0,255,0) green screen with no gradient, vignette, floor, or cast shadow. The character MUST keep the exact same face and ranger outfit as Kai's sword version: black rectangular glasses, short dark brown-black hair, tan-brown leather chest piece with double-buckle straps, white polo collar with red emblem on the left chest, #3A5A40 dark forest-green short cape with hood down behind the neck, small right-shoulder quiver, brown bracers. Mage weapon variant: his right hand grips a slender silver-and-wood staff vertically close to his body (staff head topped by a clear cyan #3EC8F0 and ice-blue faceted crystal with tiny ice-blue sparkles, never neon green); his left hand makes a clean arcane guiding gesture at chest height with a faint cyan glow. Calm scholarly expression. Head-to-above-waist framing with a clean horizontal waist cut near the bottom. Staff tip at least 4% below the top edge, all staff and hand pixels at least 4% inside left/right margins. Clean dark outline, cel-shaded pixel-art planes, no text, watermark, or border.
```

Negative prompt（本项增量）：共用 3.1 Negative，另加 `紫色长袍，更换发型，摘掉眼镜，法杖顶被裁掉，绿色魔法火焰` / `purple robe, changed haircut, missing glasses, cropped staff tip, green fire`。
后处理与导入：同 3.1 通用五条（斗篷内部 `#3A5A40` 保护区重点核对）。
挂载映射与接线：无现有读取点，需后续接线。责任方 `scripts/ui/BattleScene.gd`：`hero_1` 且 `job_id == &"mage"` 时映射到 `res://assets/battle/halfbody/hero_1_mage.png`；不要直接调用 `JobTalentSystem.get_job_sprite_path()`（`scripts/town/JobTalentSystem.gd:301-311`）返回值，因为它指向的是 `assets/battle/heroes/` 下的战斗帧表，需另建半身像映射表或取 `sprite_sheet` 文件名替换目录。

---

#### H03 · `hero_1_archer.png` · 凯（弓手武器态：游侠装 + 反曲猎弓）

- 仓库相对路径：`assets/battle/halfbody/hero_1_archer.png`（**规划路径，需后续批次挂接**）
- 优先级：**P1 · H03**
- 对应设定：与 H01 同身体只换弓武器（`mvp_skills.json:76-92` `sprite_sheet: "hero_1_archer.png"`）。

中文 Prompt：
```text
奇幻像素艺术风格角色战斗半身像立绘，单角色正面略偏右 3/4 胸腰构图，纯平涂 #00FF00（RGB 0,255,0）纯绿幕背景，满幅均匀纯绿，无渐变无暗角无地面无投影。角色保持凯统一游侠装：黑框方眼镜、深棕黑短发、土棕双扣皮带皮质护胸、白 Polo 红徽外露、#3A5A40 深林绿短斗篷（兜帽垂在脑后）、右肩小箭袋与皮护腕。本张为弓手武器态：双手在腰胸前方持一把紧凑型深木色反曲猎弓（弓臂上下反曲弧线清晰，缠有暗金皮弦线，弓身完整位于画布左右边距内），弦上搭一支白羽银镞箭但箭杆不伸出画框，目光专注瞄准前方。只画头顶到腰部上方，底端水平整齐裁切，头顶留 5%~7% 绿边，弓臂最外侧距左右画布边至少 4%。深色干净描边，像素块面与赛璐璐结合，禁止荧光绿服装，无文字水印外框。
```

English Prompt:
```text
A waist-up battle half-body character portrait in crisp fantasy pixel-art illustration style, one character front-facing in three-quarter view slightly turned right, on a flat uniform #00FF00 (RGB 0,255,0) green screen with zero gradient, vignette, floor, or cast shadow. Character keeps Kai's unified ranger outfit: black rectangular glasses, short dark brown-black hair, tan-brown leather chest piece with double-buckle straps, white polo collar and left-chest red emblem visible, #3A5A40 dark forest-green short cape with hood down behind neck, right-shoulder quiver and leather bracers. Archer weapon variant: both hands hold a compact dark-wood recurve bow in front of chest and waist (clear recurve curves and dark-gold leather binding, entire bow inside canvas margins), a white-fletched silver-tipped arrow nocked but kept inside the canvas, focused aim. Head to above the waist, clean horizontal crop at bottom. Leave 5% to 7% pure green space above hair and at least 4% margin from bow limbs to left/right edges. Clean dark outline, cel-shaded pixel-art planes, no neon green clothing, no text, watermark, or frame.
```

Negative prompt（本项增量）：共用 3.1 Negative，另加 `现代复合滑轮弓，大型盾牌，长剑代替弓，弓臂伸出画布，披风改成亮绿` / `modern compound bow with cams, large shield, sword instead of bow, bow limbs out of frame, bright green cape`。
后处理与导入：同 3.1 通用五条。
挂载映射与接线：无现有读取点，需后续接线。责任方 `scripts/ui/BattleScene.gd`：`hero_1` 且 `job_id == &"archer"` 时选 `res://assets/battle/halfbody/hero_1_archer.png`；逻辑同 H01/H02。

---

#### H04 · `hero_2.png` · 溟月（海嗣术士常态：潮汐汤勺杖泛蓝微光）

- 仓库相对路径：`assets/battle/halfbody/hero_2.png`（**规划路径，需后续批次挂接**）
- 优先级：**P1 · H04**
- 对应设定：`docs/CHARACTER_MINGYUE.md:14-38`（溟月 `hero_2`，海嗣术士，武器「潮汐汤勺杖」）；战斗精灵表参考 `assets/battle/heroes/hero_2.png`（深海蓝长发、藏青蓝白女仆风连衣裙/围裙、蓝宝石头饰/颈饰、银色大汤勺法杖）。建议用 `hero_2.png` 首帧放大图作为角色外观参考图一并投喂生图模型，但让模型重绘为高细节胸腰立绘，而非直接模糊放大。

中文 Prompt：
```text
奇幻像素艺术风格角色战斗半身像立绘，单角色正面略偏左 3/4（与持杖方向自然协调）胸腰构图，纯平涂 #00FF00（RGB 0,255,0）纯绿幕背景，满幅均匀纯绿，无渐变无暗角无地面无投影。角色是海嗣术士少女“溟月”：深海蓝色长卷发或柔顺长发垂落肩后（发尾带一点清透青蓝高光但远非荧光绿），清澈海蓝眼眸，戴深海蓝宝石颈饰，表情温柔带一点自信俏皮。身穿藏青蓝与象牙白相间的女仆风连衣裙与白色围裙领口/胸前围裙，领口系细白丝带。右手立持专属武器“潮汐汤勺杖”贴近身体：远看是修长精致银法杖，杖头是一把大号深圆银制饭勺/汤勺，勺背有清晰简洁的鲸鱼浮雕，勺颈嵌深海蓝宝石，握柄缠藏青蓝防滑带并系一小条白丝带；勺碗泛起柔和的青蓝潮汐微光（#4FC8FF，仅小范围柔光且不要溢到绿幕大面积区域）。只画头顶到腰部上方，底端在腰部整齐水平裁切，头顶留 5%~7% 绿边，头发与汤勺杖最外侧距左右边至少 4%。干净深炭蓝描边，像素块面与柔和赛璐璐结合，无文字水印边框。
```

English Prompt:
```text
A waist-up battle half-body character portrait in crisp fantasy pixel-art illustration style, one girl in a front-facing three-quarter pose turned slightly left, on a completely flat uniform #00FF00 (RGB 0,255,0) chroma-key green background with no gradient, no vignette, no floor and no cast shadow. Character: Mingyue, a tide-sorceress girl with long flowing deep ocean-blue hair falling behind her shoulders (a few translucent cyan-blue sheen strands, never neon green), clear sea-blue eyes, a deep-sea sapphire necklace, and a gentle, slightly proud playful smile. She wears a navy-blue and ivory-white maid-inspired dress with white apron front and neckline details and a thin white ribbon bow. Her right hand holds her signature weapon, the Tidal Soup-Ladle Staff, vertically close to her body: at a glance a slender ornate silver staff, topped with a large deep round silver soup ladle, a simple crisp whale relief embossed on the ladle bowl/back, a deep-sea blue gem set at the ladle neck, a navy wrapped grip and one small white ribbon; the ladle bowl carries a soft cyan-blue tidal glow (#4FC8FF, compact and controlled, never spilling broadly onto the green background). Frame from top of hair to above the waist with a clean horizontal crop near the bottom. Leave 5% to 7% pure green margin above hair and at least 4% clear green margin outside hair tips and ladle staff. Clean dark navy-charcoal outline, pixel-art planes with soft cel shading, no text, watermark, or border.
```

Negative prompt（本项增量）：共用 3.1 Negative，另加 `普通木杖，尖头水晶杖代替汤勺，平底锅，巨大鲸鱼实体，头发变粉色，荧光绿眼睛` / `plain wooden staff, crystal-tip staff instead of ladle, frying pan, giant whale creature, pink hair, neon green eyes`。
后处理与导入：同 3.1 通用五条（汤勺蓝色微光属内部高 alpha 光效，软 alpha 抠绿时保护勺碗内部半透明蓝光不被洪泛掏空）。
挂载映射与接线：无现有读取点，需后续接线。责任方 `scripts/ui/BattleScene.gd`：`active_actor` 为 `hero_2` 且未触发认错态时加载 `res://assets/battle/halfbody/hero_2.png`。可用 `hero.get("supplies", ...)` 或现有补给判断（`weapon.glow_min_supplies=3`，`data/skills/mvp_skills.json:35`）仅做静态选图之外的 UI 提示，本批不要求做武器动态光效图层。

---

#### H05 · `hero_2_apology.png` · 溟月（示弱认错半身像：抱空勺 + 泪光汗滴羞红）

- 仓库相对路径：`assets/battle/halfbody/hero_2_apology.png`（**规划路径，需后续批次挂接**）
- 优先级：**P1 · H05**
- 对应触发：与战斗帧表认错态完全一致的 UI 条件——`tide_apology_state == true` 或 `tide_weak_rounds > 0`（现有战斗格判定在 `scripts/ui/BattleScene.gd:544,551`，帧表变体逻辑在 `PixelUnitSprite.gd:26,157-176`）。建议用 H04 成图作强参考（同一角色、同一服装、同一姿势骨架）重绘表情与抱勺动作，方便切换时不跳戏。

中文 Prompt：
```text
奇幻像素艺术风格角色战斗半身像立绘，单角色正面胸腰构图，纯平涂 #00FF00（RGB 0,255,0）纯绿幕背景，满幅均匀纯绿，无渐变无暗角无地面无投影。角色必须严格保持溟月常态的同一身份、脸型比例、深海蓝长发、蓝宝石颈饰、藏青蓝白女仆风连衣裙与白色围裙（不要变成 Q 版三头身，保持与常态半身像相同的头身比以便平滑切换）。本张为“示弱认错”状态：肩膀向内缩起微微弯腰缩成一团，双手把银制潮汐汤勺杖横抱在胸前（勺碗里空空如也，没有蓝色潮汐光，勺颈蓝宝石和鲸鱼尾/勺形仍清楚可辨），眉毛八字形内侧抬起，眼眶蓄满晶莹泪光与两颗明显眼泪高光，脸颊两侧淡淡羞红，太阳穴旁挂一滴浅蓝色卡通错愕汗滴，嘴角委屈下撇。所有泪滴汗滴都紧贴脸部轮廓，不要飞溅成大块远离身体的碎片。头顶留 5%~7% 绿边，最宽处距左右边至少 4%，腰部底端整齐水平裁切。干净深炭蓝描边，像素块面与赛璐璐结合，无文字水印边框。
```

English Prompt:
```text
A waist-up battle half-body character portrait in crisp fantasy pixel-art illustration style, one girl front-facing on a completely flat uniform #00FF00 (RGB 0,255,0) chroma-key green background with no gradient, no vignette, no floor, no cast shadow. The character MUST preserve Mingyue's exact normal-form identity, head-to-body bust proportions (NOT chibi), long deep ocean-blue hair, sapphire necklace, navy-blue and ivory maid-inspired dress and white apron so she can swap cleanly with her normal portrait. Apology / contrite state: shoulders hunched inward and slightly shrunken posture, both arms hugging the silver Tidal Soup-Ladle Staff horizontally against her chest (ladle bowl completely empty with NO blue tidal glow, silver bowl shape, blue gem neck and wrapped grip still recognizable); raised inner eyebrows in a worried curve, eyes brimming with glossy tear highlights, soft pink blush on both cheeks, one small light-blue anime sweat drop beside her temple, and a small downturned pout. Keep tears and sweat drop tucked close to her face silhouette with no large floating fragments far from her body. Leave 5% to 7% pure green margin above hair and at least 4% clear green margin left and right; clean horizontal waist crop at the bottom. Clean dark navy-charcoal outline, pixel-art planes with soft cel shading, no text, watermark, or border.
```

Negative prompt（本项增量）：共用 3.1 Negative，另加 `Q 版二头身，勺碗仍发蓝光，嚎啕大水柱眼泪，漂浮远离身体的水滴，换发型换衣服` / `two-heads-tall chibi, glowing blue ladle bowl, huge waterfall tears, floating detached droplets, different outfit or hairstyle`。
后处理与导入：同 3.1 通用五条（尤其保护紧贴脸颊的小汗滴 alpha，不被背景洪泛当作孤岛噪点误删；检查 `hero_2.png` 与 `hero_2_apology.png` 两张的头顶 y 和肩宽差尽量小）。
挂载映射与接线：无现有读取点，需后续接线。责任方 `scripts/ui/BattleScene.gd`：当 `uid == &"hero_2"` 且（`bool(unit_states[uid].get("tide_apology_state", false))` 或 `int(unit_states[uid].get("tide_weak_rounds", 0)) > 0`）时切换为 `res://assets/battle/halfbody/hero_2_apology.png`，恢复后切回 `halfbody/hero_2.png`；缺文件时 `ResourceLoader.exists` 软回落常态或隐藏半身像框。**注意**：`weapon.apology_sheet`（`mvp_skills.json:36`、`data/skills/companions/hero_2.tres:15`）已专用于 256×320 战斗帧表，切勿把该 JSON 字段改成半身像路径。

---

## 4. P2 · 光照遮罩与火把光晕（2 张，L01~L02）

### 4.1 现状、规格与为何不用 `#00FF00` 绿幕

- **现状**：
  - 光照纯逻辑实际位于 `scripts/dungeon/LightSystem.gd`（提示词任务单提到的 `scripts/combat/LightSystem.gd` **在仓库中不存在**；本批未移动或新建任何脚本）。`MAX_LIGHT=100`、`DIM_THRESHOLD=60`、`DARK_THRESHOLD=30`（L6-8），三档 `bright/dim/dark` 及遇敌/暴击/敌压倍率在 `get_modifiers()`（L23-46）；火把消耗与恢复在 `advance_step` / `light_torch`（L54-81）。
  - 迷宫界面只把光照画成 `ProgressBar` 和文字：`_light_bar`、`_risk_label`（`scripts/ui/DungeonMap.gd:91-95,161-168`），背景横幅 `_bg_banner` 位于 L55-61、L287-296。战斗侧仅快照 `_light_modifiers`（`scripts/ui/BattleScene.gd:165-167`）并在 `_status_label` 打印 `bright/dim/dark`（L503-519）。
  - 全仓 `.gd`/`.tscn` 中**没有** `CanvasModulate`、`PointLight2D`、`Light2D` 或黑暗遮罩 PNG；`BattleFXLayer` 里的 `ColorRect` 仅为 0.1 秒级受击/闪白 FX（`scripts/ui/BattleFXLayer.gd:374-396`），不是光照系统。
- **目标目录**：`assets/dungeon/lighting/` —— **规划路径，需后续批次挂接**（当前不存在）。
- **成品与导入规格**：
  - `darkness_vignette.png`：`320×180 RGBA`（16:9，可精确 4 倍整数铺满 1280×720），RGB 固定近黑 `(0,0,0)`，**中心区域平均 alpha ≤ 20/255**，四角平均 alpha 与中心差 ≥ 80（推荐角部 alpha 约 185~200/255）。
  - `torch_halo.png`：`128×128 RGBA`，RGB 固定白色 `(255,255,255)`，**中心平均 alpha 高、边缘 alpha 接近 0**（alpha 峰值建议 140~165/255），正圆径向柔和衰减且外圈 8px 内全透明。
  - 两者均使用直接 Alpha 通道，**不适用 `#00FF00` 纯绿幕抠图**：对连续半透明渐变做颜色距离键控会产生色带断层，并把残余绿光混入 RGB，导致暗角变绿、光晕发绿。若生图模型不能直接输出高质量 alpha，让它生成**黑底白形纯灰度亮度 matte**（L01 白心黑角；L02 白圆心向外平滑衰减到纯黑），后处理用亮度 `L` 线性映射为 PNG 的 alpha 通道。
- **`.import` 参数**：`compress/mode=0`（无损未压缩/VRAM 无损）、`mipmaps/generate=false`、`process/fix_alpha_border=false`（纯渐变遮罩无需精灵边缘扩色；保持 RGB 全黑/全白不受透明边污染）。因为项目默认纹理过滤是 Nearest（`project.godot:34`），挂接时在这两个 `TextureRect` 节点上**显式设置 `texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR`** 避免放大色带。

**L01~L02 共用 Negative prompt**：
- **中文 Negative**：`彩色渐变，绿色背景，#00FF00，噪点颗粒，胶片颗粒，纸张纹理，云朵纹理，硬边圆环，同心圆条纹，色带断层，文字，水印，星点，人物剪影，烛台实体图案，不规则脏边`
- **English Negative**：`colored gradient, green background, #00FF00, noise grain, film grain, paper texture, cloud texture, hard-edged rings, concentric banding rings, color banding, text, watermark, stars, human silhouette, solid candlestick objects, dirty irregular edges`

---

#### L01 · `darkness_vignette.png` · 暗角压暗遮罩（中心通透、四角压暗）

- 仓库相对路径：`assets/dungeon/lighting/darkness_vignette.png`（**规划路径，需后续批次挂接**）
- 优先级：**P2 · L01**
- 抠图要求：**不使用 `#00FF00` 绿幕**；采用纯灰度亮度 matte 原图 → 直接转 alpha（或按下述确定性公式纯 Pillow 生成，效果更干净且零模型噪点，优先推荐程序化生成）。

中文 Prompt（灰度亮度 matte 原图生成）：
```text
一张专门用作游戏屏幕暗角遮罩的纯灰度亮度遮罩图（grayscale alpha matte source），16:9 横向画幅。画面正中央是一个宽大柔和的纯白色椭圆通透区（亮度 255，占据中央约 45%~55% 宽度），从白椭圆边缘向画面四角极平滑地径向衰减为纯黑色（亮度 0，四角必须为纯黑），过渡连续无任何同心圆环、无色带断层、无噪点、无纹理。非对称地平线或斜向光斑都不要，完全中心对称的柔和椭圆 vignette，四角纯黑，边缘没有白边或细线框。图内没有任何物体、风景、人物、文字或光点，只有纯净的黑到白平滑亮度渐变。注意：这是黑白灰度遮罩原图，不要绿色背景。
```

English Prompt (grayscale alpha-matte source):
```text
A pure grayscale luminance matte image intended as a game screen darkness vignette, 16:9 landscape aspect ratio. The center contains a wide, soft pure-white elliptical clear zone (luminance 255, covering about 45% to 55% of the central width), falling off ultra-smoothly and radially from the ellipse rim to pure black (luminance 0) at all four corners, with pure black at the corners. Completely continuous tonal falloff with zero concentric rings, zero color banding steps, zero noise grain, and zero texture. Perfectly center-symmetric soft elliptical vignette, no off-center light spot or horizon. No objects, no scenery, no silhouettes, no light specks, no text, and no frame border lines — only a clean smooth black-to-white grayscale luminance gradient. This is a monochrome matte, NOT a green-screen image.
```

Negative prompt（本项）：共用 4.1 Negative（额外禁 `灰底中央发黑` / `dark center, white corners`）。

后处理与导入（精确转换）：
1. 灰度原图转 `L` 模式并重采样到 `320×180`（LANCZOS）；设 `alpha(x,y) = round((255 - L(x,y)) * 0.78)`（上限 0..200），`R=G=B=0`，合成 RGBA PNG。中心平均 alpha 应 ≤20，四角平均 alpha 应 ≥160~190。
2. **推荐程序化替代公式**（无需模型即可稳定产出）：令归一化椭圆距离 `d = sqrt(((x-cx)/(w*0.5))^2 + ((y-cy)/(h*0.5))^2)`，`t = clamp((d - 0.52) / 0.82, 0, 1)`，`alpha = round(198 * (t ** 1.45))`，中心椭圆外才压暗，四角约 190+，中心 0；RGB 全 0。
3. 核验 `verify_batch2_assets_v2.py` 的 `center_mean_alpha`、`corner_mean_alpha` 和尺寸/导入参数。由 GateV2 导入生成 `.import`（`compress/mode=0`、`mipmaps/generate=false`）。

挂载点（**无现有读取点，需后续代码接线**）：
- **迷宫地图侧（首选）**：责任方 `scripts/ui/DungeonMap.gd`。在 `_bg_banner` 上方（L55-61）或路线面板背景层放置铺满容器/全屏的 `TextureRect`（`mouse_filter=MOUSE_FILTER_IGNORE`、`texture_filter=TEXTURE_FILTER_LINEAR`、`stretch_mode=STRETCH_SCALE`），确保节点位于文字与可点击按钮之下或仅覆盖场景背景区域，不遮挡 `_light_bar` 读数和路线卡片文字。按 `session.light_system.light` 或 `mods["tier"]` 驱动 `modulate.a`：`bright`（`light>=60`）乘 0.0~0.1、`dim`（30~59）乘 0.45、`dark`（<30）乘 0.85~1.0。逻辑只读 `LightSystem`（`scripts/dungeon/LightSystem.gd`），不修改 `scripts/combat/`。
- **战斗侧（可选同步）**：责任方 `scripts/ui/BattleScene.gd`。用已存在的 `_light_modifiers["tier"]`（L165-167,503）控制棋盘背景层遮罩强度，节点放格子文字/血条之下，`mouse_filter=MOUSE_FILTER_IGNORE`；切屏清理时隐藏，不影响战斗存档与核心公式。

---

#### L02 · `torch_halo.png` · 火把暖光光晕（中心柔和、外圈全透明）

- 仓库相对路径：`assets/dungeon/lighting/torch_halo.png`（**规划路径，需后续批次挂接**）
- 优先级：**P2 · L02**
- 抠图要求：**不使用 `#00FF00` 绿幕**；使用纯灰度亮度 matte 转白色 RGB + 径向 alpha（光色由代码 `modulate` 染成暖琥珀，便于后续调亮度和色温）。

中文 Prompt（灰度光晕亮度 matte 原图生成）：
```text
一张纯净的火把柔光径向光晕灰度亮度遮罩原图（grayscale radial glow matte），正方形 1:1 画幅。画布正中心是一团柔和的纯白色发光核（中心亮度 255），光核占画面中央约 12%~16%，从光核边缘向四周 360 度完全对称地平滑指数衰减，到距离画布边缘 8%~10% 处已衰减为纯黑色（亮度 0），画布最外圈是完整均匀的纯黑环带。光晕边缘与画布边界之间绝不带任何灰圈或硬切边。渐变极其丝滑连续，没有同心圆环、没有色带、没有噪点、没有火星颗粒。图中没有火把实体、没有蜡烛、没有火焰造型、没有灯架、没有文字，只有抽象柔和的中心径向亮度光晕，背景为纯黑而不是绿色。
```

English Prompt (grayscale radial-glow matte source):
```text
A clean grayscale luminance matte of a soft torch glow halo on a square 1:1 canvas. The center holds a soft pure-white luminous core (luminance 255, about 12% to 16% of canvas width), decaying with 360-degree symmetry and a smooth exponential falloff toward pure black (luminance 0) by 8% to 10% inward from all four canvas edges, leaving a uniform pure-black margin ring around the entire border. Never any gray rim or hard cutoff touching the canvas boundary. Extremely smooth continuous gradient with no concentric rings, no banding steps, no grain, and no sparks. No torch object, no candle, no flame silhouette, no lantern hardware, and no text — only an abstract soft radial light falloff on a pure black background, NOT on green.
```

Negative prompt（本项）：共用 4.1 Negative（额外禁 `火把杆，火舌造型，外圈未归零` / `torch handle, visible flame tongue, non-zero outer ring`）。

后处理与导入（精确转换）：
1. 灰度图转 `L` 模式重采样至 `128×128`；强制外圈 8px 矩形框外像素 `L=0`（消除模型边缘微亮残留）；令 `alpha = round(L * 0.58)`（峰值约 148/255），`R=G=B=255`，保存 RGBA PNG。
2. **程序化替代公式**：像素坐标距中心 `(63.5, 63.5)` 归一化半径 `r = hypot(x-63.5, y-63.5) / 56.0`，`t = clamp(1 - r, 0, 1)`，`alpha = round(152 * (t ** 2.2))`，RGB 全 255；r≥1 处 alpha=0。
3. `.import` `compress/mode=0`、`mipmaps/generate=false`、`process/fix_alpha_border=false`，节点 `texture_filter=TEXTURE_FILTER_LINEAR`。

挂载点（**无现有读取点，需后续代码接线**）：
- 责任方 `scripts/ui/DungeonMap.gd`（迷宫小队位置附近或 `_party_strip` 后景，`DungeonMap.gd:81-85`）以及可选 `scripts/ui/BattleScene.gd`（火把点燃时的柔和暖光层）。仅在 `session.light_system.torch_lit == true`（`scripts/dungeon/LightSystem.gd:15,62,80`）或低光档位补光时显示，`modulate = Color(1.0, 0.78, 0.42, alpha_scale)`（暖琥珀色由 tint 给出），放在文本标签与可交互控件下方，`mouse_filter=MOUSE_FILTER_IGNORE`，不遮挡格子标签。火把熄灭或切出迷宫时隐藏，不改补给/遇敌数学。

---

## 5. 可选 P3（非文件缺失）：同名升级两张 128×128 迷宫头像为头肩特写

> 本节是**现有路径已接线资产**的画质可选优化，不占第二批 18 个规划缺口名额，也不会改目录名。仅当团队觉得 34×34 下“全身帧放大导致人物太小”时执行；若暂不重绘，现状规格 PASS 且可正常显示。

- **现有路径（文件已存在、已接线）**：`assets/dungeon/portraits/hero_1.png` 与 `assets/dungeon/portraits/mingyue.png`（注意是 `mingyue.png` 不是 `hero_2.png`，由 `DungeonMap.PORTRAIT_FILES` L18-21 映射）。
- **规格与挂载**：128×128 RGBA、透明背景、头肩近景（下巴到头顶约占画面高 60%~70%，双肩自然裁在下方），缩小到 34×34 时脸部仍清晰可辨。直接同名覆盖 PNG、保持 `.import` `compress/mode=0` / `mipmaps/generate=false` 后由 GateV2 重导入即可，无需改 `DungeonMap.gd`。`tools/test_v413_intercity_headless.gd:261-265,312-322` 只检查文件存在、可加载和 TextureRect 挂载，不锁头像像素内容。
- **纯绿幕要求**：两张均使用纯平涂 `#00FF00` 背景，软抠绿 + 预乘缩放 128×128，四角 alpha=0，眼镜框/发丝边缘干净。

H-头像 A（覆盖现有 `assets/dungeon/portraits/hero_1.png`）：
- 中文 Prompt：`角色头肩正方形头像图标，凯的黑框方眼镜清晰大比例，深棕黑短发，土棕皮衣领口、白 Polo 领和红徽一角，#3A5A40 深林绿短斗篷在肩后，温和坚毅眼神，正面微侧，像素艺术赛璐璐块面，粗深色描边，头部占画面高度约 65%，四周留透明绿边，纯平涂 #00FF00 背景无投影，无文字无边框，不画全身。`
- English Prompt: `Square head-and-shoulders avatar icon of young hero Kai: large crisp black rectangular glasses, short dark brown-black hair, tan leather collar with white polo collar and a corner of the red chest emblem, #3A5A40 dark forest-green cape behind the shoulders, gentle determined gaze, front view slightly angled. Crisp pixel-art cel-shaded planes with a bold dark outline, head filling about 65% of canvas height, generous chroma margin around hair and shoulders, on a flat solid #00FF00 green background with no cast shadow, no text, no frame, not a full-body shot.`
- Negative：`全身像, 远景小人, 腿部, 眼镜模糊, 荧光绿斗篷, 绿边, 文字, 边框, 背景投影` / `full body, tiny distant figure, legs, blurry glasses, neon green cape, green fringe, text, border, cast shadow on background`

H-头像 B（覆盖现有 `assets/dungeon/portraits/mingyue.png`）：
- 中文 Prompt：`角色头肩正方形头像图标，海嗣术士溟月：深海蓝长发大特写、清澈海蓝眼睛、蓝宝石颈饰与藏青白领口和白色围裙边，头顶可露出一小段银制汤勺杖头蓝宝石头（圆润非尖刺，避开荧光绿），表情温柔俏皮，像素艺术赛璐璐块面，粗深炭蓝描边，头部占画面高度约 62%，四角纯平涂 #00FF00 绿幕无投影，无文字无边框，不画全身。`
- English Prompt: `Square head-and-shoulders avatar icon of tide sorceress Mingyue: close-up deep ocean-blue long hair, clear sea-blue eyes, sapphire necklace, navy-and-white collar with white apron trim, and just a small rounded glimpse of her silver ladle-staff sapphire neck beside her shoulder (never neon green). Gentle playful expression, crisp pixel-art cel-shaded planes with bold dark navy outline, head about 62% of canvas height, four corners on a flat solid #00FF00 green screen with no cast shadow, no text, no frame, not a full-body shot.`
- Negative：`全身像, 头发糊成一团, 汤勺杖变成绿色, 绿边残留, 文字, 外框, 背景渐变` / `full body, muddy hair, green ladle staff, green fringe, text, outer frame, background gradient`

---

## 6. 第二批落盘与验收顺序（交接给执行批次 / GateV2）

1. **生图优先级顺序**：先按 T01→T11 出天赋图标（P0），再按 H01→H05 出半身像（P1，H01 凯母版定稿后再做 H02/H03 武器变体；H04 溟月常态定稿后再做 H05 认错态），最后 L01/L02（P2，优先按文中公式程序化生成保证无噪点）。
2. **落盘位置**：只放各节指定目标目录，不要把临时原图、`_green` 原图、预览图或额外别名放进 `assets/battle/heroes/`。原始绿幕图留在仓库外工作目录（如系统临时目录或仓库外 `generated-images/`），仓库 `assets/` 只保留处理后 PNG（以及 Godot 串行导入生成的 `.import`）。
3. **离线只读复核（任何人可跑，零写入）**：
   ```bash
   PYTHONIOENCODING=utf-8 PYTHONDONTWRITEBYTECODE=1 python -B tools/verify_batch2_assets_v2.py --root "D:/code/kays-adv"
   ```
   - 未放 PNG 且无代码引用：`file_missing_unwired` → WARN（正常缺口提示）。
   - 已放合格 PNG 但未接代码：`present_unwired` → WARN（明确提示“文件在但未接运行时”）。
   - 代码已经引用路径但 PNG 缺失：`code_ref_missing_file` → FAIL，退出码 1。
   - 已放 PNG 但尺寸/模式/帧锚点/`.import` 不合格：FAIL，退出码 1。
4. **代码接线责任分工（均留给后续有权限批次，本批不改）**：
   - 天赋图标 → `scripts/ui/JobTalentView.gd`（推荐约定 `<tid>.png` + `ResourceLoader.exists` 软回落，无需改 `JobTalentSystem.gd` 白名单或 `.tres`）。
   - 战斗半身像 → `scripts/ui/BattleScene.gd`（新增独立 `TextureRect` 展示层，映射 `job_id` / `hero_2` / 认错布尔态；保留 `PixelUnitSprite` 网格舞台不动；若改 `_create_roster_row` 行布局先核对 `test_o01_visual` 等布局断言）。
   - 光照遮罩 → `scripts/ui/DungeonMap.gd`、可选 `scripts/ui/BattleScene.gd`（`mouse_filter=IGNORE`、节点 `TEXTURE_FILTER_LINEAR`、放在文字与按钮之下或只覆盖背景层；数值只读 `scripts/dungeon/LightSystem.gd`）。
5. **串行导入与门禁**：PNG 落盘后由主控 **GateV2** 在串行时段统一运行 Godot `--import` 生成 `.import`、复跑 `verify_batch2_assets_v2.py`、`verify_assets_overnight.py` 与 `./run_headless_checks.sh`。本 Agent 未运行上述导入与全量门禁。
