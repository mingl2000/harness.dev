---
change: 0001
title: Look up one task by id
kind: feature
status: accepted
author: Sample Engineer
external: AB#1001
created: 2026-12-12
approved-by: Sample Product Owner
approved-on: 2026-12-12
---
# Intent: Look up one task by id

## Problem
The support portal shows a single task, but the API only lists all tasks
(`GET /api/tasks`). The portal downloads the full list and filters it in the browser:
about 400 KB per page view for large tenants, and p95 page load is 2.8 s.

## Proposed outcome
The portal fetches one task with one call. Page load p95 under 1 s. Callers get a clear
404 for a task that does not exist.

## Affected users and systems
- Support portal (only caller today), through the `TaskApp` Function app.
- No change to how tasks are stored.

## Constraints
- Same auth as the other task endpoints (function key today, Entra ID later).
- No new Azure resources.

## Open questions
- None left. (Should done tasks be returned? Yes: answered by the product owner.)
