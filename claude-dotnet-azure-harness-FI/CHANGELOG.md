# Changelog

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
