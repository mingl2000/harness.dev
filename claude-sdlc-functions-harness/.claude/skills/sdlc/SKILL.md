---
name: sdlc
description: Show where the work is in the AI-native SDLC loop (Plan, Design, Build, Test, Deploy, Maintain) and what the next step is. Use at the start of a session, when the user asks "what's next", or when a gate blocked an edit.
allowed-tools: PowerShell(./sdlc.ps1 status), PowerShell(./sdlc.ps1 drift *), PowerShell(git branch *), PowerShell(git status)
---
1. Run `./sdlc.ps1 status` and `git branch --show-current`.
2. Explain in a few lines: the active change (from the branch `change/<id>-<slug>`), its stage,
   which artifact is waiting for whom, and the one next step. Use this map:

   | Stage | Artifact | Who approves | Skill |
   | --- | --- | --- | --- |
   | Plan | `intent.md` | product owner | /intent |
   | Design | `spec.md` (policy-reviewed) | product owner, policy owners for concerns | /spec |
   | Build | `plan.md`, then code + tests | tech lead / owning engineer | /plan-change, /build, /bugfix |
   | Test | `./build.ps1 check`, evals | CI | /evals |
   | Deploy | PR + review findings | human reviewer (branch protection), pipeline approvers | /review-change, /release |
   | Maintain | control bands, scans, incidents -> new `intent.md` | on-call | /incident |

3. If an artifact waits for a human, say who and the exact command they run
   (`./sdlc.ps1 approve <id> <artifact>`). You never approve.
4. If there is no active change and the user wants code changed: small maintenance goes on a
   `chore/` branch; anything else starts with /intent (or /bugfix for a defect).
