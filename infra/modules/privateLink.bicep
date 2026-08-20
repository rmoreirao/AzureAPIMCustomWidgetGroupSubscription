@description('Azure region for private endpoints.')
param location string

@description('Prefix used for private endpoint resource names.')
param namePrefix string

@description('Resource ID of the virtual network linked to private DNS zones.')
param virtualNetworkId string

@description('Resource ID of the subnet dedicated to private endpoints.')
param privateEndpointSubnetId string

@description('Resource ID of the Cosmos DB account.')
param cosmosAccountId string

@description('Resource ID of the Function storage account.')
param storageAccountId string

@description('Tags applied to private endpoints.')
param tags object = {}

var cosmosPrivateDnsZoneName = 'privatelink.documents.azure.com'
var storageServices = [
  {
    groupId: 'blob'
    privateDnsZoneName: 'privatelink.blob.${environment().suffixes.storage}'
  }
  {
    groupId: 'queue'
    privateDnsZoneName: 'privatelink.queue.${environment().suffixes.storage}'
  }
  {
    groupId: 'table'
    privateDnsZoneName: 'privatelink.table.${environment().suffixes.storage}'
  }
]

resource cosmosPrivateDnsZone 'Microsoft.Network/privateDnsZones@2024-06-01' = {
  name: cosmosPrivateDnsZoneName
  location: 'global'
}

resource cosmosDnsLink 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2024-06-01' = {
  parent: cosmosPrivateDnsZone
  name: '${namePrefix}-cosmos-link'
  location: 'global'
  properties: {
    registrationEnabled: false
    virtualNetwork: {
      id: virtualNetworkId
    }
  }
}

resource storagePrivateDnsZones 'Microsoft.Network/privateDnsZones@2024-06-01' = [for service in storageServices: {
  name: service.privateDnsZoneName
  location: 'global'
}]

resource storageDnsLinks 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2024-06-01' = [for (service, index) in storageServices: {
  parent: storagePrivateDnsZones[index]
  name: '${namePrefix}-${service.groupId}-link'
  location: 'global'
  properties: {
    registrationEnabled: false
    virtualNetwork: {
      id: virtualNetworkId
    }
  }
}]

resource cosmosPrivateEndpoint 'Microsoft.Network/privateEndpoints@2024-05-01' = {
  name: '${namePrefix}-cosmos-pe'
  location: location
  tags: tags
  properties: {
    subnet: {
      id: privateEndpointSubnetId
    }
    privateLinkServiceConnections: [
      {
        name: 'cosmos'
        properties: {
          privateLinkServiceId: cosmosAccountId
          groupIds: [
            'Sql'
          ]
        }
      }
    ]
  }
}

resource cosmosDnsZoneGroup 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2024-05-01' = {
  parent: cosmosPrivateEndpoint
  name: 'default'
  properties: {
    privateDnsZoneConfigs: [
      {
        name: 'cosmos'
        properties: {
          privateDnsZoneId: cosmosPrivateDnsZone.id
        }
      }
    ]
  }
}

resource storagePrivateEndpoints 'Microsoft.Network/privateEndpoints@2024-05-01' = [for service in storageServices: {
  name: '${namePrefix}-storage-${service.groupId}-pe'
  location: location
  tags: tags
  properties: {
    subnet: {
      id: privateEndpointSubnetId
    }
    privateLinkServiceConnections: [
      {
        name: service.groupId
        properties: {
          privateLinkServiceId: storageAccountId
          groupIds: [
            service.groupId
          ]
        }
      }
    ]
  }
}]

resource storageDnsZoneGroups 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2024-05-01' = [for (service, index) in storageServices: {
  parent: storagePrivateEndpoints[index]
  name: 'default'
  properties: {
    privateDnsZoneConfigs: [
      {
        name: service.groupId
        properties: {
          privateDnsZoneId: storagePrivateDnsZones[index].id
        }
      }
    ]
  }
}]

output cosmosPrivateEndpointId string = cosmosPrivateEndpoint.id
output storagePrivateEndpointIds array = [for (service, index) in storageServices: storagePrivateEndpoints[index].id]
