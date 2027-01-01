# 城邦美术缺口清单与生成提示词（V4-24 TownMap）

模型只读取 `scripts/ui/TownMap.gd` 中登记的 11 条 `res://` 路径；同名文件落盘后占位节点自动消失，无需改代码。
启动日志（`logs/test_v417_town_map.log` 第 3 行）会逐项列出仍缺的文件。

> **状态（2027-01-01）：11 项已全部收齐并落盘**（来源 `town_map_v4-24_images.zip`）。源图处理：2 张底图实为 JPEG（误用 `.png` 扩展名）1344×756 → 解码后缩到 **1280×720** 存为真 PNG；3 张徽章 1024×1024 → 裁切后缩到 **32×32**（`badge_quest` 原图已满幅）；6 张建筑图标 1024×1024 → 裁掉噪点透明边后先以 LANCZOS 缩到 48×48，**再于 V4-25P 替换为 48px 原生像素稿**（见下）。占位清单已清零，`test_v417_town_map` 走「文件存在」分支（131 断言全绿）。可选皮肤 `hero_1_paladin/monk.png` 仍未交付。
>
> **V4-25S 底图替换（2027-01-01）**：`assets/env/town_a_map.png` 已换成新版村镇手绘截图（1344×756 JPEG → LANCZOS 1280×720 PNG）；`TownMap.BUILDINGS` 的 6 组锚点/门口坐标按新图地标重新对齐（公会=告示板、教堂=正门、酒馆=露台、锻造坊=炉棚、民宅=南侧红顶屋、城门=西侧石塔），其余资源未动。
> **V4-26 室内视图（2027-01-01）**：TownHub 去掉常驻侧栏，点击地图建筑 → 走到门口 → 询问「是否进入」→ 进入后显示**建筑内部立绘 + 功能选项**。新增 6 张室内立绘 `assets/ui/buildings/interior_{guild,church,inn,shop,house,gate}.png`（960×540，16:9 像素场景，无文字/无 UI），当前缺图时室内左侧显示带字形与 `res://` 路径的占位面板，`logs/test_v417_town_map.log` 的 `pending assets` 会列出 6 个缺口，落盘后自动替换。
>
> **V4-25P 图标规格**：6 张 `assets/ui/buildings/*.png` 均为 48×48、透明底（alpha 二值 0/255）、每张 16 色调色板（对 1024 源稿做 k-means 取色后逐像素吸附、硬边无色阶）、无抗锯齿，1:1 最近邻显示下零缩放；`UiTheme.make_style(..., margin=0)` 使图标内容区正好 48×48，游戏内不会二次缩放。轮廓与配色与 1024 源稿一致，仅去除了 AI 源图的马赛克噪点与抗锯齿过渡色。

## 1. 缺口清单

| # | 文件路径（精确） | 尺寸 | 用途 | 阻塞 |
|---|---|---|---|---|
| 1 | `assets/env/town_a_map.png` | 1280×720 | 城邦 A「晨风哨站」底图 | 是 |
| 2 | `assets/env/town_b_map.png` | 1280×720 | 城邦 B「灰岩城」底图 | 是 |
| 3 | `assets/ui/buildings/guild.png` | 48×48 透明 | 冒险者公会图标（徽章：委托） | 是 |
| 4 | `assets/ui/buildings/church.png` | 48×48 透明 | 教堂·疗养院图标 | 是 |
| 5 | `assets/ui/buildings/inn.png` | 48×48 透明 | 酒店·酒馆图标（徽章：补给） | 是 |
| 6 | `assets/ui/buildings/shop.png` | 48×48 透明 | 商店·锻造坊图标（徽章：升级） | 是 |
| 7 | `assets/ui/buildings/house.png` | 48×48 透明 | 民宅图标（他城情报） | 是 |
| 8 | `assets/ui/buildings/gate.png` | 48×48 透明 | 城门·驿站图标 | 是 |
| 9 | `assets/ui/icons/badge_quest.png` | 32×32 透明 | 状态徽章：可接委托（金） | 是 |
| 10 | `assets/ui/icons/badge_upgrade.png` | 32×32 透明 | 状态徽章：可升级（紫） | 是 |
| 11 | `assets/ui/icons/badge_supply.png` | 32×32 透明 | 状态徽章：补给不足/可补（青） | 是 |
| 12 | `assets/battle/heroes/hero_1_paladin.png` | 256×320 | 可选：圣骑系转职皮肤表 | 否（回退 `hero_1.png`） |
| 13 | `assets/battle/heroes/hero_1_monk.png` | 256×320 | 可选：武僧系转职皮肤表 | 否（回退 `hero_1.png`） |

## 2. 统一风格锚点（所有提示词共用）

- 参考：`assets/dungeon/icons/node_town.png`（图标密度）、`assets/battle/heroes/hero_1.png`（描边与像素颗粒）、`assets/dungeon/backgrounds/bg_town_a.png`（色板）。
- 画风：chunky pixel art，可见像素块；深棕描边 `#2A1A12`；平涂 2–3 阶明暗，不要渐变、发光、景深、写实材质；无抗锯齿。
- 色板：金 `#F5C96B`、青 `#6BD6FF`、绿 `#73E0A1`、红 `#F0756E`、紫 `#B896FF`；天空蓝 `#6FC4E8`、陶瓦红 `#C0492C`、石墙米褐 `#9C8B6E`、土黄 `#D9B36A`、草地绿 `#6FA84E`。
- 硬约束：任何图里都不要出现文字、数字、字母、水印、UI 边框；图标一律透明背景（RGBA），主体四周留 1–2px 透明边；地图**不要画建筑/人物/图标**（建筑由 48px 图标叠加显示）。
- 通用负向词（Negative）：
  `text, letters, numbers, watermark, logo, UI frame, 3D render, photorealistic, smooth gradient, glow, blur, anti-aliasing, soft shading, anime, painterly, isometric 3D, extra details, clutter`

---

## 3. 地图底图

`TownMap` 把底图整幅铺满地图区（`STRETCH_SCALE` + 最近邻），6 个建筑图标按**归一化锚点**叠在底图上，每个图标 48×48，图标下方 48–64px 处还有一行带描边的名字标签。因此底图只需提供「地形 + 街道 + 空地」，在锚点位置留出干净的落脚空地。

### 锚点坐标（按 1280×720 画布换算）

| 建筑 | 锚点 (x,y) | 图标覆盖区（左上→右下） | 门口落点（小队走到这里） | 底图要求 |
|---|---|---|---|---|
| guild 公会 | 0.34, 0.34 | (411,245)→(459,293) | (435,331) | 石板小广场 + 公告栏空地，最宽的路口 |
| church 教堂 | 0.62, 0.16 | (770,115)→(818,163) | (794,202) | 北侧高地/石阶坡地，略抬升的台地 |
| inn 酒馆 | 0.60, 0.52 | (744,374)→(792,422) | (768,461) | 中央广场东北角，露天酒桌/木桶 |
| shop 商店 | 0.80, 0.32 | (1000,230)→(1048,278) | (1024,317) | 东侧铁匠区，烟熏地砖/熔炉基座 |
| house 民宅 | 0.38, 0.66 | (462,475)→(510,523) | (486,562) | 南侧小巷口小院，篱笆与晾衣绳 |
| gate 城门 | 0.12, 0.60 | (130,432)→(178,480) | (154,518) | 西侧木栅/石墙缺口，土路出城延伸出画面 |
| plaza 广场 | 0.50, 0.62 | — | (640,446) 小队起点 | 中央石板广场，四通八达的汇聚点 |

> 图标左上角 = 锚点 (x×1280, y×720) 再左移 24px；图标下方 48–64px 是名字标签（宽 88px，居中于图标），这两块区域要留干净地面。

> 备注：地图区实际显示时会按面板布局被轻微水平压缩（约 1.78 → 1.55 宽高比），圆会略呈椭圆；构图把关键地形放在中央 90% 内即可。画面上沿约 30px、右侧约 20% 会被顶栏与右侧面板遮住，这些区域画普通地面/远景即可。

### 3.1 `assets/env/town_a_map.png` — 晨风哨站（1280×720）

中文提示词：
```
俯视带一点斜角的像素风城镇地面地图，1280x720。清晨暖色调，天空蓝与暖阳黄绿。画面只画地形与街道，绝对不要画房子、人物、图标、文字。中心 (640,446) 是石板铺成的中央广场，四条石板路从广场通向四个方向；西北 (435,270) 有带木公告栏底座的石板小广场；北偏东 (794,139) 是抬高两级的石阶台地；东北 (768,398) 广场边有木桶与长凳；东侧 (1024,254) 是烟熏色石砖的铁匠铺地，带圆形熔炉基座；西南 (486,499) 是有篱笆与菜畦的小院空地；西侧 (154,456) 是木栅栏城墙的缺口，一条土路向西延伸出画面。四周点缀阔叶树、草丛、花圃、木栅栏、水井与小溪，边缘略暗。16-bit 像素艺术，圆润色块，深棕描边，平涂上色，可见像素颗粒，无抗锯齿，不要文字。
```
English prompt：
```
Top-down 3/4 view pixel art town ground map, 1280x720, early-morning warm palette. TERRAIN, STREETS AND EMPTY LOTS ONLY — no buildings, no houses, no people, no icons, no text, no UI. A cobblestone central plaza at (640,446) with four paved roads radiating out; a small cobble court with a wooden noticeboard base at (435,270); a stone-stepped raised terrace at (794,139); barrels and benches by the plaza edge at (768,398); sooty stone brick smithy floor with a round forge plinth at (1024,254); a fenced cottage yard with vegetable patch at (486,499); a gap in a wooden palisade wall on the west at (154,456) with a dirt road running off-canvas. Scatter broadleaf trees, grass tufts, flower beds, low fences, a well and a small stream around, slightly darker toward the edges. 16-bit pixel art, chunky rounded shapes, dark brown outline, flat cel shading, visible pixels, no anti-aliasing.
```
Negative 用通用负向词，追加：`buildings, houses, roofs, walls with windows, characters, sprites, UI, minimap, excessive detail`。

### 3.2 `assets/env/town_b_map.png` — 灰岩城（1280×720）

中文提示词：
```
俯视带一点斜角的像素风城镇地面地图，1280x720，冷灰蓝石板色调，阴天傍晚氛围，远处带一点暖窗灯光感但不要画窗户。只画地形与街道，绝对不要画房子、人物、图标、文字。中心 (640,446) 是石砌中央广场，中央有圆形干涸喷泉基座；西北 (435,270) 市政厅前广场，立着空旗杆基座；北偏东 (794,139) 是带石阶的高台礼拜堂地基；东北 (768,398) 港口酒馆地板，木栈板与鱼篓；东侧 (1024,254) 工坊区，煤渣地面与熔炉基座；西南 (486,499) 石砌民宅小院，晾衣绳与木桶；西侧 (154,456) 是高石墙的城门缺口，石板路向西延伸出画面；东南角画一段运河与石码头，停着空小船。建筑灰岩块、苔藓、木栅、水洼点缀，边缘略暗。16-bit 像素艺术，深棕描边，平涂上色，可见像素颗粒，无抗锯齿，不要文字。
```
English prompt：
```
Top-down 3/4 view pixel art town ground map, 1280x720, cool slate-blue palette, overcast dusk mood. TERRAIN AND STREETS ONLY — no buildings, no houses, no people, no icons, no text, no UI. Stone-paved central plaza at (640,446) with an empty circular fountain basin; a paved court with an empty flagpole base at (435,270); a raised chapel terrace with stone steps at (794,139); a wooden plank wharf-tavern floor with fish baskets at (768,398); a cinder workshop yard with forge plinth at (1024,254); a small stone-walled cottage yard with laundry line and barrels at (486,499); a tall stone-wall gate gap on the west at (154,456) with a cobble road running off-canvas; a canal segment with a stone quay and an empty moored boat in the south-east corner. Grey rock blocks, moss, low fences and puddles as accents, edges slightly darker. 16-bit pixel art, dark brown outline, flat cel shading, visible pixels, no anti-aliasing.
```
Negative 同上。

---

## 4. 建筑图标（48×48，透明底，1:1 显示、最近邻过滤）

每张画一个**整栋小建筑**（不是单件道具）：正面略俯视、轮廓一眼可辨、单色主调呼应 UI 强调色，深棕描边 `#2A1A12`，底部留 1–2px 接地阴影。不要文字、不要招牌文字（招牌用图形符号）。

通用提示词尾巴：`48x48 pixel art icon, single small building, 3/4 front view, dark brown outline #2A1A12, flat cel shading, 3-4 tones, transparent background, crisp pixels, no text, no anti-aliasing, centered with 2px padding`
通用 Negative：`text, letters, signpost text, watermark, background scene, ground, sky, multiple buildings, 3D, gradient, glow, blur, antialiasing`

| 文件 | 中文提示词 | English prompt |
|---|---|---|
| `guild.png` | 48x48 像素图标，冒险者公会小楼：木石结构双层小屋，正门挂交叉双剑盾形木牌，屋顶插一面金色小旗，暖金色瓦顶与米褐木墙，门口台阶，深棕描边，平涂，透明背景，无文字。 | 48x48 pixel art icon, adventurer guild hall: two-storey timber-and-stone cottage, crossed-swords shield plaque above the door, small gold pennant on the roof, warm golden-brown roof, tan timber walls, front steps. Dark brown outline, flat cel shading, transparent background, crisp pixels, no text. |
| `church.png` | 48x48 像素图标，教堂疗养院：白色石砌小礼拜堂，尖顶钟楼与十字架，青色花窗玻璃，拱形木门，浅灰蓝瓦顶，深棕描边，平涂，透明背景，无文字。 | 48x48 pixel art icon, chapel sanatorium: small white stone chapel with a pointed steeple and cross, cyan stained-glass window, arched wooden door, pale blue-grey slate roof. Dark brown outline, flat cel shading, transparent background, crisp pixels, no text. |
| `inn.png` | 48x48 像素图标，酒馆：暖绿遮阳篷的木结构小楼，挂一只冒着白气的木酒杯招牌，烟囱与暖黄窗户，陶红瓦顶，深棕描边，平涂，透明背景，无文字。 | 48x48 pixel art icon, tavern inn: timber-framed house with a warm green awning, a hanging wooden mug sign with a wisp of steam, chimney and warm yellow windows, terracotta roof. Dark brown outline, flat cel shading, transparent background, crisp pixels, no text. |
| `shop.png` | 48x48 像素图标，铁匠铺：矮石屋与紫色布篷，门口放铁砧与锤子，烟囱冒一缕灰烟，炉口透出橙光，紫灰瓦顶，深棕描边，平涂，透明背景，无文字。 | 48x48 pixel art icon, blacksmith shop: squat stone shed with a purple awning, anvil and hammer by the door, chimney puffing grey smoke, orange forge glow at the furnace mouth, purple-grey roof. Dark brown outline, flat cel shading, transparent background, crisp pixels, no text. |
| `house.png` | 48x48 像素图标，民宅：朴素单层木屋，米白灰泥墙与红褐陶瓦顶，木门小窗，窗台一盆绿植，篱笆角，深棕描边，平涂，透明背景，无文字。 | 48x48 pixel art icon, modest town house: plain single-storey cottage, cream plaster walls, red-brown tiled roof, small wooden door and window, a potted plant on the sill, bit of fence. Dark brown outline, flat cel shading, transparent background, crisp pixels, no text. |
| `gate.png` | 48x48 像素图标，城门驿站：木栅与石基的拱形城门，门洞透出后方土路，门楼插暗红小旗，挂一盏提灯，深棕描边，平涂，透明背景，无文字。 | 48x48 pixel art icon, town gate post: arched gate built of stone base and wooden palisade, dirt road showing through the arch, small dark-red banner on top, hanging lantern. Dark brown outline, flat cel shading, transparent background, crisp pixels, no text. |

---

## 5. 状态徽章（32×32，透明底，单主色，实际显示 20×20）

要求：一个剪影级图形，单色主体 + 深棕描边 + 细白高光，缩到 20px 仍能认出形状；圆角底板用深色（`#1A120C`）保证压在地图上不糊。不要文字。

| 文件 | 主色 | 中文提示词 | English prompt |
|---|---|---|---|
| `badge_quest.png` | 金 `#F5C96B` | 32x32 像素徽章，圆形深色底板上一个粗体金色感叹号，带深棕描边与 1px 高光，透明背景，无文字、无渐变，极限简化，缩到 20px 仍清晰。 | 32x32 pixel art badge, bold golden exclamation mark on a dark circular disc, dark brown outline, 1px highlight, transparent background, flat colors, no text, no gradient, readable at 20px. |
| `badge_upgrade.png` | 紫 `#B896FF` | 32x32 像素徽章，菱形深色底板上一个粗体紫色向上箭头（双节递增箭头），深棕描边，透明背景，无文字、无渐变，极限简化，缩到 20px 仍清晰。 | 32x32 pixel art badge, bold purple up-arrow (two stacked chevrons) on a dark diamond disc, dark brown outline, transparent background, flat colors, no text, no gradient, readable at 20px. |
| `badge_supply.png` | 青 `#6BD6FF` | 32x32 像素徽章，圆形深色底板上一个粗体青色干粮袋/面包图形，袋口扎绳，深棕描边，透明背景，无文字、无渐变，极限简化，缩到 20px 仍清晰。 | 32x32 pixel art badge, bold cyan supply pouch (tied ration sack) on a dark circular disc, dark brown outline, transparent background, flat colors, no text, no gradient, readable at 20px. |

通用 Negative：`text, letters, numbers, thin lines, gradient, glow, blur, antialiasing, complex detail, multiple symbols`

---

## 6. 可选：转职皮肤表（非阻塞，缺则回退 `hero_1.png`）

`assets/battle/heroes/hero_1_paladin.png` / `hero_1_monk.png`：256×320，与 `hero_1.png` 同版式的 4 列 × 5 行（每格 64×64，共 20 帧：待机/移动/攻击/受击/倒地），角色轮廓、朝向与帧序必须与 `hero_1.png` 一致，只换服装与武器。

- paladin（圣骑）：白底金边板甲 + 金色纹章盾 + 单手剑，保留英雄 1 的棕发与披风轮廓。
- monk（武僧）：赭黄短打布衣 + 绑腿 + 拳套/短棍，去掉长剑与重甲，保留英雄 1 的头身比例与发型轮廓。
- 提示词骨架：`64x64 sprite sheet frame, chibi pixel art hero, 4 columns x 5 rows, same pose layout as hero_1.png, dark brown outline, flat cel shading, transparent background, no text`（逐帧重绘，不建议整表一次生成）。
- Negative：`text, multiple characters per frame, 3D, realistic proportions, gradient, blur`

---

## 7. 落盘与验收

1. 按上表路径原样放置 PNG（仅小写文件名；不要手写 `.import`，导入时自动生成）。
2. 运行 `./run_headless_checks.sh`：`project_import` 会为新图生成 `.import`；`logs/test_v417_town_map.log` 第 3 行的 `pending assets:` 列表应逐项减少直至消失；占位节点（`IconPlaceholderGlyph` / `StatusBadgePlaceholder`）自动换成贴图，测试断言自动切到「文件存在」分支。
3. 人工检查点：48px 图标在 1280×720 画布下轮廓可辨、描边不断；徽章缩到 20px 仍可辨；底图锚点处没有抢眼的纹理（否则会和图标/名字标签打架）。


---

## 8. 建筑内部立绘（V4-26 新增，960×540，16:9 像素场景，无文字）

> 面向 Nano Banana 的可直接粘贴版本见 `docs/ART_PROMPTS_V4-26_INTERIORS.md`（含风格锁定段、留白/路牌画法等成图要点）；本节保留交付契约与双语原文。

进入建筑后左侧约 66% 区域显示该建筑内部立绘（最近邻 / 等比居中，`TextureRect.STRETCH_KEEP_ASPECT_CENTERED`），右侧为功能选项面板。立绘里**不要画人物与文字/招牌字**，只画空场景与氛围道具；角色由 UI 不叠加（如需可后续加）。
通用要求：chunky pixel art，深棕描边 `#2A1A12`，平涂 2–3 阶明暗，无抗锯齿、无渐变、无景深；构图重心略偏左/中，四角略暗；不要出现文字、数字、字母、水印、UI 边框。
通用 Negative：`text, letters, numbers, watermark, logo, UI frame, HUD, characters, people, 3D render, photorealistic, smooth gradient, glow, blur, anti-aliasing, soft shading, anime, painterly, isometric 3D, clutter`

| 文件（精确路径） | 用途 | 中文提示词 | English prompt |
|---|---|---|---|
| `assets/ui/buildings/interior_guild.png` | 冒险者公会 | 960x540 像素风室内场景，冒险者公会大厅：暖木梁与米褐石墙，左侧整面委托告示板钉满羊皮纸悬赏单（只画图钉与纸形，不要字），正前方长木柜台与账本羽毛笔，右侧武器架（长剑/盾/头盔）与楼梯扶手，头顶吊着暖金灯笼，地板木纹与地毯，墙角木桶与旗帜，暖金色调，空场景无人物，无文字，深棕描边，平涂，16-bit 像素艺术。 | 960x540 pixel art interior scene, adventurer guild hall: warm timber beams and tan stone walls, a large quest notice board covered with pinned parchment sheets (shapes and pins only, no text) on the left wall, a long wooden counter with ledger and quill ahead, weapon rack with swords, shields and helmets on the right, staircase railing, hanging warm-gold lanterns, plank floor with a woven rug, barrels and a pennant in the corner, warm golden palette, empty room without people, no text, dark brown outline, flat cel shading, 16-bit pixel art. |
| `assets/ui/buildings/interior_church.png` | 教堂·疗养院 | 960x540 像素风室内场景，教堂疗养院礼拜堂：白色石砌拱顶与细柱，正前方青色花窗玻璃透进冷光，木质长椅两列，右侧铺白色亚麻床单的疗养床与药草香炉（青烟），左侧祈祷台与蜡烛架，地板石板与窄地毯，青蓝与米白色调，空场景无人物，无文字，深棕描边，平涂，16-bit 像素艺术。 | 960x540 pixel art interior scene, chapel sanatorium: white stone arches and slender pillars, a tall cyan stained-glass window casting cool light ahead, two rows of wooden pews, a nursing bed with white linen sheets and a herbal incense burner with a wisp of smoke on the right, a prayer desk with candle rack on the left, stone tile floor with a narrow rug, cyan and cream palette, empty room without people, no text, dark brown outline, flat cel shading, 16-bit pixel art. |
| `assets/ui/buildings/interior_inn.png` | 酒店·酒馆 | 960x540 像素风室内场景，中世纪酒馆大厅：暖绿遮阳帘与木梁，正前方吧台后方酒桶架与一排木酒杯，吧台上冒着热气的炖锅与面包篮，两侧木桌椅与长凳，墙上暖黄壁灯与壁炉火光，木地板与兽皮小毯，暖棕与草绿色调，空场景无人物，无文字，深棕描边，平涂，16-bit 像素艺术。 | 960x540 pixel art interior scene, medieval tavern hall: warm green awning cloth and timber beams, a bar counter with stacked barrels and a row of wooden mugs behind it, a steaming stew pot and bread basket on the counter, wooden tables and benches on both sides, warm yellow wall lamps and a lit fireplace, plank floor with a small hide rug, warm brown and grass-green palette, empty room without people, no text, dark brown outline, flat cel shading, 16-bit pixel art. |
| `assets/ui/buildings/interior_shop.png` | 商店·锻造坊 | 960x540 像素风室内场景，铁匠铺与整备商店：左侧石砌熔炉与风箱，橙红炉火与铁砧、大铁锤，墙上挂铁钳与剑坯，正中木柜台摆着布匹包扎卷、药瓶与钱箱，右侧货架（头盔/护甲/紫色布篷），烟囱与悬吊铁链，紫灰与暖橙对比色调，空场景无人物，无文字，深棕描边，平涂，16-bit 像素艺术。 | 960x540 pixel art interior scene, blacksmith forge shop: a stone furnace with bellows on the left, orange-red forge fire, anvil and heavy hammer, tongs and blade blanks on the wall, a central wooden counter with bandage rolls, potion bottles and a coin box, shelves with helmets, armor and purple cloth drapes on the right, chimney and hanging chains, purple-grey and warm orange contrast palette, empty room without people, no text, dark brown outline, flat cel shading, 16-bit pixel art. |
| `assets/ui/buildings/interior_house.png` | 民宅 | 960x540 像素风室内场景，朴素民居客厅：米白灰泥墙与木梁，靠墙一座小壁炉与柴堆，圆形木餐桌两把椅子，窗台绿植与暖黄格子窗帘，墙上挂着空相框与干花束，地板编织地毯与木箱，角落一张铺红褐毯子的长榻，米白与红褐陶土色调，温馨，空场景无人物，无文字，深棕描边，平涂，16-bit 像素艺术。 | 960x540 pixel art interior scene, modest town house living room: cream plaster walls with timber beams, a small fireplace with firewood stack, a round wooden dining table with two chairs, potted plant on the windowsill with warm yellow checkered curtains, empty picture frames and dried flowers on the wall, woven rug and wooden chest on the floor, a daybed with red-brown blanket in the corner, cream and terracotta palette, cozy, empty room without people, no text, dark brown outline, flat cel shading, 16-bit pixel art. |
| `assets/ui/buildings/interior_gate.png` | 城门·驿站 | 960x540 像素风室内/半开放场景，城门驿站门楼内：厚石墙与拱形门洞，门洞外可见土路、木栅栏与远处绿色树冠（明亮晨光），墙边挂着提灯与暗红小旗，值班木桌与路牌架（图形路牌不要字），长木凳与麻袋行李，偶有暖黄灯晕，石灰色与暗红色调，空场景无人物，无文字，深棕描边，平涂，16-bit 像素艺术。 | 960x540 pixel art half-open interior scene, town gate post guard hall: thick stone walls with an arched gateway opening onto a dirt road, wooden palisade and distant green tree crowns in bright morning light, hanging lanterns and small dark-red pennants on the wall, a duty desk and a signpost rack (pictographic signs only, no letters), long wooden bench and burlap travel sacks, warm lantern glow accents, grey stone and dark red palette, empty room without people, no text, dark brown outline, flat cel shading, 16-bit pixel art. |

落盘后：`./run_headless_checks.sh` 的 `project_import` 自动生成 `.import`；`logs/test_v417_town_map.log` 中对应 `interior_<id>.png` 从 `pending assets` 消失；室内左侧占位面板（`InteriorArtPlaceholder`）自动换成 `InteriorIllustration`（`test_v417` 的 `placeholder.visible == not ResourceLoader.exists(path)` 断言自动翻转）。

---

## 9. 城邦B（灰岩城）建筑锚点覆盖表（V4-31）

两城共用 6 个建筑图标与室内立绘契约，但底图地标不同。`scripts/ui/TownMap.gd` 的 `TOWN_ANCHORS[&"city_b"]` 为 `assets/env/town_b_map.png`（1280×720）单独定义归一化坐标；`city_a` 仍用 `BUILDINGS` 默认表，切城自动切换并可逆回退。

| 建筑 | 锚点（图标左上 = 锚点 - 24px） | 门口（小队落点 / 直线寻路终点） | 对应灰岩城地标 |
|---|---|---|---|
| `guild` 冒险者公会 | `(0.29, 0.22)` | `(0.37, 0.35)` | 西北石砌围院与中央告示台、石阶 |
| `church` 教堂·疗养院 | `(0.71, 0.11)` | `(0.64, 0.24)` | 东北高石台与石阶 |
| `inn` 酒店·酒馆 | `(0.90, 0.17)` | `(0.88, 0.32)` | 东北木栈货台与木梯 |
| `shop` 商店·锻造坊 | `(0.84, 0.60)` | `(0.78, 0.72)` | 东侧锻造院（铁砧/水井） |
| `house` 民宅 | `(0.28, 0.72)` | `(0.30, 0.88)` | 西南洗衣晾布小院 |
| `gate` 城门·驿站 | `(0.13, 0.31)` | `(0.13, 0.47)` | 西侧门楼与横向驿道入口（主角初始站位） |

若替换 `town_b_map.png`，请按新地标同步上表 6 组 `anchor/door`（保持 `door.y > anchor.y` 且锚点间距 > 0.12）；`tools/test_v417_town_map_headless.gd` 校验归一化范围、门口在锚点下方、互不重叠与切城回退。
