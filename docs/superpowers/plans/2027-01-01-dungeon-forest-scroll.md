# Dungeon Forest Scroll Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the dungeon exploration screen with a 16:9 forest scroll stage, compact top status, and two-column bottom console while preserving exploration and save behavior.

**Architecture:** Add a focused `DungeonStage` presentation control; keep route/session/business operations in `DungeonMap`. Integrate the new stage and console in one UI pass, then migrate headless assertions and run the full gate.

**Tech Stack:** Godot 4.7.2, GDScript 2.0, existing `PixelUnitSprite`, `PartySpriteStrip`, `UiBuilder`, `UiTheme`, and headless scripts.

**Spec:** `docs/superpowers/specs/2027-01-01-dungeon-forest-scroll-design.md`

## Global Constraints

- Do not modify `scripts/combat/`.
- Keep existing route, node, battle, retreat, camp, supply, day, and save/load business semantics.
- Preserve `LightSystem` and save fields; remove light-related exploration presentation only.
- Godot 4.7.2; type new GDScript declarations.
- Keep all visible Buttons and Labels inside 1280×720; clip world art and character sprites to the stage.
- Gate command: `./run_headless_checks.sh`; save output under `logs/` per `AGENTS.md`.

## Review Focus

- Repeated left/right input at route endpoints must clamp without changing `current_node`, day, or supplies; test in Task 1.
- `refresh()` after route changes, battle return, and side-branch splice must rebuild stage anchoring from session state; test in Task 2.
- Short routes and missing/empty roster entries must not create out-of-bounds sprites or invalid stage state; test in Task 1.
- Suspended battle and town-return controls must remain reachable alongside the requested actions; test in Task 2.
- Save/load must preserve existing light/supply fields although the exploration UI no longer displays them; test in Task 3.

---

## File Responsibilities

- Create `scripts/ui/DungeonStage.gd`: clipped layered scroll viewport, stage-local directional input and movement, party standing sprites, encounter silhouette, stage state query.
- Modify `scripts/ui/DungeonMap.gd`: compose the stage, render compact top status and two bottom consoles, own existing business actions and route graph interactions, remove exploration-only light presentation.
- Modify `scripts/ui/UiTheme.gd` only if required to provide a focused reusable dark-teal/brass stage or console style.
- Modify dungeon/UI headless tests to assert the new visible contract and preserve existing business/save checks.
- Modify `run_headless_checks.sh` only if a dedicated stage test is added; next available test bit is 26 (`67108864`).

### Task 1: Implement the Scroll Stage Component

**Files:**
- Create: `scripts/ui/DungeonStage.gd`
- Test: `tools/test_dungeon_headless.gd` (stage-specific tests only; do not restructure the screen yet)

**Interfaces:**
- Consumes: `PixelUnitSprite.set_unit(unit_id: StringName, is_player: bool, job_id: StringName, archetype: StringName, apology: bool)` and `play_state(state: StringName, force: bool = false, hide_after: bool = false)`; existing stage roster data and encounter metadata.
- Produces: `class_name DungeonStage extends Control`; `setup(roster: Array, nodes: Array[Dictionary], current_node: int, encounter_text: String) -> void`; `refresh_stage(roster: Array, nodes: Array[Dictionary], current_node: int, encounter_text: String) -> void`; `stage_state() -> Dictionary` with `scroll_x: float`, `waypoint_index: int`, `party_facing: int`, `party_count: int`.
- Direction input changes presentation state only. `setup`/`refresh_stage` re-anchor using `current_node`; `move_to_waypoint(index: int) -> void` animates to node anchor after business advancement.

- [ ] **Step 1: Add failing stage contract assertions** in `tools/test_dungeon_headless.gd`: stage clips child art; stage state reports roster count and current waypoint; left/right moves change `scroll_x`/facing while leaving session node, day, and supplies unchanged; repeated movement clamps to stage range.
- [ ] **Step 2: Run the targeted dungeon test** with Godot `--headless --path . --script res://tools/test_dungeon_headless.gd`; confirm only new stage contract assertions fail.
- [ ] **Step 3: Implement `DungeonStage`** using two or more differently scrolling layers assembled from route `bg_key` plates, a continuous ground strip, stage-clipped `PixelUnitSprite` party, and a forward encounter silhouette. Keep stage-local `←/→` and `A/D` input out of route/session mutation.
- [ ] **Step 4: Run the targeted dungeon test**; expect stage assertions and prior dungeon assertions to pass.
- [ ] **Step 5: Commit** only the stage component and its stage-specific test changes.

### Task 2: Integrate the New Dungeon Screen Layout

**Files:**
- Modify: `scripts/ui/DungeonMap.gd`
- Modify: `scripts/ui/UiTheme.gd` only for missing reusable styles
- Test: `tools/test_dungeon_headless.gd` (layout/interaction contract only)

**Interfaces:**
- Consumes: `DungeonStage.setup`, `refresh_stage`, `move_to_waypoint`, and `stage_state` from Task 1.
- Produces: stable controls for top status, route graph, action console, inventory/supplies, one-line log, and existing save/load/camp/retreat/continue/town-return handlers.

- [ ] **Step 1: Add failing layout assertions**: assert top status includes bounty/current location/day, party strip and sound control remain; bottom-left contains all existing action entry points and supply/inventory/log; bottom-right exposes graph links `1→2→(3/5)→4→6→7`; assert the exploration light/torch/risk widgets and vignette/halo are absent; assert visible buttons and labels fit the viewport.
- [ ] **Step 2: Run the targeted dungeon test**; confirm new layout assertions fail against the old layout.
- [ ] **Step 3: Rebuild `DungeonMap._ready()`** into compact top bar, clipped `DungeonStage`, left action console, and right fork graph; retain existing signal names and handler business logic. Place supplies in the left console, retain `PartySpriteStrip`, and remove exploration-only light/torch/multiplier/vignette UI. Keep route graph selection separate from node commitment.
- [ ] **Step 4: Wire `refresh()` and `_on_advance()`** so refresh re-anchors from session state and advance commits business state synchronously before animating the stage to the next waypoint; direction input alone never mutates session state.
- [ ] **Step 5: Run targeted dungeon, scenes, and UI playthrough tests**; expect all updated layout and existing flow assertions to pass.
- [ ] **Step 6: Commit** only the screen/theme changes and associated layout test changes.

### Task 3: Migrate Cross-Screen Visual and Light UI Assertions

**Files:**
- Modify: `tools/test_o01_visual_headless.gd`
- Modify: `tools/test_v413_intercity_headless.gd`
- Modify: `tools/test_ui_playthrough_headless.gd`
- Modify: `tools/test_p0_wiring_feedback_headless.gd` only if needed
- Modify: `tools/test_save_headless.gd` only if needed

**Interfaces:**
- Consumes: final integrated DungeonMap control names and `DungeonStage.stage_state()` from Tasks 1–2.
- Produces: tests that assert the new stage/console presentation while retaining business, overlay safety, saved light/supply round-trip, battle continuation, and retreat expectations.

- [ ] **Step 1: Replace old visual-only assertions** for the dungeon status strip, light gauge, vignette, torch halo, and stage portrait row with checks for the top bar, clipped stage, visible party, and new console bounds.
- [ ] **Step 2: Preserve save and flow assertions** for sidecar light/supply round-trip, `_on_advance` supply cost, camp, retreat, continue battle, and return-to-town controls; remove only assertions that require obsolete exploration light widgets or a torch UI action.
- [ ] **Step 3: Run each changed test individually** using its matching `res://tools/test_*_headless.gd` command; expect zero failures and no `SCRIPT ERROR`.
- [ ] **Step 4: Commit** the cross-screen test migration.

### Task 4: Full Integration Acceptance

**Files:**
- Modify ledgers and memory note as required by `AGENTS.md` after implementation is accepted.

- [ ] **Step 1: Run `./run_headless_checks.sh`**, directing complete output to a new `logs/` file; expect exit code 0, all steps PASS, and no `SCRIPT ERROR`.
- [ ] **Step 2: Verify the resulting UI at 1280×720**: inspect that stage layers scroll in parallax, party sprites remain clipped and foot-aligned, the encounter cue stays visible ahead, and both bottom consoles fit.
- [ ] **Step 3: Inspect the diff** for `scripts/combat/` changes, unintended save/schema edits, or generated files; resolve any scope violations before completion.
- [ ] **Step 4: Update project ledgers and workspace memory, commit code then ledger docs, push and confirm clean status** per `AGENTS.md`.

---

## 2027-01-02 修订拆分（按用户最新指令重排，替代原 Task 1–4 未完成部分）

原 Task 1（`93ad072`）与 Task 2（`da38c33`）已落地初版舞台和双栏界面，但需按 2027-01-02 用户追加指令（见 spec 同名章节）重做并补齐测试迁移：

- **Task A（舞台组件）**：重构 `scripts/ui/DungeonStage.gd`（`StageBaseBackdrop` + 多层 ScrollRig 离屏回收无缝循环 + `PartyStageRig` + 扬尘 + 敌群剪影高亮与 `encounter_reached` 信号 + `_input`/`ui_left`/`ui_right`/A/D 连续与单步滚动，全 LINEAR）。新建 `tools/test_dungeon_stage_headless.gd` 并在 `run_headless_checks.sh` 注册为第 27 步（bit 26 = 67108864）；从 `tools/test_dungeon_headless.gd` 仅删除 `_test_dungeon_stage_scroll_v437` 函数及其调用点与只被它使用的辅助函数（若其它测试不用）。Task A 必须保证 `test_dungeon_stage_headless.gd` 独立运行退出码 0。不改其它测试文件。
- **Task B（主界面集成与全量回归）**：重构 `scripts/ui/DungeonMap.gd`（四色 HUD、扁平 `NodeMapRow` 卡片+连接符、24px NEAREST 图标、移除火把消耗与遇敌倍率联动、伏击日志去倍率、`encounter_reached` 接入 `_on_advance` 并防重入，保留全部节点结算/岔路/存档/读档/继续战斗/返回据点与 `route_graph_state`/`march_feedback_state`/`stage_state` 等契约）。迁移以下测试文件中被明确移除的旧光照 UI/火把消耗/`_bg_banner` 单图断言，最大限度保留业务断言：`tools/test_dungeon_headless.gd`（剩余部分）、`tools/test_ui_playthrough_headless.gd`、`tools/test_o01_visual_headless.gd`、`tools/test_v413_intercity_headless.gd`、`tools/test_o04_design_headless.gd`、`tools/test_v402_encounters_headless.gd`、`tools/test_v408_route_items_headless.gd`。全量门禁 `./run_headless_checks.sh` 必须退出码 0。
- **Task C（全分支评审 + 视觉验收）**：独立评审 `aeecf9c..HEAD` 整体 diff；主 agent 1280×720 实机窗口截图核对视觉。
- **Task D（台账与推送收尾）**：更新三份台账、记忆日志，提交工作 commit 与 docs commit，推送远端并核对 `git status` 干净。
