// =============================================================================
// infra/main.bicep - everything the pipeline deploys INTO, in one file.
//
// WHAT THIS CREATES
//   * Log Analytics workspace      - Container Apps logs/metrics destination
//   * Azure Container Registry     - where pipeline images are pushed
//   * Container Apps managed env   - the "cluster" the two apps run in
//   * a user-assigned managed identity with AcrPull on the registry, so the
//     Container Apps can pull the private image WITHOUT storing a password
//   * two Container Apps: dev and prod
//
// HOW IT IS USED
//   az deployment group create ... --template-file infra/main.bicep
//   (readme.md step 6, or scripts/deploy-infra.sh which wraps that command)
//
// IMPORTANT - THE SEED IMAGE
//   The two Container Apps are created pointing at a tiny public seed image
//   (nginxinc/nginx-unprivileged serving its default page). That is
//   deliberate: it lets the environment become healthy before the pipeline
//   has ever pushed an image. The seed is chosen to listen on the SAME port
//   as your app - containerTargetPort (8080) in ci/variables/common.yml -
//   because a Container App's ingress targetPort is fixed at creation time
//   and no CLI/portal edit can move it afterwards. The first pipeline run
//   therefore only swaps the IMAGE, never the port. Getting this port wrong
//   is the #1 cause of "Failed to provision revision ... Operation
//   expired". Do not expect the Tour of Heroes app until a pipeline run has
//   finished.
//
// AFTER THIS RUN
//   The outputs printed at the end (dev/prod FQDNs, registry login server) are
//   what ci/variables/common.yml and your notes need, so write them down.
//
// NAMES MUST MATCH
//   acrName / containerAppDevName / containerAppProdName defaults below are
//   identical to the values in ci/variables/common.yml. If you change one,
//   change the other.
// =============================================================================

targetScope = 'resourceGroup'

// ---------------------------------------------------------------------------
// Parameters - override with -p name=value or a parameters file
// ---------------------------------------------------------------------------

@description('Azure region for all resources. Defaults to the resource group region.')
param location string = resourceGroup().location

@description('Globally unique Azure Container Registry name: 5-50 characters, lowercase letters and numbers only.')
@minLength(5)
@maxLength(50)
param acrName string = 'frontieracrdev01'

@description('Name of the Container Apps managed environment.')
param containerAppsEnvironmentName string = 'cae-frontier-tour-of-heroes'

@description('Name of the Log Analytics workspace the environment writes logs to.')
param logAnalyticsName string = 'law-frontier-tour-of-heroes'

@description('Name of the dev Container App. Must match containerAppDevName in ci/variables/common.yml.')
param containerAppDevName string = 'app-tour-of-heroes-dev'

@description('Name of the prod Container App. Must match containerAppProdName in ci/variables/common.yml.')
param containerAppProdName string = 'app-tour-of-heroes-prod'

@description('Name of the user-assigned managed identity used to pull images from the registry.')
param acrPullIdentityName string = 'id-frontier-tour-of-heroes-acrpull'

@description('Image the apps are seeded with before the first pipeline run. nginx-unprivileged serves a default page on 8080 - the same port the real app listens on, which matters because a Container App ingress targetPort cannot be changed after creation.')
param seedImage string = 'nginxinc/nginx-unprivileged:stable-alpine'

@description('Port the SEED image listens on. Keep it identical to containerTargetPort in ci/variables/common.yml (8080): the ingress targetPort is immutable once the app exists. A mismatch makes every health probe fail and the revision eventually dies with "Operation expired".')
param seedTargetPort int = 8080

// The port YOUR image listens on (8080, per docker/nginx.conf) is deliberately
// the same value as seedTargetPort above. Azure Container Apps fixes the
// ingress targetPort when the app is created - az containerapp update has no
// port flag for a reason - so the seed image and the real image must share a
// port. Keep seedTargetPort (here) and containerTargetPort
// (ci/variables/common.yml) in step if you ever change the image's port.

@description('Registry SKU. Basic is enough for a demonstration and is the cheapest.')
@allowed(['Basic', 'Standard', 'Premium'])
param acrSku string = 'Basic'

@description('Minimum replicas for each app. Set 0 to enable scale-to-zero (adds cold-start latency).')
@minValue(0)
param minReplicas int = 1

@description('Maximum replicas for each app.')
@minValue(1)
param maxReplicas int = 3

@description('CPU allocation per container, in cores. Declared as a string because Bicep has no decimal type; json() converts it to a number below. Use the exact strings listed here: 0.25, 0.5, 1 or 2.')
@allowed(['0.25', '0.5', '1', '2'])
param containerCpuRaw string = '0.5'

@description('Memory allocation per container.')
param containerMemory string = '1.0Gi'

@description('Built-in AcrPull role definition id. Stable across clouds; only change it for a custom role. Verify with: az role definition list --query "[?roleName==\'AcrPull\'].id" -o tsv (or see readme Troubleshooting).')
param acrPullRoleId string = '7f951dda-4ed3-4680-a7ca-43fe172d538d'

// ---------------------------------------------------------------------------
// Shared settings
// ---------------------------------------------------------------------------

var tags = {
  project: 'frontier-tech-interview'
  app: 'tour-of-heroes'
  managedBy: 'bicep'
}

// Container Apps wants cpu as a NUMBER (0.5), but Bicep parameters cannot be
// decimal. json('0.5') is the usual trick: it parses the string as JSON, and
// 0.5 is valid JSON.
var containerCpu = json(containerCpuRaw)

// ---------------------------------------------------------------------------
// Logging
// ---------------------------------------------------------------------------

resource logAnalytics 'Microsoft.OperationalInsights/workspaces@2022-10-01' = {
  name: logAnalyticsName
  location: location
  tags: tags
  properties: {
    // 'PerNode' is the free tier - fine for a demonstration. Use a paid tier
    // for anything you depend on.
    sku: { name: 'PerNode' }
    retentionInDays: 30
  }
}

// ---------------------------------------------------------------------------
// Container registry (the "push to a container registry" requirement)
// ---------------------------------------------------------------------------

resource acr 'Microsoft.ContainerRegistry/registries@2023-07-01' = {
  name: acrName
  location: location
  tags: tags
  sku: { name: acrSku }
  properties: {
    // Deliberately OFF. The pipeline authenticates with the service connection
    // identity (which is granted AcrPush); turning the admin user on would
    // create a second, weaker way in.
    adminUserEnabled: false
    // No networkRuleSet: network rules are a PREMIUM-only feature and the API
    // rejects even a redundant `defaultAction: Allow` stub on Basic/Standard
    // ("NetworkRuleNotSupported"). Omitting it means the same thing anyway -
    // public endpoint with no restrictions is the default. To add real
    // restrictions, set acrSku = 'Premium' and reintroduce the rule set.
  }
}

// ---------------------------------------------------------------------------
// Container Apps environment
// ---------------------------------------------------------------------------

resource acaEnvironment 'Microsoft.App/managedEnvironments@2024-02-02-preview' = {
  name: containerAppsEnvironmentName
  location: location
  tags: tags
  properties: {
    appLogsConfiguration: {
      destination: 'log-analytics'
      logAnalyticsConfiguration: {
        customerId: logAnalytics.properties.customerId
        sharedKey: logAnalytics.listKeys().primarySharedKey
      }
    }
  }
}

// ---------------------------------------------------------------------------
// Identity that lets the apps pull the private image
// ---------------------------------------------------------------------------

resource acrPullIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: acrPullIdentityName
  location: location
  tags: tags
}

// A role assignment name must be a GUID; guid() produces a stable one.
resource acrPullRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(subscription().id, acr.id, acrPullIdentityName)
  scope: acr
  properties: {
    principalId: acrPullIdentity.properties.principalId
    principalType: 'ServicePrincipal'
    roleDefinitionId: '${subscription().id}/providers/Microsoft.Authorization/roleDefinitions/${acrPullRoleId}'
  }
}

// ---------------------------------------------------------------------------
// The two apps. Written out twice on purpose (instead of a loop) so that a
// junior reader can change dev without accidentally changing prod.
//
// Note what is NOT here: the image tag. Neither app hard-codes a versioned
// image - the pipeline sets it at deploy time, which is what makes the
// "promote the same image from dev to prod" story work.
// ---------------------------------------------------------------------------

resource appDev 'Microsoft.App/containerApps@2024-02-02-preview' = {
  name: containerAppDevName
  location: location
  tags: union(tags, { environment: 'dev' })
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${acrPullIdentity.id}': {}
    }
  }
  properties: {
    managedEnvironmentId: acaEnvironment.id
    configuration: {
      // 'Single' keeps exactly one active revision - simplest to reason about.
      // Roll-back is done by re-deploying an older tag from the registry.
      activeRevisionsMode: 'Single'
      ingress: {
        external: true
        // Seeded on the same port the real app uses (8080) - the targetPort
        // is immutable after creation, so the pipeline only swaps the image.
        targetPort: seedTargetPort
        transport: 'auto'
      }
      // How the platform authenticates to the private registry at run time.
      registries: [
        {
          server: acr.properties.loginServer
          identity: acrPullIdentity.id
        }
      ]
    }
    template: {
      containers: [
        {
          name: 'tour-of-heroes'
          image: seedImage
          resources: {
            cpu: containerCpu
            memory: containerMemory
          }
        }
      ]
      scale: {
        minReplicas: minReplicas
        maxReplicas: maxReplicas
      }
    }
  }
}

resource appProd 'Microsoft.App/containerApps@2024-02-02-preview' = {
  name: containerAppProdName
  location: location
  tags: union(tags, { environment: 'prod' })
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${acrPullIdentity.id}': {}
    }
  }
  properties: {
    managedEnvironmentId: acaEnvironment.id
    configuration: {
      activeRevisionsMode: 'Single'
      ingress: {
        external: true
        targetPort: seedTargetPort
        transport: 'auto'
      }
      registries: [
        {
          server: acr.properties.loginServer
          identity: acrPullIdentity.id
        }
      ]
    }
    template: {
      containers: [
        {
          name: 'tour-of-heroes'
          image: seedImage
          resources: {
            cpu: containerCpu
            memory: containerMemory
          }
        }
      ]
      scale: {
        minReplicas: minReplicas
        maxReplicas: maxReplicas
      }
    }
  }
}

// ---------------------------------------------------------------------------
// Outputs - printed by the deployment; write these down.
// ---------------------------------------------------------------------------

output acrLoginServer string = acr.properties.loginServer
output acrNameOutput string = acr.name
output containerAppsEnvironmentId string = acaEnvironment.id
output containerAppDevNameOutput string = appDev.name
output containerAppProdNameOutput string = appProd.name
output devUrl string = 'https://${appDev.properties.configuration.ingress.fqdn}'
output prodUrl string = 'https://${appProd.properties.configuration.ingress.fqdn}'
output acrPullIdentityPrincipalId string = acrPullIdentity.properties.principalId
