@description('Azure region for the virtual network.')
param location string

@description('Name of the virtual network.')
param virtualNetworkName string

@description('Name of the network security group attached to the Function integration subnet.')
param networkSecurityGroupName string

@description('Address space for the virtual network.')
param virtualNetworkAddressPrefix string = '10.20.0.0/24'

@description('Address prefix for the Flex Consumption integration subnet.')
param functionSubnetPrefix string = '10.20.0.0/27'

@description('Address prefix for private endpoints.')
param privateEndpointSubnetPrefix string = '10.20.0.32/27'

@description('Tags applied to network resources.')
param tags object = {}

var functionSubnetName = 'functions'
var privateEndpointSubnetName = 'private-endpoints'

resource functionNsg 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: networkSecurityGroupName
  location: location
  tags: tags
  properties: {
    securityRules: [
      {
        name: 'AllowAllOutbound'
        properties: {
          priority: 100
          direction: 'Outbound'
          access: 'Allow'
          protocol: '*'
          sourceAddressPrefix: '*'
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '*'
        }
      }
    ]
  }
}

resource virtualNetwork 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: virtualNetworkName
  location: location
  tags: tags
  properties: {
    addressSpace: {
      addressPrefixes: [
        virtualNetworkAddressPrefix
      ]
    }
    subnets: [
      {
        name: functionSubnetName
        properties: {
          addressPrefix: functionSubnetPrefix
          delegations: [
            {
              name: 'flex-consumption'
              properties: {
                serviceName: 'Microsoft.App/environments'
              }
            }
          ]
          networkSecurityGroup: {
            id: functionNsg.id
          }
        }
      }
      {
        name: privateEndpointSubnetName
        properties: {
          addressPrefix: privateEndpointSubnetPrefix
          privateEndpointNetworkPolicies: 'Disabled'
        }
      }
    ]
  }
}

output virtualNetworkId string = virtualNetwork.id
output virtualNetworkName string = virtualNetwork.name
output functionSubnetId string = resourceId('Microsoft.Network/virtualNetworks/subnets', virtualNetwork.name, functionSubnetName)
output privateEndpointSubnetId string = resourceId('Microsoft.Network/virtualNetworks/subnets', virtualNetwork.name, privateEndpointSubnetName)
output networkSecurityGroupId string = functionNsg.id
