---
change: 0000
title: <short title>
kind: feature
status: draft
author:
external:
---
# Plan: <short title>

<!-- Build stage. Written in plan mode, approved by a human BEFORE any production code changes
     (the Guard-Sdlc hook enforces this). The PR is reviewed against this file; the CI
     summary reports drift between "Files" and the diff. -->

## Files
<!-- One bullet per file, path in backticks first, then why. Globs are fine. -->
- `src/...` - 
- `tests/...` - 

## Order of work
<!-- Small steps, each ending with a green ./build.ps1 check. Tests before code. -->
1. 

## Risks
<!-- Data loss, downtime, breaking contracts, Azure limits (throttling, timeouts, cold start),
     cost, permissions owned by other teams. Each with its mitigation. -->

## Infra changes
<!-- Bicep changes and the expected what-if per environment, or "none". -->

## Proof of completion
<!-- Named tests per requirement (R1 -> TestClass.Test_name), commands and expected output,
     smoke calls after the DEV deploy. This is what the reviewer checks. -->
| Requirement | Proof |
| --- | --- |
| R1 | |

## Rollback
<!-- How to undo after deploy: redeploy previous package, feature flag, data fix. -->
