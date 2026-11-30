locals {
  scope = var.scope_type == "mg" ? "/providers/Microsoft.Management/managementGroups/${var.scope_id}" : "/subscriptions/${var.scope_id}"

  include_storage_account_actions = var.dspm_access_scopes.blob_storage || var.dspm_access_scopes.table_storage || var.dspm_access_scopes.azure_files
  # VM disk scanning (DSPM or Vulnerability Scanning) needs the disk and snapshot actions
  include_vm_scan_actions = var.dspm_access_scopes.virtual_machines || var.enable_vulnerability_scanning

  subscription_access_actions = concat(
    var.role_actions.base_subscription_access_actions,
    local.include_storage_account_actions ? var.role_actions.dspm_storage_account_subscription_access_actions : [],
    var.dspm_access_scopes.azure_sql ? var.role_actions.dspm_azure_sql_subscription_access_actions : [],
    var.dspm_access_scopes.postgresql_flexible ? var.role_actions.dspm_postgresql_flexible_subscription_access_actions : [],
    local.include_vm_scan_actions ? var.role_actions.virtual_machines_scanning_actions : []
  )

  rg_access_actions = concat(
    var.role_actions.host_rg_access_actions,
    !var.agentless_scanning_deploy_nat_gateway ? var.role_actions.conditional_public_ip_actions : [],
    local.include_vm_scan_actions ? var.role_actions.virtual_machines_scanning_rg_actions : [],
    var.dspm_access_scopes.azure_sql ? var.role_actions.dspm_azure_sql_host_rg_access_actions : [],
    var.dspm_access_scopes.postgresql_flexible ? var.role_actions.dspm_postgresql_flexible_host_rg_access_actions : []
  )

  subscription_scanner_actions = concat(
    var.dspm_access_scopes.blob_storage ? var.role_actions.dspm_blob_storage_subscription_scanner_actions : [],
    var.dspm_access_scopes.table_storage ? var.role_actions.dspm_table_storage_subscription_scanner_actions : [],
    var.dspm_access_scopes.azure_files ? var.role_actions.dspm_azure_files_subscription_scanner_actions : []
  )

  subscription_scanner_data_actions = concat(
    var.dspm_access_scopes.blob_storage ? var.role_actions.dspm_blob_storage_subscription_scanner_data_actions : [],
    var.dspm_access_scopes.table_storage ? var.role_actions.dspm_table_storage_subscription_scanner_data_actions : [],
    var.dspm_access_scopes.azure_files ? var.role_actions.dspm_azure_files_subscription_scanner_data_actions : []
  )
}

resource "azurerm_role_definition" "subscription_access" {
  name        = "${var.resource_prefix}role-csscanning-access-${var.scope_id}${var.resource_suffix}"
  scope       = local.scope
  description = "CrowdStrike Agentless Scanning Subscription Access Role"

  permissions {
    actions     = local.subscription_access_actions
    not_actions = []
  }

  assignable_scopes = [local.scope]
}

resource "azurerm_role_definition" "rg_access" {
  count = var.is_host || var.scope_type == "mg" ? 1 : 0

  name        = "${var.resource_prefix}role-csscanning-rgaccess-${var.scope_id}${var.resource_suffix}"
  scope       = local.scope
  description = "CrowdStrike Scanning Resource Group Access Role"

  permissions {
    actions     = local.rg_access_actions
    not_actions = []
  }

  assignable_scopes = [local.scope]
}

resource "azurerm_role_definition" "rg_access_target" {
  count = (!var.is_host || var.scope_type == "mg") && length(var.role_actions.target_rg_access_actions) > 0 ? 1 : 0

  name        = "${var.resource_prefix}role-csscanning-rgaccess-target-${var.scope_id}${var.resource_suffix}"
  scope       = local.scope
  description = "CrowdStrike Scanning Target Resource Group Access Role"

  permissions {
    actions     = var.role_actions.target_rg_access_actions
    not_actions = []
  }

  assignable_scopes = [local.scope]
}

resource "azurerm_role_definition" "subscription_scanner" {
  count = var.enable_dspm ? 1 : 0

  name        = "${var.resource_prefix}role-csscanning-scanner-${var.scope_id}${var.resource_suffix}"
  scope       = local.scope
  description = "CrowdStrike Agentless Scanning Subscription Scanner Role"

  permissions {
    actions          = local.subscription_scanner_actions
    not_actions      = []
    data_actions     = local.subscription_scanner_data_actions
    not_data_actions = []
  }

  assignable_scopes = [local.scope]
}

resource "azurerm_role_definition" "custom_vnet_subnet" {
  count = var.use_custom_subnets ? 1 : 0

  name        = "${var.resource_prefix}role-csscanning-custom-vnet-${var.scope_id}${var.resource_suffix}"
  scope       = local.scope
  description = "CrowdStrike Scanning Custom VNet Subnet Role"

  permissions {
    actions     = var.role_actions.custom_vnet_subnet_actions
    not_actions = []
  }

  assignable_scopes = [local.scope]
}

resource "azurerm_role_definition" "rg_scanner" {
  count = var.is_host || var.scope_type == "mg" ? 1 : 0

  name        = "${var.resource_prefix}role-csscanning-rg-scanner-${var.scope_id}${var.resource_suffix}"
  scope       = local.scope
  description = "CrowdStrike Agentless Scanning Scanner Resource Group Role"

  permissions {
    actions     = var.role_actions.rg_scanner_actions
    not_actions = []
  }

  assignable_scopes = [local.scope]
}
