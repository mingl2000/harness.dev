// Sample infrastructure for TaskApp.Functions, deployed into an EXISTING resource group that the
// platform team owns (you are Contributor there). Resource-group scope only: no resource groups,
// no role assignments, nothing at subscription scope. Role assignments the app needs are returned
// in the requiredRoleAssignments output so you can hand them to the team that owns RBAC.
//
// Environments, regions and the naming convention come from ../azure-environments.json, the same
// file the scripts, hooks and skills use. One deployment covers every region of the environment.
//
// Preview:  ./scripts/Invoke-BicepWhatIf.ps1 -Environment DEV
// Deploy:   ./scripts/Deploy-Infra.ps1 -Environment DEV   (environments with allowWrite only)
targetScope = 'resourceGroup'

var config = loadJsonContent('../azure-environments.json')

@description('Environment name from azure-environments.json, for example DEV, SIT, UAT or PRD.')
param environment string

@description('Azure regions to deploy to. Defaults to the environment\'s regions in azure-environments.json.')
param regions string[] = loadJsonContent('../azure-environments.json').environments[environment].regions

@description('Maximum instances each Function App may scale out to.')
@minValue(1)
@maxValue(1000)
param maximumInstanceCount int = 40

var envConfig = config.environments[environment]

module regional 'modules/regional.bicep' = [
  for region in regions: {
    name: 'taskapp-${toLower(environment)}-${region}'
    params: {
      location: region
      regionCode: config.naming.regionCodes[?region] ?? region
      environment: environment
      envCode: envConfig.code
      production: envConfig.production
      naming: config.naming
      workload: config.workload
      maximumInstanceCount: maximumInstanceCount
    }
  }
]

output functionApps array = [for (region, i) in regions: regional[i].outputs.functionApp]
@description('Per region, the role assignments the RBAC owners must create (Contributor cannot).')
output requiredRoleAssignments array = [for (region, i) in regions: regional[i].outputs.requiredRoleAssignments]
