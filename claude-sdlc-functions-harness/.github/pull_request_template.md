## Change
<!-- Title starts with the change id: [0001] Look up one task by id -->
- Change: `changes/<id>-<slug>/` ([intent](), [spec](), [plan]())
- External: <!-- AB#1234 / JIRA-123 -->
- Kind: feature / bugfix / incident / security / chore

## Proof of completion
<!-- From plan.md: requirement -> test or command, with the output you saw. "Tests pass" alone is not enough. -->
| Requirement | Proof | Result |
| --- | --- | --- |
| R1 | | |

## Review
<!-- Summary of the three REVIEW.md passes (Important findings and how they were resolved). -->

## Checklist
- [ ] plan.md approved by a human before code (`./sdlc.ps1 verify` passes in CI)
- [ ] `./build.ps1 check` passes locally
- [ ] Bug fix: the failing test was committed first and not edited; tests unlocked before merge
- [ ] Infra changes: what-if attached (`./scripts/Invoke-BicepWhatIf.ps1`), no deploy past SIT from a workstation
- [ ] Agent config changed (CLAUDE.md, .claude/, REVIEW.md): agent evals pass
- [ ] Approved by a human reviewer (Claude review is advisory)
