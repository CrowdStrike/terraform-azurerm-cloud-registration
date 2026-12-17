locals {
  should_deploy_scanning_environment = var.agentless_scanning_host_subscription_id == ""

  # For the host: use internal MG roles if host is in an MG, otherwise use external scanning_role_definition_ids
  effective_role_definition_ids = var.host_mg_id != null ? module.agentless_scanning_role_definitions_mg[var.host_mg_id].role_definition_ids : var.scanning_role_definition_ids

  # Custom subnet handling
  use_custom_subnets = length(var.agentless_scanning_custom_vnet_configuration) > 0 && var.agentless_scanning_host_subscription_id == ""
  custom_subnet_ids = local.use_custom_subnets ? toset(flatten([
    for region, config in var.agentless_scanning_custom_vnet_configuration : [
      config.scanners_subnet_id,
      config.clones_subnet_id,
    ]
  ])) : toset([])

  # The validation of var.input_dspm_access_scopes repeats this list: validations cannot read locals before Terraform 1.9
  dspm_resource_types = ["blob_storage", "table_storage", "azure_files", "virtual_machines", "azure_sql", "postgresql_flexible"]

  # Every scope is false when DSPM is disabled; omitted or null scopes default to true
  resolved_dspm_access_scopes = {
    for resource_type in local.dspm_resource_types :
    resource_type => var.input_enable_dspm && coalesce(lookup(var.input_dspm_access_scopes, resource_type, null), true)
  }

  # Single source of truth for all role action definitions
  role_actions = {
    base_subscription_access_actions = [
      "Microsoft.Authorization/roleAssignments/read",
      "Microsoft.Authorization/policyDefinitions/read",
      # Lets Azure register the resource provider when the first scanner resource of that type is created
      "Microsoft.Compute/register/action",
      "Microsoft.Network/register/action",
    ]
    dspm_storage_account_subscription_access_actions = [
      "Microsoft.Storage/storageAccounts/read",
      "Microsoft.Storage/storageAccounts/PrivateEndpointConnectionsApproval/action",
    ]
    virtual_machines_scanning_actions = [
      "Microsoft.Compute/disks/beginGetAccess/action",
      "Microsoft.Compute/disks/read",
      "Microsoft.Compute/virtualMachines/read",
      "Microsoft.Compute/virtualMachineScaleSets/read",
      "Microsoft.Compute/virtualMachineScaleSets/virtualMachines/read",
    ]
    host_rg_access_actions = [
      # Blob Storage
      "Microsoft.Network/privateEndpoints/read",
      "Microsoft.Network/privateEndpoints/write",
      "Microsoft.Network/privateEndpoints/delete",
      "Microsoft.Network/virtualNetworks/subnets/join/action",
      # Scanner VM
      "Microsoft.Network/networkSecurityGroups/read",
      "Microsoft.Network/networkSecurityGroups/write",
      "Microsoft.Network/networkSecurityGroups/delete",
      "Microsoft.Network/networkInterfaces/read",
      "Microsoft.Network/networkInterfaces/write",
      "Microsoft.Network/networkInterfaces/delete",
      "Microsoft.Network/networkInterfaces/join/action",
      "Microsoft.Compute/virtualMachines/read",
      "Microsoft.Compute/virtualMachines/write",
      "Microsoft.Compute/virtualMachines/delete",
      "Microsoft.Network/virtualNetworks/read",
      "Microsoft.ManagedIdentity/userAssignedIdentities/read",
      "Microsoft.ManagedIdentity/userAssignedIdentities/assign/action",
      "Microsoft.Resources/deployments/read",
      "Microsoft.Resources/deployments/write",
      "Microsoft.Resources/deployments/delete",
      "Microsoft.Resources/deployments/operationStatuses/read",
      "Microsoft.Resources/deploymentStacks/*",
      "Microsoft.Network/publicIPAddresses/delete",
      # Validation
      "Microsoft.Network/virtualNetworks/subnets/read",
      "Microsoft.Resources/deployments/whatIf/action",
      "Microsoft.Resources/deployments/validate/action",
      "Microsoft.Resources/deploymentScripts/read",
      "Microsoft.KeyVault/vaults/read",
      "Microsoft.Compute/virtualMachines/retrieveBootDiagnosticsData/action",
    ]
    virtual_machines_scanning_rg_actions = [
      "Microsoft.Compute/snapshots/read",
      "Microsoft.Compute/snapshots/write",
      "Microsoft.Compute/snapshots/delete",
      "Microsoft.Compute/disks/write",
      "Microsoft.Compute/disks/delete",
    ]
    target_rg_access_actions = []
    conditional_public_ip_actions = [
      "Microsoft.Network/publicIPAddresses/read",
      "Microsoft.Network/publicIPAddresses/write",
      "Microsoft.Network/publicIPAddresses/join/action",
    ]
    dspm_blob_storage_subscription_scanner_actions = [
      "Microsoft.Storage/storageAccounts/blobServices/containers/read",
    ]
    dspm_blob_storage_subscription_scanner_data_actions = [
      "Microsoft.Storage/storageAccounts/blobServices/containers/blobs/read",
    ]
    dspm_table_storage_subscription_scanner_actions = [
      "Microsoft.Storage/storageAccounts/tableServices/tables/read",
    ]
    dspm_table_storage_subscription_scanner_data_actions = [
      "Microsoft.Storage/storageAccounts/tableServices/tables/entities/read",
    ]
    dspm_azure_files_subscription_scanner_actions = [
      "Microsoft.Storage/storageAccounts/fileServices/shares/read",
    ]
    dspm_azure_files_subscription_scanner_data_actions = [
      "Microsoft.Storage/storageAccounts/fileServices/fileshares/files/read",
      "Microsoft.Storage/storageAccounts/fileServices/readFileBackupSemantics/action",
    ]
    custom_vnet_subnet_actions = [
      "Microsoft.Network/virtualNetworks/subnets/join/action",
      "Microsoft.Network/virtualNetworks/read",
      "Microsoft.Network/virtualNetworks/subnets/read",
    ]
    rg_scanner_actions = [
      "Microsoft.Compute/virtualMachines/attachDetachDataDisks/action",
      "Microsoft.Compute/disks/write",
    ]
    dspm_azure_sql_subscription_access_actions = [
      "Microsoft.Sql/servers/databases/write",
      # Lets Azure register the resource provider when the first database copy is deployed
      "Microsoft.Sql/register/action",
    ]
    dspm_azure_sql_host_rg_access_actions = [
      "Microsoft.Sql/servers/write",
      "Microsoft.Sql/servers/privateEndpointConnectionsApproval/action",
      "Microsoft.Sql/servers/delete",
      "Microsoft.Sql/servers/databases/delete",
    ]
    dspm_postgresql_flexible_subscription_access_actions = [
      "Microsoft.DBforPostgreSQL/flexibleServers/write",
      # Lets Azure register the resource provider when the first restored server is deployed
      "Microsoft.DBforPostgreSQL/register/action",
    ]
    dspm_postgresql_flexible_host_rg_access_actions = [
      "Microsoft.DBforPostgreSQL/flexibleServers/delete",
      "Microsoft.DBforPostgreSQL/flexibleServers/administrators/write",
      "Microsoft.DBforPostgreSQL/flexibleServers/privateEndpointConnectionsApproval/action",
    ]
  }
}

# MG-scoped role definitions (one per MG)
module "agentless_scanning_role_definitions_mg" {
  for_each = var.management_group_scopes
  source   = "./roles/definitions"

  scope_type                            = "mg"
  scope_id                              = each.value
  is_host                               = each.key == var.host_mg_id
  agentless_scanning_deploy_nat_gateway = var.agentless_scanning_deploy_nat_gateway
  dspm_access_scopes                    = local.resolved_dspm_access_scopes
  enable_dspm                           = var.input_enable_dspm
  enable_vulnerability_scanning         = var.input_enable_vulnerability_scanning
  use_custom_subnets                    = length(var.agentless_scanning_custom_vnet_configuration) > 0
  resource_prefix                       = var.resource_prefix
  resource_suffix                       = var.resource_suffix
  role_actions                          = local.role_actions
}

# Subscription-scoped role definitions (only when NOT using external MG roles)
module "agentless_scanning_role_definitions_sub" {
  count  = local.effective_role_definition_ids == null ? 1 : 0
  source = "./roles/definitions"

  scope_type                            = "subscription"
  scope_id                              = data.azurerm_client_config.current.subscription_id
  agentless_scanning_deploy_nat_gateway = var.agentless_scanning_deploy_nat_gateway
  dspm_access_scopes                    = local.resolved_dspm_access_scopes
  enable_dspm                           = var.input_enable_dspm
  enable_vulnerability_scanning         = var.input_enable_vulnerability_scanning
  use_custom_subnets                    = local.use_custom_subnets
  is_host                               = local.should_deploy_scanning_environment
  resource_prefix                       = var.resource_prefix
  resource_suffix                       = var.resource_suffix
  role_actions                          = local.role_actions
}

# Role assignments (always created)
module "agentless_scanning_role_assignments" {
  source = "./roles/assignments"

  role_definition_ids                     = local.effective_role_definition_ids != null ? local.effective_role_definition_ids : module.agentless_scanning_role_definitions_sub[0].role_definition_ids
  agentless_scanning_principal_id         = var.agentless_scanning_principal_id
  agentless_scanner_identity_principal_id = local.should_deploy_scanning_environment ? module.agentless_scanning_environment[0].scanner_identity_principal_id : var.agentless_scanner_identity_principal_id
  resource_group_name                     = var.deploy_resource_group ? module.crowdstrike_resource_group[0].resource_group_name : var.resource_group_name
  is_host                                 = local.should_deploy_scanning_environment
  enable_dspm                             = var.input_enable_dspm
  dspm_access_scopes                      = local.resolved_dspm_access_scopes
  custom_subnet_ids                       = local.custom_subnet_ids

  depends_on = [module.crowdstrike_resource_group, module.agentless_scanning_environment]
}

data "azurerm_client_config" "current" {}

module "crowdstrike_resource_group" {
  count  = var.deploy_resource_group ? 1 : 0
  source = "../resource-group"

  resource_prefix = var.resource_prefix
  resource_suffix = var.resource_suffix
  env             = var.env
}

module "agentless_scanning_environment" {
  count  = local.should_deploy_scanning_environment ? 1 : 0
  source = "./environment"

  resource_group_name                          = var.deploy_resource_group ? module.crowdstrike_resource_group[0].resource_group_name : var.resource_group_name
  falcon_client_id                             = var.falcon_client_id
  falcon_client_secret                         = var.falcon_client_secret
  agentless_scanning_deploy_nat_gateway        = var.agentless_scanning_deploy_nat_gateway
  agentless_scanning_locations                 = var.agentless_scanning_locations
  agentless_scanning_custom_vnet_configuration = var.agentless_scanning_custom_vnet_configuration
  key_vault_allowed_ip_rules                   = var.key_vault_allowed_ip_rules
  resource_prefix                              = var.resource_prefix
  resource_suffix                              = var.resource_suffix
  env                                          = var.env
  tags                                         = var.tags

  depends_on = [module.crowdstrike_resource_group]
}

module "agentless_scanning_parameters" {
  source = "./scanning-parameters"

  falcon_client_id                              = var.falcon_client_id
  enable_dspm                                   = var.input_enable_dspm
  resolved_dspm_access_scopes                   = local.resolved_dspm_access_scopes
  input_dspm_access_scopes                      = var.input_dspm_access_scopes
  enable_vulnerability_scanning                 = var.input_enable_vulnerability_scanning
  agentless_scanning_locations                  = var.agentless_scanning_locations
  agentless_scanning_locations_per_subscription = var.input_agentless_scanning_locations_per_subscription
  agentless_scanning_principal_id               = var.agentless_scanning_principal_id
  agentless_scanning_host_subscription_id       = var.agentless_scanning_host_subscription_id
  agentless_scanning_deploy_nat_gateway         = var.agentless_scanning_deploy_nat_gateway
  agentless_scanning_custom_vnet_configuration  = var.agentless_scanning_custom_vnet_configuration
  resource_prefix                               = var.resource_prefix
  resource_suffix                               = var.resource_suffix
  env                                           = var.env
  tags                                          = var.tags
}
