---
change: 0001
title: Look up one task by id
kind: feature
status: proposed
author: Sample Engineer
external: AB#1001
---
# Plan: Look up one task by id

## Files
- `src/TaskApp.Core/TaskStore.cs` - add `Find(int id)` returning the task or null.
- `src/TaskApp.Functions/TasksFunctions.cs` - add the `GetTask` function (route `tasks/{id}`).
- `tests/TaskApp.Tests/TaskStoreTests.cs` - tests for Find.
- `tests/TaskApp.Tests/TasksFunctionsTests.cs` - tests for 200, 404 and 400.

## Order of work
1. Tests for `TaskStore.Find` (found, unknown), then the method. `./build.ps1 check`.
2. Tests for the function (R1-R4), then the function. `./build.ps1 check`.
3. Commit as `[0001] ...`, open the PR with this plan linked.

## Risks
- Route conflict with `tasks` list route: none, different template. Covered by R1 test.
- Non-numeric ids reaching the store: rejected in the adapter (R3).

## Infra changes
None.

## Proof of completion
| Requirement | Proof |
| --- | --- |
| R1 | `TasksFunctionsTests.Get_returns_task_when_found`, `TasksFunctionsTests.Get_returns_done_task` |
| R2 | `TasksFunctionsTests.Get_returns_404_for_unknown_id` |
| R3 | `TasksFunctionsTests.Get_returns_400_for_non_numeric_id` |
| R4 | `TasksFunctionsTests.Get_uses_function_auth_level` (reflection on the HttpTrigger attribute) |

## Rollback
Redeploy the previous package; the endpoint is additive.
