// Private Azure PaaS Access Lab
// Learning lab: Azure Storage and Key Vault reachable only through private
// endpoints, with Private DNS, least-privilege NSGs, and optional test VM /
// Azure Bastion (both off by default for cost control).
// Nothing here contains credentials, tenant IDs, or production data.

@description('Azure region for the lab resources.')
param location string = resourceGroup().location

@description('Short prefix used in resource names. Lowercase letters and numbers only.')
@minLength(3)
@maxLength(9)
param prefix string = 'paaslab'

@description('VNet address space.')
param vnetAddressSpace string = '10.30.0.0/16'

@description('Workload subnet prefix (test VM lives here when enabled).')
param workloadSubnetPrefix string = '10.30.1.0/24'

@description('Private-endpoint subnet prefix (storage and Key Vault endpoints live here).')
param privateEndpointSubnetPrefix string = '10.30.2.0/24'

@description('Management subnet prefix (jump/admin tooling would live here).')
param managementSubnetPrefix string = '10.30.3.0/24'

@description('AzureBastionSubnet prefix. The subnet is always created (free); Bastion itself is optional.')
param bastionSubnetPrefix string = '10.30.4.0/26'

@description('Deploy a small Linux test VM with a system-assigned managed identity. Ongoing cost while running.')
param deployTestVm bool = false

@description('Deploy Azure Bastion for private VM administration. Ongoing cost.')
param deployBastion bool = false

@description('SSH public key for the optional test VM. Required only when deployTestVm is true. This is a public key, not a secret.')
param sshPublicKey string = ''

@description('Admin username for the optional test VM.')
param adminUsername string = 'azureuser'

@description('VM size for the optional test VM.')
param vmSize string = 'Standard_B1s'

@description('Allow shared-key (account key / SAS) access to storage. Default false = Microsoft Entra ID authorisation only. Set true only if a tool you are testing cannot use Entra ID.')
param allowSharedKeyAccess bool = false

@description('Tags applied to every resource.')
param tags object = {
  project: 'private-azure-paas-access-lab'
  environment: 'lab'
  owner: 'Emmanuel Oscar Sowah Jnr'
  purpose: 'AZ-700 private access practice'
}

var vnetName = 'vnet-${prefix}'
var storageName = 'st${prefix}${uniqueString(resourceGroup().id)}'
var keyVaultName = 'kv-${prefix}-${uniqueString(resourceGroup().id)}'
var logAnalyticsName = 'log-${prefix}'

// Built-in role definition IDs
var keyVaultSecretsUserRoleId = '4633458b-17de-408a-b874-0445c86b69e6'
var storageBlobDataReaderRoleId = '2a2b9908-6ea1-4ae2-8e65-a410df84e7d1'

resource logAnalytics 'Microsoft.OperationalInsights/workspaces@2023-09-01' = {
  name: logAnalyticsName
  location: location
  tags: tags
  properties: {
    sku: {
      name: 'PerGB2018'
    }
    retentionInDays: 30
  }
}

// ---------- Network security groups (least privilege) ----------

resource nsgWorkload 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: 'nsg-${prefix}-workload'
  location: location
  tags: tags
  properties: {
    securityRules: [
      {
        name: 'Allow-Ssh-From-Bastion'
        properties: {
          priority: 100
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourceAddressPrefix: bastionSubnetPrefix
          sourcePortRange: '*'
          destinationAddressPrefix: workloadSubnetPrefix
          destinationPortRange: '22'
        }
      }
      {
        name: 'Allow-Ssh-From-Management'
        properties: {
          priority: 110
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourceAddressPrefix: managementSubnetPrefix
          sourcePortRange: '*'
          destinationAddressPrefix: workloadSubnetPrefix
          destinationPortRange: '22'
        }
      }
      {
        name: 'Deny-Internet-Inbound'
        properties: {
          priority: 4000
          direction: 'Inbound'
          access: 'Deny'
          protocol: '*'
          sourceAddressPrefix: 'Internet'
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '*'
        }
      }
      {
        name: 'Allow-Https-To-PrivateEndpoints'
        properties: {
          priority: 100
          direction: 'Outbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourceAddressPrefix: workloadSubnetPrefix
          sourcePortRange: '*'
          destinationAddressPrefix: privateEndpointSubnetPrefix
          destinationPortRange: '443'
        }
      }
    ]
  }
}

resource nsgPrivateEndpoints 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: 'nsg-${prefix}-private-endpoints'
  location: location
  tags: tags
  properties: {
    securityRules: [
      {
        name: 'Allow-Https-From-Workload'
        properties: {
          priority: 100
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourceAddressPrefix: workloadSubnetPrefix
          sourcePortRange: '*'
          destinationAddressPrefix: privateEndpointSubnetPrefix
          destinationPortRange: '443'
        }
      }
      {
        name: 'Allow-Https-From-Management'
        properties: {
          priority: 110
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourceAddressPrefix: managementSubnetPrefix
          sourcePortRange: '*'
          destinationAddressPrefix: privateEndpointSubnetPrefix
          destinationPortRange: '443'
        }
      }
      {
        name: 'Deny-All-Other-Inbound'
        properties: {
          priority: 4000
          direction: 'Inbound'
          access: 'Deny'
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

resource nsgManagement 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: 'nsg-${prefix}-management'
  location: location
  tags: tags
  properties: {
    securityRules: [
      {
        name: 'Allow-Ssh-From-Bastion'
        properties: {
          priority: 100
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourceAddressPrefix: bastionSubnetPrefix
          sourcePortRange: '*'
          destinationAddressPrefix: managementSubnetPrefix
          destinationPortRange: '22'
        }
      }
      {
        name: 'Deny-Internet-Inbound'
        properties: {
          priority: 4000
          direction: 'Inbound'
          access: 'Deny'
          protocol: '*'
          sourceAddressPrefix: 'Internet'
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '*'
        }
      }
      {
        name: 'Allow-Https-To-PrivateEndpoints'
        properties: {
          priority: 100
          direction: 'Outbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourceAddressPrefix: managementSubnetPrefix
          sourcePortRange: '*'
          destinationAddressPrefix: privateEndpointSubnetPrefix
          destinationPortRange: '443'
        }
      }
    ]
  }
}

// ---------- Virtual network ----------

resource vnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: vnetName
  location: location
  tags: tags
  properties: {
    addressSpace: {
      addressPrefixes: [
        vnetAddressSpace
      ]
    }
    subnets: [
      {
        name: 'snet-workload'
        properties: {
          addressPrefix: workloadSubnetPrefix
          networkSecurityGroup: {
            id: nsgWorkload.id
          }
        }
      }
      {
        name: 'snet-private-endpoints'
        properties: {
          addressPrefix: privateEndpointSubnetPrefix
          networkSecurityGroup: {
            id: nsgPrivateEndpoints.id
          }
          // Required so the NSG above actually applies to private endpoints.
          privateEndpointNetworkPolicies: 'Enabled'
          privateLinkServiceNetworkPolicies: 'Enabled'
        }
      }
      {
        name: 'snet-management'
        properties: {
          addressPrefix: managementSubnetPrefix
          networkSecurityGroup: {
            id: nsgManagement.id
          }
        }
      }
      {
        // Name is mandatory for Azure Bastion. No NSG: Bastion manages its own
        // required rules; adding a restrictive NSG here commonly breaks it.
        name: 'AzureBastionSubnet'
        properties: {
          addressPrefix: bastionSubnetPrefix
        }
      }
    ]
  }
}

// ---------- Private DNS ----------
// Zone names are fixed by Azure for these services. Registration is disabled:
// records for the private endpoints are created by the DNS zone groups below,
// not by VM auto-registration.

resource blobDnsZone 'Microsoft.Network/privateDnsZones@2020-06-01' = {
  name: 'privatelink.blob.${environment().suffixes.storage}'
  location: 'global'
  tags: tags
}

resource blobDnsZoneLink 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2020-06-01' = {
  parent: blobDnsZone
  name: 'link-${prefix}-vnet'
  location: 'global'
  tags: tags
  properties: {
    registrationEnabled: false
    virtualNetwork: {
      id: vnet.id
    }
  }
}

resource vaultDnsZone 'Microsoft.Network/privateDnsZones@2020-06-01' = {
  name: 'privatelink.vaultcore.azure.net'
  location: 'global'
  tags: tags
}

resource vaultDnsZoneLink 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2020-06-01' = {
  parent: vaultDnsZone
  name: 'link-${prefix}-vnet'
  location: 'global'
  tags: tags
  properties: {
    registrationEnabled: false
    virtualNetwork: {
      id: vnet.id
    }
  }
}

// ---------- Storage account (private only) ----------

resource storage 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  name: storageName
  location: location
  tags: tags
  sku: {
    name: 'Standard_LRS'
  }
  kind: 'StorageV2'
  properties: {
    // No public data-plane path at all; the private endpoint is the only way in.
    publicNetworkAccess: 'Disabled'
    allowBlobPublicAccess: false
    supportsHttpsTrafficOnly: true
    minimumTlsVersion: 'TLS1_2'
    // Entra ID authorisation only by default (see parameter description).
    allowSharedKeyAccess: allowSharedKeyAccess
    // Defence in depth if public access is ever re-enabled.
    networkAcls: {
      defaultAction: 'Deny'
      bypass: 'None'
    }
    encryption: {
      services: {
        blob: {
          enabled: true
        }
        file: {
          enabled: true
        }
      }
      keySource: 'Microsoft.Storage'
    }
  }
}

resource blobService 'Microsoft.Storage/storageAccounts/blobServices@2023-05-01' = {
  parent: storage
  name: 'default'
}

resource labContainer 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' = {
  parent: blobService
  name: 'lab-data'
  properties: {
    publicAccess: 'None'
  }
}

// ---------- Key Vault (private only, RBAC authorisation) ----------

resource keyVault 'Microsoft.KeyVault/vaults@2023-07-01' = {
  name: keyVaultName
  location: location
  tags: tags
  properties: {
    tenantId: subscription().tenantId
    sku: {
      family: 'A'
      name: 'standard'
    }
    // Azure RBAC for data-plane access instead of vault access policies.
    enableRbacAuthorization: true
    enableSoftDelete: true
    softDeleteRetentionInDays: 7
    // Purge protection: a deleted vault/secret cannot be permanently purged
    // until the retention period passes. The vault name stays reserved while
    // soft-deleted, so re-deploying with the same name can fail until then.
    enablePurgeProtection: true
    publicNetworkAccess: 'Disabled'
    networkAcls: {
      defaultAction: 'Deny'
      bypass: 'None'
    }
  }
}

// ---------- Private endpoints + DNS zone groups ----------

resource storagePrivateEndpoint 'Microsoft.Network/privateEndpoints@2024-05-01' = {
  name: 'pe-${prefix}-storage-blob'
  location: location
  tags: tags
  properties: {
    subnet: {
      id: '${vnet.id}/subnets/snet-private-endpoints'
    }
    privateLinkServiceConnections: [
      {
        name: 'pe-${prefix}-storage-blob'
        properties: {
          privateLinkServiceId: storage.id
          groupIds: [
            'blob'
          ]
        }
      }
    ]
  }
}

resource storageDnsZoneGroup 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2024-05-01' = {
  parent: storagePrivateEndpoint
  name: 'default'
  properties: {
    privateDnsZoneConfigs: [
      {
        name: 'blob-config'
        properties: {
          privateDnsZoneId: blobDnsZone.id
        }
      }
    ]
  }
}

resource keyVaultPrivateEndpoint 'Microsoft.Network/privateEndpoints@2024-05-01' = {
  name: 'pe-${prefix}-keyvault'
  location: location
  tags: tags
  properties: {
    subnet: {
      id: '${vnet.id}/subnets/snet-private-endpoints'
    }
    privateLinkServiceConnections: [
      {
        name: 'pe-${prefix}-keyvault'
        properties: {
          privateLinkServiceId: keyVault.id
          groupIds: [
            'vault'
          ]
        }
      }
    ]
  }
}

resource keyVaultDnsZoneGroup 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2024-05-01' = {
  parent: keyVaultPrivateEndpoint
  name: 'default'
  properties: {
    privateDnsZoneConfigs: [
      {
        name: 'vault-config'
        properties: {
          privateDnsZoneId: vaultDnsZone.id
        }
      }
    ]
  }
}

// ---------- Optional test VM with managed identity ----------

resource vmNic 'Microsoft.Network/networkInterfaces@2024-05-01' = if (deployTestVm) {
  name: 'nic-${prefix}-testvm'
  location: location
  tags: tags
  properties: {
    ipConfigurations: [
      {
        name: 'ipconfig1'
        properties: {
          privateIPAllocationMethod: 'Dynamic'
          subnet: {
            id: '${vnet.id}/subnets/snet-workload'
          }
          // Deliberately no public IP: reach the VM through Bastion.
        }
      }
    ]
  }
}

resource testVm 'Microsoft.Compute/virtualMachines@2024-07-01' = if (deployTestVm) {
  name: 'vm-${prefix}-test'
  location: location
  tags: tags
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    hardwareProfile: {
      vmSize: vmSize
    }
    osProfile: {
      computerName: 'vm-${prefix}-test'
      adminUsername: adminUsername
      linuxConfiguration: {
        disablePasswordAuthentication: true
        ssh: {
          publicKeys: [
            {
              path: '/home/${adminUsername}/.ssh/authorized_keys'
              keyData: sshPublicKey
            }
          ]
        }
      }
    }
    storageProfile: {
      imageReference: {
        publisher: 'Canonical'
        offer: '0001-com-ubuntu-server-jammy'
        sku: '22_04-lts-gen2'
        version: 'latest'
      }
      osDisk: {
        createOption: 'FromImage'
        managedDisk: {
          storageAccountType: 'Standard_LRS'
        }
      }
    }
    networkProfile: {
      networkInterfaces: [
        {
          id: vmNic.id
        }
      ]
    }
  }
}

// Least-privilege data-plane roles for the VM identity, only when the VM exists.
resource keyVaultSecretsUserAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (deployTestVm) {
  name: guid(keyVault.id, testVm.id, keyVaultSecretsUserRoleId)
  scope: keyVault
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', keyVaultSecretsUserRoleId)
    principalId: testVm!.identity.principalId
    principalType: 'ServicePrincipal'
    description: 'Lab test VM may read Key Vault secrets over the private endpoint.'
  }
}

resource storageBlobDataReaderAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (deployTestVm) {
  name: guid(storage.id, testVm.id, storageBlobDataReaderRoleId)
  scope: storage
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', storageBlobDataReaderRoleId)
    principalId: testVm!.identity.principalId
    principalType: 'ServicePrincipal'
    description: 'Lab test VM may read blobs over the private endpoint (Entra ID auth, no account key).'
  }
}

// ---------- Optional Azure Bastion ----------

resource bastionPublicIp 'Microsoft.Network/publicIPAddresses@2024-05-01' = if (deployBastion) {
  name: 'pip-${prefix}-bastion'
  location: location
  tags: tags
  sku: {
    name: 'Standard'
  }
  properties: {
    publicIPAllocationMethod: 'Static'
  }
}

resource bastion 'Microsoft.Network/bastionHosts@2024-05-01' = if (deployBastion) {
  name: 'bas-${prefix}'
  location: location
  tags: tags
  sku: {
    name: 'Basic'
  }
  properties: {
    ipConfigurations: [
      {
        name: 'ipconfig1'
        properties: {
          subnet: {
            id: '${vnet.id}/subnets/AzureBastionSubnet'
          }
          publicIPAddress: {
            id: bastionPublicIp.id
          }
        }
      }
    ]
  }
}

// ---------- Outputs ----------

@description('Virtual network name.')
output vnetName string = vnet.name

@description('Storage account name.')
output storageAccountName string = storage.name

@description('Blob endpoint FQDN. From inside the VNet this resolves to the private endpoint IP; from the internet it resolves publicly but data-plane access is blocked.')
output storageBlobEndpoint string = storage.properties.primaryEndpoints.blob

@description('Key Vault name.')
output keyVaultName string = keyVault.name

@description('Key Vault URI. From inside the VNet this resolves to the private endpoint IP.')
output keyVaultUri string = keyVault.properties.vaultUri

@description('Private endpoint names.')
output privateEndpointNames array = [
  storagePrivateEndpoint.name
  keyVaultPrivateEndpoint.name
]

@description('Log Analytics workspace name.')
output logAnalyticsWorkspaceName string = logAnalytics.name

@description('Test VM name, or a note when the VM was not deployed.')
output testVmName string = deployTestVm ? testVm!.name : 'not deployed (deployTestVm=false)'

@description('Test VM managed identity principal ID, when deployed.')
output testVmPrincipalId string = deployTestVm ? testVm!.identity.principalId : 'not deployed (deployTestVm=false)'
