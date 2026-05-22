# Godot 4 Visual Scripting

Runtime visual scripting system for Godot 4.6 — create, edit and run node graphs at runtime without recompiling the project.

## Features

- **Graph Editor** — built with Godot's `GraphEdit` API; create nodes, draw connections, rename and delete graphs
- **Push/Pull execution** — flow nodes push execution forward; value nodes are pulled lazily with per-step caching
- **Node types**: Start, Sequence, Branch, ForLoop, Math, Compare, Logic, Const, VariableGet/Set, CallExternal
- **CallExternal** — call methods on any node in a real game scene loaded as context; path traversal is sandboxed
- **Persistent graphs** — saved as JSON to `user://visual_graphs/`; schema_version=1
- **Log routing** — warnings go to Godot's Output console; errors via `push_error()`

## Project structure

```
autoload/
  GraphRuntime.gd       — public API autoload, signals, run()
scripts/
  ExecutionEngine.gd    — core graph executor
  GraphLoader.gd        — JSON save/load helpers
  RunContext.gd         — per-run state (variables, cache, loop indices)
scenes/
  editor/GraphEditor.*  — visual graph editor scene
  main/Main.*           — app entry point
test/
  TestBase.gd           — shared helpers for test scenes
  Player.gd / EnemyStub.gd
  TestScene01_Math.*    — Const(5) + Const(3) → result = 8
  TestScene02_Branch.*  — hp=7, Compare + Logic(AND) → Branch
  TestScene03_ForLoop.* — accumulator loop + iterate_children on enemies
  TestScene04_PlayerDamage.* — ForLoop(3) × apply_damage(3), hp: 10→1
```

## Getting started

1. Open the project in Godot 4.6
2. Run `scenes/main/Main.tscn` to launch the graph editor
3. To see example graphs, run any scene under `test/` directly
4. In the editor you can load a test scene as **context** to call methods on its nodes via `CallExternal`

## Slot type colours

| Type    | Colour  |
|---------|---------|
| Flow    | White   |
| int     | Cyan    |
| float   | Yellow  |
| bool    | Green   |
| String  | Pink    |
| Variant | Grey    |
