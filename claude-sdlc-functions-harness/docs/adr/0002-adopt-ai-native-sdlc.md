# 0002. Adopt the AI-native SDLC loop with enforced gates

- Status: accepted
- Date: 2026-12-12

## Context
Claude writes code faster than our planning, review and deployment can absorb it. Anthropic's
AI-native SDLC playbook proposes redesigning the whole lifecycle as a loop in which every stage
commits an artifact the next stage reads, with humans accountable at the gates.

## Decision
- Every non-trivial change lives in `changes/<id>-<slug>/` as intent.md (Plan), spec.md
  (Design) and plan.md (Build), each approved by a named human before the next stage.
- Gates are code, not convention: the Guard-Sdlc hook blocks production code until the plan
  is approved, blocks the agent from approving anything, and locks tests during bug fixes; CI
  (`./sdlc.ps1 verify`) checks the same on every PR, including that approvals were not
  committed by the agent; CODEOWNERS names the approvers.
- Organizational policy is written as skills (security, compliance, API design, Functions
  platform) and applied in design, planning and review. Review follows REVIEW.md.
- Agent configuration is tested with evals and gated on their pass rate.
- The agent works up to the production gate: DEV/SIT through the pipeline automatically,
  UAT/PRD only with human environment approvals.
- Monitoring decides deterministically (control bands) whether Claude is invoked at all, and
  then only to diagnose or to propose through the normal gates.

## Consequences
- More artifacts per change; small maintenance uses exempt branches (chore/, deps/, docs/,
  release/), and `gateMode: warn` eases adoption.
- Approval latency becomes visible (`./sdlc.ps1 metrics`); the goal is hours, not weeks.
- Policy owners maintain their skills; evals must grow with incidents to stay meaningful.
