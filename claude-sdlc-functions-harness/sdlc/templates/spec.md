---
change: 0000
title: <short title>
kind: feature
status: draft
author:
external:
---
# Spec: <short title>

<!-- Design stage. Requirements and design in one session, from the accepted intent.md, checked
     against the organization's policy skills (security, compliance, API design, Azure
     Functions platform). Concerns go to policy owners BEFORE engineering builds. -->

## Requirements
<!-- Numbered, testable. R1, R2, ... Each maps to at least one test in plan.md. -->

## API and contracts
<!-- Function triggers: route, verb, auth level, request/response shapes, status codes,
     ProblemDetails errors; queue/topic message schemas; schedules (NCRONTAB). -->

## Design
<!-- Components touched, data flow, storage, idempotency, retries, concurrency, configuration
     (app settings, Key Vault references), observability (logs, metrics, alerts). -->

## Non-functional requirements
<!-- Latency, throughput, cold start, scale limits, cost, availability per region. -->

## Policy review
<!-- One line per policy skill: pass / concern. Concerns name the owner and stay open until
     answered. -->
| Policy | Result | Owner | Notes |
| --- | --- | --- | --- |
| Security | | | |
| Compliance and data | | | |
| API design | | | |
| Azure Functions platform | | | |

## Out of scope

## Acceptance checks
<!-- Observable results and commands that prove the requirements (tests, smoke calls, KQL). -->
