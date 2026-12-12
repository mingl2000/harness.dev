---
change: 0001
title: Look up one task by id
kind: feature
status: accepted
author: Sample Engineer
external: AB#1001
approved-by: Sample Product Owner
approved-on: 2026-12-12
---
# Spec: Look up one task by id

## Requirements
- R1 `GET /api/tasks/{id}` returns 200 with the task (open or done) when it exists.
- R2 An id that is a positive integer but unknown returns 404 with ProblemDetails.
- R3 An id that is not a positive integer returns 400 with ProblemDetails.
- R4 The endpoint uses the same authorization level as the other task endpoints.

## API and contracts
- Route `tasks/{id}`, verb GET, `AuthorizationLevel.Function`.
- 200 body: the `TaskItem` JSON shape `GET /api/tasks` already returns.
- 400/404 body: `ProblemDetails` with `status`, `title`, `detail`.

## Design
- New method `TasksFunctions.Get` (thin adapter). Lookup goes through `TaskStore`
  (a `Find(int id)` that returns null when absent); no I/O in the function.
- Log at Information on 404 with the id (no task content in logs).

## Non-functional requirements
- No extra storage reads beyond one load of the store.

## Policy review
| Policy | Result | Owner | Notes |
| --- | --- | --- | --- |
| Security | pass | AppSec | Same auth level; no data beyond what list returns |
| Compliance and data | pass | Data governance | Task titles are not personal data in this sample |
| API design | pass | API guild | ProblemDetails, plural resource, integer id |
| Azure Functions platform | pass | Platform | HTTP trigger, isolated worker, no new settings |

## Out of scope
- Editing or deleting a task.

## Acceptance checks
- `./build.ps1 check` passes with the tests named in plan.md.
- In DEV after deploy: `GET /api/tasks/1` with the function key returns 200 or 404 as expected.
