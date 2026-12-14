targetScope = 'resourceGroup'
@description('Azure region for the western VNet and VM.')
param westLocation string = 'westus2'
@description('Azure region for the eastern VNet and VM.')
param eastLocation string = 'eastus2'
@description('Availability zone number for the western VM.')
@allowed([
  '1'
  '2'
  '3'
])
param westZone string = '1'
@description('Availability zone number for the eastern VM.')
@allowed([
  '1'
  '2'
  '3'
])
param eastZone string = '1'
@description('Linux VM size. Confirm availability in both regions and zones.')
param vmSize string = 'Standard_B2s'
@description('Linux administrator account name.')
param adminUsername string
@description('SSH public key for Bastion-based VM administration. Never provide a private key.')
param adminSshPublicKey string
@description('Email address that receives monitoring alerts.')
param alertEmail string
@description('Private DNS zone used for the two VM host records.')
param dnsZoneName string = 'lab.internal'
@description('Resource tags applied to lab resources.')
param tags object = {
  project: 'global-vnet-peering-lab'
  environment: 'learning'
  managedBy: 'bicep'
}
var westVnetName = 'vnet-west-lab'
var eastVnetName = 'vnet-east-lab'
var westAddressPrefix = '10.10.0.0/16'
var eastAddressPrefix = '10.20.0.0/16'
var westSubnetPrefix = '10.10.1.0/24'
var eastSubnetPrefix = '10.20.1.0/24'
var bastionSubnetPrefix = '10.10.2.0/26'
resource logAnalytics 'Microsoft.OperationalInsights/workspaces@2022-10-01' = {
  name: 'law-vnet-lab'
  location: eastLocation
  tags: tags
  properties: {
    retentionInDays: 30
    sku: {
      name: 'PerGB2018'
    }
  }
}
resource dataCollectionRule 'Microsoft.Insights/dataCollectionRules@2023-03-11' = {
  name: 'dcr-linux-vnet-lab'
  location: eastLocation
  kind: 'Linux'
  tags: tags
  properties: {
    dataSources: {
      performanceCounters: [
        {
          name: 'linuxPerformanceCounters'
          streams: ['Microsoft-Perf']
          samplingFrequencyInSeconds: 60
          counterSpecifiers: [
            '\\Processor(*)\\% Processor Time'
            '\\Memory(*)\\% Used Memory'
          ]
        }
      ]
      syslog: [
        {
          name: 'linuxSyslog'
          streams: ['Microsoft-Syslog']
          facilityNames: ['auth', 'authpriv', 'daemon', 'syslog']
          logLevels: ['Info', 'Notice', 'Warning', 'Error', 'Critical', 'Alert', 'Emergency']
        }
      ]
    }
    destinations: {
      logAnalytics: [
        {
          name: 'centralWorkspace'
          workspaceResourceId: logAnalytics.id
        }
      ]
    }
    dataFlows: [
      {
        streams: ['Microsoft-Perf']
        destinations: ['centralWorkspace']
      }
      {
        streams: ['Microsoft-Syslog']
        destinations: ['centralWorkspace']
      }
    ]
  }
}
module west './modules/region.bicep' = {
  name: 'west-region'
  params: {
    location: westLocation
    regionLabel: 'west'
    vnetName: westVnetName
    addressPrefix: westAddressPrefix
    subnetPrefix: westSubnetPrefix
    peerAddressPrefix: eastAddressPrefix
    bastionSubnetPrefix: bastionSubnetPrefix
    enableBastionSubnet: true
    vmName: 'vm-west-lab'
    vmZone: westZone
    vmSize: vmSize
    adminUsername: adminUsername
    adminSshPublicKey: adminSshPublicKey
    dataCollectionRuleId: dataCollectionRule.id
    tags: tags
  }
}
module east './modules/region.bicep' = {
  name: 'east-region'
  params: {
    location: eastLocation
    regionLabel: 'east'
    vnetName: eastVnetName
    addressPrefix: eastAddressPrefix
    subnetPrefix: eastSubnetPrefix
    peerAddressPrefix: westAddressPrefix
    bastionSubnetPrefix: bastionSubnetPrefix
    enableBastionSubnet: false
    vmName: 'vm-east-lab'
    vmZone: eastZone
    vmSize: vmSize
    adminUsername: adminUsername
    adminSshPublicKey: adminSshPublicKey
    dataCollectionRuleId: dataCollectionRule.id
    tags: tags
  }
}
resource westVnet 'Microsoft.Network/virtualNetworks@2024-05-01' existing = {
  name: westVnetName
}
resource eastVnet 'Microsoft.Network/virtualNetworks@2024-05-01' existing = {
  name: eastVnetName
}
resource westToEastPeering 'Microsoft.Network/virtualNetworks/virtualNetworkPeerings@2024-05-01' = {
  parent: westVnet
  name: 'west-to-east'
  dependsOn: [west, east]
  properties: {
    remoteVirtualNetwork: {
      id: eastVnet.id
    }
    allowVirtualNetworkAccess: true
    allowForwardedTraffic: false
    allowGatewayTransit: false
    useRemoteGateways: false
  }
}
resource eastToWestPeering 'Microsoft.Network/virtualNetworks/virtualNetworkPeerings@2024-05-01' = {
  parent: eastVnet
  name: 'east-to-west'
  dependsOn: [west, east]
  properties: {
    remoteVirtualNetwork: {
      id: westVnet.id
    }
    allowVirtualNetworkAccess: true
    allowForwardedTraffic: false
    allowGatewayTransit: false
    useRemoteGateways: false
  }
}
resource bastionPublicIp 'Microsoft.Network/publicIPAddresses@2024-05-01' = {
  name: 'pip-bastion-west-lab'
  location: westLocation
  tags: tags
  sku: {
    name: 'Standard'
  }
  properties: {
    publicIPAllocationMethod: 'Static'
    publicIPAddressVersion: 'IPv4'
  }
}
resource bastion 'Microsoft.Network/bastionHosts@2025-05-01' = {
  name: 'bas-west-lab'
  location: westLocation
  dependsOn: [west]
  tags: tags
  sku: {
    name: 'Basic'
  }
  properties: {
    ipConfigurations: [
      {
        name: 'bastion-ipconfig'
        properties: {
          subnet: {
            id: resourceId('Microsoft.Network/virtualNetworks/subnets', westVnet.name, 'AzureBastionSubnet')
          }
          publicIPAddress: {
            id: bastionPublicIp.id
          }
        }
      }
    ]
  }
}
resource monitoringActionGroup 'Microsoft.Insights/actionGroups@2023-01-01' = {
  name: 'ag-vnet-lab'
  location: 'global'
  tags: tags
  properties: {
    groupShortName: 'vnetlab'
    enabled: true
    emailReceivers: [
      {
        name: 'monitoring-contact'
        emailAddress: alertEmail
        useCommonAlertSchema: true
      }
    ]
  }
}
resource westCpuAlert 'Microsoft.Insights/metricAlerts@2018-03-01' = {
  name: 'alert-west-high-cpu'
  location: 'global'
  tags: tags
  properties: {
    description: 'West VM average CPU is above 80 percent for five minutes.'
    severity: 2
    enabled: true
    scopes: [west.outputs.vmId]
    evaluationFrequency: 'PT1M'
    windowSize: 'PT5M'
    criteria: {
      'odata.type': 'Microsoft.Azure.Monitor.SingleResourceMultipleMetricCriteria'
      allOf: [
        {
          criterionType: 'StaticThresholdCriterion'
          name: 'HighCpu'
          metricName: 'Percentage CPU'
          metricNamespace: 'Microsoft.Compute/virtualMachines'
          operator: 'GreaterThan'
          threshold: 80
          timeAggregation: 'Average'
          dimensions: []
          skipMetricValidation: false
        }
      ]
    }
    autoMitigate: true
    targetResourceType: 'Microsoft.Compute/virtualMachines'
    targetResourceRegion: westLocation
    actions: [
      {
        actionGroupId: monitoringActionGroup.id
      }
    ]
  }
}
resource eastCpuAlert 'Microsoft.Insights/metricAlerts@2018-03-01' = {
  name: 'alert-east-high-cpu'
  location: 'global'
  tags: tags
  properties: {
    description: 'East VM average CPU is above 80 percent for five minutes.'
    severity: 2
    enabled: true
    scopes: [east.outputs.vmId]
    evaluationFrequency: 'PT1M'
    windowSize: 'PT5M'
    criteria: {
      'odata.type': 'Microsoft.Azure.Monitor.SingleResourceMultipleMetricCriteria'
      allOf: [
        {
          criterionType: 'StaticThresholdCriterion'
          name: 'HighCpu'
          metricName: 'Percentage CPU'
          metricNamespace: 'Microsoft.Compute/virtualMachines'
          operator: 'GreaterThan'
          threshold: 80
          timeAggregation: 'Average'
          dimensions: []
          skipMetricValidation: false
        }
      ]
    }
    autoMitigate: true
    targetResourceType: 'Microsoft.Compute/virtualMachines'
    targetResourceRegion: eastLocation
    actions: [
      {
        actionGroupId: monitoringActionGroup.id
      }
    ]
  }
}
resource bastionDiagnostics 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  name: 'send-bastion-audit-to-law'
  scope: bastion
  properties: {
    workspaceId: logAnalytics.id
    logs: [
      {
        category: 'BastionAuditLogs'
        enabled: true
      }
    ]
    metrics: []
  }
}
resource privateDnsZone 'Microsoft.Network/privateDnsZones@2024-06-01' = {
  name: dnsZoneName
  location: 'global'
  tags: tags
}
resource westDnsLink 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2024-06-01' = {
  parent: privateDnsZone
  name: 'link-west-vnet'
  location: 'global'
  dependsOn: [west]
  properties: {
    registrationEnabled: false
    virtualNetwork: {
      id: westVnet.id
    }
  }
}
resource eastDnsLink 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2024-06-01' = {
  parent: privateDnsZone
  name: 'link-east-vnet'
  location: 'global'
  dependsOn: [east]
  properties: {
    registrationEnabled: false
    virtualNetwork: {
      id: eastVnet.id
    }
  }
}
resource westDnsRecord 'Microsoft.Network/privateDnsZones/A@2024-06-01' = {
  parent: privateDnsZone
  name: 'vm-west'
  properties: {
    ttl: 300
    aRecords: [
      {
        ipv4Address: west.outputs.vmPrivateIp
      }
    ]
  }
}
resource eastDnsRecord 'Microsoft.Network/privateDnsZones/A@2024-06-01' = {
  parent: privateDnsZone
  name: 'vm-east'
  properties: {
    ttl: 300
    aRecords: [
      {
        ipv4Address: east.outputs.vmPrivateIp
      }
    ]
  }
}
output westVnetId string = westVnet.id
output eastVnetId string = eastVnet.id
output westVmId string = west.outputs.vmId
output eastVmId string = east.outputs.vmId
output westVmPrivateIp string = west.outputs.vmPrivateIp
output eastVmPrivateIp string = east.outputs.vmPrivateIp
output westVmFqdn string = 'vm-west.${dnsZoneName}'
output eastVmFqdn string = 'vm-east.${dnsZoneName}'
output privateDnsZoneName string = privateDnsZone.name
output bastionName string = bastion.name
output bastionPublicIp string = bastionPublicIp.properties.ipAddress
output westNsgName string = west.outputs.nsgName
output eastNsgName string = east.outputs.nsgName







