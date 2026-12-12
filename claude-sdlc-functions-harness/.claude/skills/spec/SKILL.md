---
name: spec
description: Design stage - turn an accepted intent.md into spec.md (requirements + design in one session) checked against the organization's policy skills, flagging concerns for policy owners before engineering builds. Use after the intent is accepted.
argument-hint: "[change id]"
---
Write the spec for change $ARGUMENTS (default: the active change from the branch).

1. `./sdlc.ps1 status`. The intent must be `accepted`; if not, stop and say who must accept it.
   Bugfix and incident changes skip this stage: go to /plan-change.
2. Read `intent.md`, the code it touches, and the Azure map (`docs/azure/environments.md`).
   Use the `codebase-scout` agent for wide searches; the microsoft-learn tools for current
   Azure Functions guidance.
3. Draft `spec.md` from `sdlc/templates/spec.md`: numbered testable requirements (R1...), API and
   message contracts, design, non-functional requirements, out of scope, acceptance checks.
   Ask the user about anything the intent leaves open; do not invent requirements.
4. Policy review: apply each policy skill (policy-security, policy-compliance,
   policy-api-design, policy-azure-functions) to the draft and fill the Policy review table.
   A conflict is a `concern` with the owning team and the exact question. Concerns stay open;
   do not design around a policy silently.
5. If the design is a real architecture decision (new service, data store, auth model), also
   write an ADR with /write-adr and link it.
6. Set `status: proposed` (never `accepted`), commit as `[<id>] spec: <title>`, and list for the
   user: open concerns per owner, then the approver command (`./sdlc.ps1 approve <id> spec`).
