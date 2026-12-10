// One region of one environment: Log Analytics, Application Insights, storage, Flex Consumption
// plan and Function App with a system-assigned identity. Names follow naming.pattern.
targetScope = 'resourceGroup'

@description('Azure region, for example eastus2.')
param location string

@description('Region code used in names, for example eus2.')
param regionCode string

@description('Environment name, for example DEV.')
param environment string

@description('Environment code used in names, for example dev.')
param envCode string

@description('True for production environments.')
param production bool

@description('The naming section of azure-environments.json.')
param naming object

@description('Workload name, used in tags (and in names if the pattern has {workload}).')
param workload string

@description('Maximum instances the Function App may scale out to.')
param maximumInstanceCount int

@description('Builds a name from a pattern such as {prefix}{region}-{env}.')
func buildName(pattern string, prefix string, regionCode string, envCode string, workload string, lower bool) string =>
  lower
    ? toLower(replace(
        replace(replace(replace(pattern, '{prefix}', prefix), '{region}', regionCode), '{env}', envCode),
        '{workload}',
        workload
      ))
    : replace(
        replace(replace(replace(pattern, '{prefix}', prefix), '{region}', regionCode), '{env}', envCode),
        '{workload}',
        workload
      )

var lower = naming.?lowerCase ?? true
var names = {
  logAnalytics: buildName(
    naming.patternOverrides.?logAnalytics ?? naming.pattern,
    naming.resourceTypes.logAnalytics.prefix,
    regionCode,
    envCode,
    workload,
    lower
  )
  appInsights: buildName(
    naming.patternOverrides.?appInsights ?? naming.pattern,
    naming.resourceTypes.appInsights.prefix,
    regionCode,
    envCode,
    workload,
    lower
  )
  storageAccount: take(
    buildName(
      naming.patternOverrides.?storageAccount ?? naming.pattern,
      naming.resourceTypes.storageAccount.prefix,
      regionCode,
      envCode,
      workload,
      true
    ),
    24
  )
  appServicePlan: buildName(
    naming.patternOverrides.?appServicePlan ?? naming.pattern,
    naming.resourceTypes.appServicePlan.prefix,
    regionCode,
    envCode,
    workload,
    lower
  )
  functionApp: buildName(
    naming.patternOverrides.?functionApp ?? naming.pattern,
    naming.resourceTypes.functionApp.prefix,
    regionCode,
    envCode,
    workload,
    lower
  )
}
var deploymentContainer = 'app-package'
var tags = {
  workload: workload
  environment: environment
  managedBy: 'bicep'
}

// Built-in role the Functions host needs on its storage (identity-based connections).
// Contributor can't assign roles: this is returned as a request for the RBAC owners.
var storageBlobDataOwnerRoleId = 'b7e6dc6d-f1e8-4753-8033-0f276bb0955b'

resource logAnalytics 'Microsoft.OperationalInsights/workspaces@2023-09-01' = {
  name: names.logAnalytics
  location: location
  tags: tags
  properties: {
    sku: { name: 'PerGB2018' }
    retentionInDays: production ? 90 : 30
  }
}

resource appInsights 'Microsoft.Insights/components@2020-02-02' = {
  name: names.appInsights
  location: location
  kind: 'web'
  tags: tags
  properties: {
    Application_Type: 'web'
    WorkspaceResourceId: logAnalytics.id
  }
}

resource storage 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  // Bicep can't infer a minimum length through replace(); the prefix makes it long enough.
  #disable-next-line BCP334
  name: names.storageAccount
  location: location
  kind: 'StorageV2'
  sku: { name: production ? 'Standard_ZRS' : 'Standard_LRS' }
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
  name: names.appServicePlan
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
  name: names.functionApp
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

output functionApp object = {
  name: functionApp.name
  location: location
  url: 'https://${functionApp.properties.defaultHostName}'
  appInsights: appInsights.name
}

output requiredRoleAssignments array = [
  {
    principalId: functionApp.identity.principalId
    principalName: functionApp.name
    role: 'Storage Blob Data Owner'
    roleDefinitionId: storageBlobDataOwnerRoleId
    scope: storage.id
  }
]
