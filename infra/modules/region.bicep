
//Region template which is called twice, once for East and once for West


targetScope = 'resourceGroup'
@description('Azure region where this regional VNet and VM are deployed.')
param location string
@description('Short region label used in resource names.')
@allowed([
  'east'
  'west'
])
//Declaration for caller to fix location, names
param regionLabel string
param vnetName string
param addressPrefix string
param subnetPrefix string
param peerAddressPrefix string //region 2 address
param bastionSubnetPrefix string //enable bastion in subnet West only
param enableBastionSubnet bool
param vmName string
@description('Availability zone number for the VM.')
@allowed([
  '1'
  '2'
  '3'
])

//subnet objects with reusable values
param vmZone string
param vmSize string
param adminUsername string
param adminSshPublicKey string
param dataCollectionRuleId string //collects data for VM monitoring
param tags object
var subnetName = 'workload'
var nsgName = 'nsg-${regionLabel}-lab'
var nicName = 'nic-${regionLabel}-lab'
var workloadSubnet = {
  name: subnetName
  properties: {
    addressPrefix: subnetPrefix
    networkSecurityGroup: {
      id: nsg.id
    }
  }
}
var bastionSubnet = {
  name: 'AzureBastionSubnet'
  properties: {
    addressPrefix: bastionSubnetPrefix
  }
}

/*Creates NSG rules for the region and defines its custom rules

Following section defines priority numbers in where lower priority is evaluated first.

First listed are inbound rules
*/
resource nsg 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: nsgName
  location: location
  tags: tags
  properties: {
    securityRules: [
      {
        name: 'Allow-ICMP-From-Peer-VNet'
        properties: {
          description: 'Allow ping between the two peered regional VNets.'
          protocol: 'Icmp'
          sourcePortRange: '*'
          destinationPortRange: '*'
          sourceAddressPrefix: peerAddressPrefix
          destinationAddressPrefix: '*'
          access: 'Allow'
          priority: 110 //priority to allow ICMP from other Vnet which allows project's ping connectivity check
          direction: 'Inbound'
        }
      }
      {
        name: 'Allow-SSH-From-Bastion-Subnet'
        properties: {
          description: 'Allow SSH only from the centralized Azure Bastion subnet.'
          protocol: 'Tcp'
          sourcePortRange: '*'
          destinationPortRange: '22'
          sourceAddressPrefix: bastionSubnetPrefix
          destinationAddressPrefix: '*'
          access: 'Allow'
          priority: 120 //Prio allows HTTP to the internet service tag
          direction: 'Inbound'
        }
      }
      {
        name: 'Deny-Other-Inbound'
        properties: {
          description: 'Explicitly deny inbound traffic not matched by the allow rules.'
          protocol: '*'
          sourcePortRange: '*'
          destinationPortRange: '*'
          sourceAddressPrefix: '*'
          destinationAddressPrefix: '*'
          access: 'Deny'
          priority: 4096 //deny other inbound traffic
          direction: 'Inbound'
        }
      }
      {
        //Outbound rules
        name: 'Allow-Peer-VNet-Outbound'
        properties: {
          description: 'Allow private traffic to the paired regional VNet.'
          protocol: '*'
          sourcePortRange: '*'
          destinationPortRange: '*'
          sourceAddressPrefix: '*'
          destinationAddressPrefix: peerAddressPrefix
          access: 'Allow'
          priority: 100 //allows traffic to other Vnet
          direction: 'Outbound'
        }
      }
      {
        name: 'Allow-DNS-Outbound'
        properties: {
          description: 'Allow DNS lookups to Azure platform DNS.'
          protocol: 'Udp'
          sourcePortRange: '*'
          destinationPortRange: '53'
          sourceAddressPrefix: '*'
          destinationAddressPrefix: 'AzurePlatformDNS'
          access: 'Allow'
          priority: 110 //DNS queries allowed
          direction: 'Outbound'
        }
      }
      {
        name: 'Allow-HTTP-Outbound'
        properties: {
          description: 'Allow HTTP for operating system package repositories and redirects.'
          protocol: 'Tcp'
          sourcePortRange: '*'
          destinationPortRange: '80'
          sourceAddressPrefix: '*'
          destinationAddressPrefix: 'Internet'
          access: 'Allow'
          priority: 120 //allows HTTP to internet service tag
          direction: 'Outbound'
        }
      }
      {
        name: 'Allow-HTTPS-Outbound'
        properties: {
          description: 'Allow HTTPS for secure operating system package and service access.'
          protocol: 'Tcp'
          sourcePortRange: '*'
          destinationPortRange: '443'
          sourceAddressPrefix: '*'
          destinationAddressPrefix: 'Internet'
          access: 'Allow'
          priority: 130 //allows HTTPS to the internet service tag
          direction: 'Outbound'
        }
      }
    ]
  }
}
resource vnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: vnetName
  location: location
  tags: tags
  properties: {
    addressSpace: {
      addressPrefixes: [
        addressPrefix
      ]
    }
    subnets: enableBastionSubnet
      ? [
          workloadSubnet
          bastionSubnet
        ]
      : [
          workloadSubnet
        ]
  }
}

/*Section below supplies Vnet with supplied address prefix
If caller sets enableBastionSubnet to 'true' then Vnet gets both Subnets
Subnet West is where Bastion is deployed. Subnet East gets only the workload subnet
*/
resource nic 'Microsoft.Network/networkInterfaces@2024-05-01' = {
  name: nicName
  location: location
  tags: tags
  properties: {
    ipConfigurations: [
      {
        name: 'ipconfig1'
        properties: {
          privateIPAllocationMethod: 'Dynamic'
          subnet: {
            id: resourceId('Microsoft.Network/virtualNetworks/subnets', vnet.name, subnetName)
          }
        }
      }
    ]
  }
}
resource vm 'Microsoft.Compute/virtualMachines@2024-11-01' = {
  name: vmName
  location: location
  zones: [
    vmZone
  ]
  tags: tags
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    hardwareProfile: {
      vmSize: vmSize
    }
    osProfile: {
      computerName: vmName
      adminUsername: adminUsername
      linuxConfiguration: {
        disablePasswordAuthentication: true
        ssh: {
          publicKeys: [
            {
              path: '/home/${adminUsername}/.ssh/authorized_keys'
              keyData: adminSshPublicKey
            }
          ]
        }
      }
    }
    storageProfile: {
      imageReference: {
        publisher: 'Canonical'
        offer: 'ubuntu-24_04-lts'
        sku: 'server'
        version: 'latest'
      }
      osDisk: {
        name: 'osdisk-${regionLabel}-lab'
        createOption: 'FromImage'
        managedDisk: {
          storageAccountType: 'StandardSSD_LRS'
        }
      }
    }
    networkProfile: {
      networkInterfaces: [
        {
          id: nic.id
          properties: {
            primary: true
          }
        }
      ]
    }
    diagnosticsProfile: {
      bootDiagnostics: {
        enabled: true
      }
    }
  }
}
resource azureMonitorAgent 'Microsoft.Compute/virtualMachines/extensions@2024-11-01' = {
  parent: vm
  name: 'AzureMonitorLinuxAgent'
  location: location
  properties: {
    publisher: 'Microsoft.Azure.Monitor'
    type: 'AzureMonitorLinuxAgent'
    typeHandlerVersion: '1.0'
    autoUpgradeMinorVersion: true
    enableAutomaticUpgrade: true
  }
}
resource dataCollectionAssociation 'Microsoft.Insights/dataCollectionRuleAssociations@2022-06-01' = {
  name: 'linux-monitoring-dcr-association'
  scope: vm
  properties: {
    dataCollectionRuleId: dataCollectionRuleId
  }
}
output vnetId string = vnet.id
output vnetName string = vnet.name
output nsgName string = nsg.name
output vmId string = vm.id
output vmName string = vm.name
output vmPrivateIp string = nic.properties.ipConfigurations[0].properties.privateIPAddress




