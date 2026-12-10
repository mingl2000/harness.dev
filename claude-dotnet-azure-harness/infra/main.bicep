// Sample infrastructure for TaskApp.Functions: Function App on the Flex Consumption plan with
// a system-assigned identity, identity-based storage (no keys), Application Insights backed by
// Log Analytics. Deployed per environment into one resource group.
//
// Preview:  ./scripts/Invoke-BicepWhatIf.ps1 -Environment dev
// Deploy:   ./scripts/Deploy-Infra.ps1 -Environment dev   (non-production only)
// Naming:   <abbr>-<workload>-<env>-<region>[-<instance>], storage without dashes.
//           Same convention as Get-HarnessResourceName in tools/AzHarness.
targetScope = 'resourceGroup'

@description('Short workload name used in every resource name.')
@minLength(2)
@maxLength(10)
param workload string = 'taskapp'

@description('Deployment environment.')
@allowed(['dev', 'test', 'stage', 'prod'])
param environment string

@description('Azure region. Defaults to the resource group location.')
param location string = resourceGroup().location

@description('Optional instance number, for example 01, when one environment needs two copies.')
@maxLength(3)
param instance string = ''

@description('Maximum instances the Function App may scale out to.')
@minValue(1)
@maxValue(1000)
param maximumInstanceCount int = 40

var regionCodes = {
  eastus: 'eus'
  eastus2: 'eus2'
  westus2: 'wus2'
  westus3: 'wus3'
  centralus: 'cus'
  northeurope: 'neu'
  westeurope: 'weu'
  uksouth: 'uks'
  australiaeast: 'aue'
  southeastasia: 'sea'
  japaneast: 'jpe'
  canadacentral: 'cac'
}
var region = regionCodes[?location] ?? location
var suffix = empty(instance)
  ? '${workload}-${environment}-${region}'
  : '${workload}-${environment}-${region}-${instance}'
var storageName = take(toLower(replace('st${suffix}', '-', '')), 24)
var deploymentContainer = 'app-package'
var tags = {
  workload: workload
  environment: environment
  managedBy: 'bicep'
}

// Built-in role: Storage Blob Data Owner (the Functions host needs it for identity-based storage).
var storageBlobDataOwnerRoleId = 'b7e6dc6d-f1e8-4753-8033-0f276bb0955b'

resource logAnalytics 'Microsoft.OperationalInsights/workspaces@2023-09-01' = {
  name: 'log-${suffix}'
  location: location
  tags: tags
  properties: {
    sku: { name: 'PerGB2018' }
    retentionInDays: environment == 'prod' ? 90 : 30
  }
}

resource appInsights 'Microsoft.Insights/components@2020-02-02' = {
  name: 'appi-${suffix}'
  location: location
  kind: 'web'
  tags: tags
  properties: {
    Application_Type: 'web'
    WorkspaceResourceId: logAnalytics.id
    DisableLocalAuth: false
  }
}

resource storage 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  // 'st' + workload (min 2) is at least 4 characters; Bicep can't see through replace().
  #disable-next-line BCP334
  name: storageName
  location: location
  kind: 'StorageV2'
  sku: { name: environment == 'prod' ? 'Standard_ZRS' : 'Standard_LRS' }
  tags: tags
  properties: {
    minimumTlsVersion: 'TLS1_2'
    allowBlobPublicAccess: false
    allowSharedKeyAccess: false
    supportsHttpsTrafficOnly: true
  }

  resource blobService 'blobServices' = {
    name: 'default'

    resource container 'containers' = {
      name: deploymentContainer
    }
  }
}

resource plan 'Microsoft.Web/serverfarms@2024-04-01' = {
  name: 'asp-${suffix}'
  location: location
  kind: 'functionapp'
  tags: tags
  sku: {
    tier: 'FlexConsumption'
    name: 'FC1'
  }
  properties: {
    reserved: true
  }
}

resource functionApp 'Microsoft.Web/sites@2024-04-01' = {
  name: 'func-${suffix}'
  location: location
  kind: 'functionapp,linux'
  tags: tags
  identity: { type: 'SystemAssigned' }
  properties: {
    serverFarmId: plan.id
    httpsOnly: true
    siteConfig: {
      minTlsVersion: '1.2'
      ftpsState: 'Disabled'
      appSettings: [
        { name: 'AzureWebJobsStorage__accountName', value: storage.name }
        { name: 'APPLICATIONINSIGHTS_CONNECTION_STRING', value: appInsights.properties.ConnectionString }
      ]
    }
    functionAppConfig: {
      deployment: {
        storage: {
          type: 'blobContainer'
          value: '${storage.properties.primaryEndpoints.blob}${deploymentContainer}'
          authentication: { type: 'SystemAssignedIdentity' }
        }
      }
      scaleAndConcurrency: {
        maximumInstanceCount: maximumInstanceCount
        instanceMemoryMB: 2048
      }
      runtime: {
        name: 'dotnet-isolated'
        version: '10.0'
      }
    }
  }
}

resource functionStorageAccess 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(storage.id, functionApp.id, storageBlobDataOwnerRoleId)
  scope: storage
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', storageBlobDataOwnerRoleId)
    principalId: functionApp.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

output functionAppName string = functionApp.name
output functionAppUrl string = 'https://${functionApp.properties.defaultHostName}'
output appInsightsName string = appInsights.name
output logAnalyticsWorkspaceId string = logAnalytics.properties.customerId
