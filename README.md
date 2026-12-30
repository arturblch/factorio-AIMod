# AIMod

A Factorio 2.1 mod (no Space Age) whose bot plays the game by itself. The goal is to launch a rocket, by
automation, milestone by milestone. It does not get there yet.

## Concepts

How the concepts of the "rocket" task are linked and what measures each of them. The diagram is in Russian and is
read from the bottom up; its arrow numbers are explained in
[the report](reports/%D0%A7%D1%82%D0%B5%D0%BD%D0%B8%D0%B5%20%D0%BA%D0%B0%D1%80%D1%82%D1%8B%20%D0%B8%20%D0%BF%D1%80%D0%BE%D1%86%D0%B5%D1%81%D1%81%D0%BE%D0%B2.md).
It shows the task, not the modules of the code.

![Concepts of the rocket task](reports/%D0%A1%D1%85%D0%B5%D0%BC%D0%B0%20%D0%BF%D0%BE%D0%BD%D1%8F%D1%82%D0%B8%D0%B9.svg)

## Reading the bot's code

Follow one tick from the top down:

```
control.lua  on_tick -> AIMod.tick_bot
 |- rules run over the stack (controllers/rules/: jam_timeout, preempt, pickup, ...)
 `- GoalMachine:tick: only the top task of the stack works
     `- MilestoneGoalTask: plays blueprints/orders.lua
         `- StageTask: one stage, base upkeep and then a step
             `- BuildBlueprintTask, ResearchTask, ...
                 `- GatherResourceTask, MoveToPointTask, PlaceBuildingTask, ...
```

1. [control.lua](control.lua): what happens in a tick.
2. [goalMachine.lua](controllers/goalMachine.lua) and [task.lua](controllers/tasks/task.lua): a task has `achieved` and
   `tick`; sub-work is pushed on top of the stack.
3. [milestone_goal_task.lua](controllers/tasks/milestone_goal_task.lua), then
   [stage_task.lua](controllers/tasks/stage_task.lua): how the bot picks what to do next.
4. [rule.lua](controllers/rules/rule.lua) and [rules.lua](controllers/rules.lua): the order of base upkeep.
5. From there, only the task your question needs.

`blueprints/orders.lua` is generated from [base.lua](blueprints/base.lua), so read `base.lua` for the intent.

## Docs

| Doc | What is in it |
|---|---|
| [controllers/CLAUDE.md](controllers/CLAUDE.md) | goal machine, tasks, rules, getting items, walking |
| [blueprints/CLAUDE.md](blueprints/CLAUDE.md) | build order fields, blueprints, generated files |
| [util/CLAUDE.md](util/CLAUDE.md) | the plan of the base, belt routing, orientation |
| [tests/CLAUDE.md](tests/CLAUDE.md) | run switches, logs, maps, CI, the test library |
| [tools/CLAUDE.md](tools/CLAUDE.md) | prediction, run records, the offline planner |
| [docs/build-order.md](docs/build-order.md) | how the build order is worked out |
| [docs/reading-the-base.md](docs/reading-the-base.md) | how to see what holds the next milestone |
| [CLAUDE.md](CLAUDE.md) | the goal, the method and where the bot stands |

## Tests

Unit tests, then a scenario on one seed:

```powershell
powershell -ExecutionPolicy Bypass -File tools\run-headless.ps1 -Unit
```

```powershell
powershell -ExecutionPolicy Bypass -File tools\run-headless.ps1 -Peaceful -Seed 4
```
