@description('Azure region for the API Management service.')
param location string

@description('Name of the API Management service.')
param apimName string

@description('Publisher email shown in the developer portal / notifications.')
param publisherEmail string

@description('Publisher (organization) name.')
param publisherName string

@description('Default host name of the backend Function App (e.g. myfunc.azurewebsites.net).')
param functionAppHostName string

@description('Entra ID resource/audience used by APIM managed identity to call the Function App. Set to the Function App registration Application ID URI / client id once Easy Auth is configured. Leave blank to skip token acquisition.')
param functionAuthResource string = ''

@description('Tags applied to the API Management service.')
param tags object = {}

resource apim 'Microsoft.ApiManagement/service@2023-09-01-preview' = {
  name: apimName
  location: location
  tags: tags
  sku: {
    name: 'Developer'
    capacity: 1
  }
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    publisherEmail: publisherEmail
    publisherName: publisherName
    // Developer Portal is available by default on the Developer tier.
  }
}

resource backend 'Microsoft.ApiManagement/service/backends@2023-09-01-preview' = {
  parent: apim
  name: 'group-subscriptions-functions'
  properties: {
    protocol: 'http'
    url: 'https://${functionAppHostName}/api'
  }
}

resource api 'Microsoft.ApiManagement/service/apis@2023-09-01-preview' = {
  parent: apim
  name: 'group-subscriptions'
  properties: {
    displayName: 'Group Subscriptions'
    path: 'group-subscriptions'
    protocols: [
      'https'
    ]
    subscriptionRequired: true
    apiType: 'http'
  }
}

var operations = [
  {
    name: 'get-group-subscriptions'
    displayName: 'List Group Subscriptions'
    method: 'GET'
    urlTemplate: '/group-subscriptions'
    templateParameters: []
  }
  {
    name: 'save-group-subscription'
    displayName: 'Save Group Subscription'
    method: 'POST'
    urlTemplate: '/group-subscriptions'
    templateParameters: []
  }
  {
    name: 'get-user-groups'
    displayName: 'Get User Groups'
    method: 'GET'
    urlTemplate: '/users/{userId}/groups'
    templateParameters: [
      {
        name: 'userId'
        type: 'string'
        required: true
      }
    ]
  }
  {
    name: 'manage-group-subscription'
    displayName: 'Manage Group Subscription'
    method: 'POST'
    urlTemplate: '/group-subscriptions/{subscriptionId}/{action}'
    templateParameters: [
      {
        name: 'subscriptionId'
        type: 'string'
        required: true
      }
      {
        name: 'action'
        type: 'string'
        required: true
      }
    ]
  }
]

resource apiOperations 'Microsoft.ApiManagement/service/apis/operations@2023-09-01-preview' = [for op in operations: {
  parent: api
  name: op.name
  properties: {
    displayName: op.displayName
    method: op.method
    urlTemplate: op.urlTemplate
    templateParameters: op.templateParameters
  }
}]

var managedIdentitySnippet = empty(functionAuthResource)
  ? ''
  : '<authentication-managed-identity resource="${functionAuthResource}" />'

resource apiPolicy 'Microsoft.ApiManagement/service/apis/policies@2023-09-01-preview' = {
  parent: api
  name: 'policy'
  properties: {
    format: 'rawxml'
    value: '<policies><inbound><base />${managedIdentitySnippet}<set-backend-service backend-id="${backend.name}" /></inbound><backend><base /></backend><outbound><base /></outbound><on-error><base /></on-error></policies>'
  }
  dependsOn: [
    apiOperations
  ]
}

// --- Products: default Starter/Unlimited plus a custom Group Subscriptions product ---
// The Starter and Unlimited products are auto-created by APIM on service provisioning; declaring
// them here makes their published state and API assignment reproducible in IaC. The application
// enforces its own per-user / per-group limits, so subscriptionsLimit is set high here and further
// raised post-deploy by infra/scripts/Set-ProductSubscriptionLimits.ps1.

var apimProducts = [
  {
    id: 'starter'
    displayName: 'Starter'
    description: 'Starter product for evaluating the Group Subscriptions API.'
    approvalRequired: false
    subscriptionsLimit: 10000
  }
  {
    id: 'unlimited'
    displayName: 'Unlimited'
    description: 'Unlimited access to the Group Subscriptions API (approval required).'
    approvalRequired: true
    subscriptionsLimit: 10000
  }
  {
    id: 'group-subscriptions'
    displayName: 'Group Subscriptions'
    description: 'Product backing self-service, Entra ID group-governed subscriptions.'
    approvalRequired: false
    subscriptionsLimit: 10000
  }
]

resource products 'Microsoft.ApiManagement/service/products@2023-09-01-preview' = [for p in apimProducts: {
  parent: apim
  name: p.id
  properties: {
    displayName: p.displayName
    description: p.description
    subscriptionRequired: true
    approvalRequired: p.approvalRequired
    subscriptionsLimit: p.subscriptionsLimit
    state: 'published'
  }
}]

resource productApis 'Microsoft.ApiManagement/service/products/apis@2023-09-01-preview' = [for (p, i) in apimProducts: {
  parent: products[i]
  name: api.name
}]



var apimGroups = [
  'Group1'
  'Group2'
  'Group3'
]

resource groups 'Microsoft.ApiManagement/service/groups@2023-09-01-preview' = [for g in apimGroups: {
  parent: apim
  name: toLower(g)
  properties: {
    displayName: g
    type: 'custom'
  }
}]

var apimUsers = [
  {
    id: 'testuser1'
    email: 'testuser1@apim.com'
    firstName: 'Test'
    lastName: 'User1'
  }
  {
    id: 'testuser2'
    email: 'testuser2@apim.com'
    firstName: 'Test'
    lastName: 'User2'
  }
]

resource users 'Microsoft.ApiManagement/service/users@2023-09-01-preview' = [for u in apimUsers: {
  parent: apim
  name: u.id
  properties: {
    email: u.email
    firstName: u.firstName
    lastName: u.lastName
    password: 'verydifficultpassword123'
    state: 'active'
    confirmation: 'signup'
  }
}]

var memberships = [
  {
    group: 'group1'
    user: 'testuser1'
  }
  {
    group: 'group2'
    user: 'testuser1'
  }
  {
    group: 'group2'
    user: 'testuser2'
  }
  {
    group: 'group3'
    user: 'testuser2'
  }
]

resource groupMemberships 'Microsoft.ApiManagement/service/groups/users@2023-09-01-preview' = [for m in memberships: {
  name: '${apimName}/${m.group}/${m.user}'
  dependsOn: [
    groups
    users
  ]
}]

// Make the custom Group Subscriptions product visible to the seeded custom groups so their members
// can see and subscribe to it in the developer portal (default products are only visible to the
// built-in Administrators/Developers groups).
resource productGroups 'Microsoft.ApiManagement/service/products/groups@2023-09-01-preview' = [for g in apimGroups: {
  name: '${apimName}/group-subscriptions/${toLower(g)}'
  dependsOn: [
    products
    groups
  ]
}]

output apimName string = apim.name
output apimId string = apim.id
output apimPrincipalId string = apim.identity.principalId
output gatewayUrl string = apim.properties.gatewayUrl
output developerPortalUrl string = apim.properties.developerPortalUrl
output productIds array = [for p in apimProducts: p.id]
