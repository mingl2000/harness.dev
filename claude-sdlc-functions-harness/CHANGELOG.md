# Changelog

## v0.3.0 - AI-native SDLC
- Restructured around the AI-native SDLC playbook: changes/<id>-<slug>/ with intent.md, spec.md
  and plan.md; `sdlc.ps1` and the `tools/Sdlc` module (stages, gates, approvals, test lock,
  approval provenance, plan drift, flow metrics, control bands).
- Guard-Sdlc hook: no production code before an approved plan, approvals are human-only,
  approved artifacts frozen, tests locked during bug fixes. Guard-Azure: no pipeline runs into
  UAT/PRD.
- Stage skills (sdlc, intent, spec, plan-change, build, bugfix, evals, review-change, release,
  incident), policy skills (security, compliance, API design, Azure Functions platform),
  conformance-reviewer and diagnoser agents, REVIEW.md, CODEOWNERS.
- Agent evals (evals/cases, Invoke-AgentEvals.ps1, agent-evals.yml); managed settings for
  Windows and Linux with an installer; workflows for SDLC gate, REVIEW.md-based Claude review,
  security review and weekly scan, Function app promotion DEV -> SIT -> UAT -> PRD with failure
  triage, and control-band monitoring.
- Removed the CLI sample, TaskOps, feature_list.json and the unattended loop (replaced by the
  change workflow).

## v0.2.0
- Multi-team, multi-environment Azure: `azure-environments.json` (DEV/SIT/UAT/PRD, subscription +
  resource group + regions each, naming pattern and per-type prefixes) replaces `azure-guard.json`.
- Discovery: `/discover-azure` skill, `azure-explorer` agent, `Export-AzureInventory.ps1`
  (Resource Graph, naming check, drift against DEV) writing `docs/azure/`.
- Contributor-at-resource-group model: Guard-Azure denies role assignments, resource groups,
  policies, locks and subscription-scope deployments; Bicep is resource-group scoped, multi-region,
  and outputs `requiredRoleAssignments` instead of creating them.

## v0.1.0
- Initial template: Claude Code harness for .NET 10 (C# + PowerShell) on Windows and Azure.
  Sample taskapp (Core, CLI, Azure Functions isolated worker), TaskOps and AzHarness PowerShell
  modules, Bicep infra for a Flex Consumption Function App, `.claude/` configuration (CLAUDE.md,
  rules, skills, agents, PowerShell hooks including the Azure guard), read-only Azure MCP server,
  CI on Linux and Windows, Claude review workflows, and a gated infra-deploy workflow.
