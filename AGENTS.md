# AGENTS.md — Godot 4 MVP Collaboration Spec

## 1. Project Identity & Scope
- Engine: **Godot 4.x** (GDScript 2.0, typed annotations required).
- Genre Loop: Darkest Dungeon-style node exploration + Trails-style AT grid combat + Pastelia Stories-style quests, time limits, and cycle resets.
- MVP Priority: Core combat loop -> single-region exploration & retreat -> quest/time/cycle state machine. Do NOT introduce multiplayer, 3D pipelines, or sprawling world-map editors in MVP.

## 2. Architecture & Dependency Rules
- **Layer Isolation**:
  - `autoload/`: `EventBus`, `GameState`, `CycleManager`, `QuestManager`. Signals and state mutations only; NO scene tree queries or animation calls.
  - `scripts/combat/` & `scripts/dungeon/`: Pure `RefCounted` logic (`ATQueue`, `GridBoard`, `CombatResolver`, `LightSystem`, `CampResolver`). Must remain runnable without rendering nodes.
  - `scenes/`: Presentation and input orchestration only. Subscribe to `EventBus` and pure-logic return dicts; never mutate `.tres` templates at runtime.
- **Static vs. Runtime Split**:
  - `data/` holds immutable templates (`QuestData`, skill/character specs).
  - `CycleStateData` separates `Meta Progression` (preserved across cycles) from `Cycle Local` (reset on cycle start).
- **Signal Flow**:
  - `BattleScene` emits outcome payloads via `EventBus.battle_ended(result)`.
  - Time progression goes through `GameState.advance_days(n)` -> `EventBus.days_advanced(n)` -> `QuestManager` countdown/evolution.

## 3. Coding & Naming Conventions
- Scripts: `PascalCase.gd` with `class_name` for reusable resources/logic; `snake_case` for functions, variables, and `StringName` IDs (`&"flame_lance"`).
- Grid Coordinates: `Vector2i(x, y)` with bounds checked via `GridBoard.is_in_bounds()`.
- Combat Events: `CombatResolver.resolve_action()` returns `{"ok": bool, "events": Array[Dictionary]}`. On `&"downed"`, callers must sync `GridBoard.remove_unit()` and `ATQueue.set_alive(id, false)`.
- S-Craft Guard: Check `cp >= 100` and per-round interrupt cap before calling `ATQueue.request_s_craft_interrupt()`.

## 4. AI Agent Guardrails
- Keep diffs scoped to the requested module; preserve existing signal names and dictionary keys unless explicitly updated here.
- When adding a new skill or quest field, update both the JSON schema example and the corresponding `Resource` script in the same change.
- Prefer deterministic RNG injection (`rng: RandomNumberGenerator`) in combat/resolution helpers for repeatable tests.
- Never hardcode magic terrain or AT thresholds when `GridBoard` / `ATQueue` constants already define them.

## 5. Verification Checklist
- Run headless/unit checks on `ATQueue`, `GridBoard`, and `CombatResolver` (knockback >= 2 cancels cast, wall/unit collision damage, CP cap 100, stress break at 100).
- Confirm cycle reset clears `world_flags` and `quest_states` while retaining `building_levels`, `hero_bond_levels`, and `permanent_flags`.

## 6. WorkBuddy Execution Rules
- **Headless Loop**: After editing `scripts/combat/` or `scripts/dungeon/`, run `./run_headless_checks.sh` and save output under `logs/` before reporting completion.
- **Asset Import**: Treat `data/skills/mvp_skills.json` as the authoring source for MVP skills; regenerate `data/skills/*.tres` via `tools/import_skills.gd` rather than hand-editing resource text.
- **Scene Safety**: Do not rewrite `.tscn` files wholesale; keep UI/scene changes minimal and verify `EventBus` signal connections.
- **Scope**: Work strictly inside the current Godot project directory; avoid touching unrelated repos or global configs.
- **Post-Task Wrap-up (mandatory after EVERY task, no exception)**:
  1. Update the ledgers to reflect this task: `docs/V0_4_TASK_LEDGER.md` (status/rows + execution record), `docs/V0_3_TASK_LEDGER.md` (append record line), and `docs/WORKBUDDY_TASK_LEDGER.md` (gate status + task summary section). Also append a short progress note to the workspace memory log `C:/Users/Z/WorkBuddy/2026-12-30-21-02-02/.workbuddy/memory/YYYY-MM-DD.md`.
  2. Commit to local git when the task changed anything (code, data, tests, docs): first `git add <code files> && git commit` for the work itself, then `git add docs/*.md && git commit` for the ledger backfill with the work commit's hash (`git rev-parse HEAD`) recorded in the ledger. **After the ledger backfill, sync with `git push origin main` so other machines can continue the task (local-only when explicitly requested).**
  3. Finish with `git status --short` clean and report the commit hash(es) to the user.
