---
name: plan-change
description: Build stage, step 1 - write plan.md for a change (files that change, order of work, risks, proof of completion) in plan mode, for a human to approve before any production code is written. Use after the spec is accepted, or for a bug fix after the failing test exists.
argument-hint: "[change id]"
---
Plan change $ARGUMENTS (default: the active change from the branch). No production code in this
step: src/ and infra/ are gated until plan.md is approved.

1. `./sdlc.ps1 status`. Feature: intent and spec must be accepted. Bugfix/incident: the intent
   must be accepted, and the failing test should exist (/bugfix).
2. Work in plan mode (or use the `planner` agent): read the spec, the code and tests it touches,
   infra/*.bicep if relevant, and current Azure Functions guidance via microsoft-learn.
3. Write `changes/<id>-<slug>/plan.md` from `sdlc/templates/plan.md`:
   - Files: one bullet per file, path in backticks first. CI compares this list with the diff
     (plan drift), so be complete and precise.
   - Order of work: small steps, tests first, each ending with a green `./build.ps1 check`.
   - Risks with mitigations: Azure limits (throttling, timeouts, cold start, scale), contracts,
     data, cost, permissions owned by other teams (write the request, do not plan to grant it).
   - Infra changes and the expected what-if, or "None".
   - Proof of completion: requirement -> named tests / commands / smoke calls.
   - Rollback.
4. Set `status: proposed`, commit as `[<id>] plan: <title>`, and stop. Tell the user the plan is
   ready and the approver runs `./sdlc.ps1 approve <id> plan`. Do not start coding.
