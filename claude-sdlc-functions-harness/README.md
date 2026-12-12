# AI-native SDLC harness for Azure Functions (.NET / C#)

A Claude Code repository template that runs the full lifecycle of a C# Azure Functions app the
way Anthropic's [AI-native SDLC playbook](https://claude.com/resources/articles/the-ai-native-sdlc-playbook)
describes it: every stage commits an artifact the next stage reads, Claude drafts and builds,
and humans approve at the gates.

| Stage | Artifact / mechanism | Gate |
| --- | --- | --- |
| Plan | `changes/<id>-<slug>/intent.md` (`/intent`) | product owner accepts |
| Design | `spec.md` checked against policy skills (`/spec`) | product owner accepts; policy owners answer concerns |
| Build | `plan.md` in plan mode (`/plan-change`), then code (`/build`, `/bugfix`) | human approves the plan; **hook blocks `src/` and `infra/` until then** |
| Test | `./build.ps1 check`; failing-test-first with a test lock; agent evals | Stop hook, CI, eval pass rate |
| Deploy | `REVIEW.md` three-pass review (`/review-change`, PR workflow); `deploy-functions.yml` | code owners approve the PR; UAT/PRD environment reviewers; Claude stops at the production gate |
| Maintain | control bands on App Insights (no model in detection), weekly security scan, `/incident` | tier 1 log, tier 2 read-only diagnosis, tier 3 a proposed change in a draft PR |

```powershell
./init.ps1                    # restore, build, tests
./sdlc.ps1 status             # changes and their stages (a sample change 0001 is included)
git switch -c change/0001-get-task-by-id
claude                        # "Implement change 0001" -> blocked until you approve the plan
./sdlc.ps1 approve 0001 plan  # you, not Claude
```

Needs the .NET 10 SDK, PowerShell 7.4+ (`pwsh`), git and Claude Code; Az modules, Bicep and
Node.js for Azure work. Start with [docs/USAGE.md](docs/USAGE.md); Azure environments, sign-in
and infrastructure are in [docs/azure.md](docs/azure.md).

Built on the Claude Code .NET-on-Azure harness: you sign in to Azure yourself
(`Connect-AzAccount`), Claude reuses that context, never signs in, never writes to production,
and keeps changes inside your resource group.
