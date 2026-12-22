locals {
  activity_log_diagnostic_settings_default_name = "${var.resource_prefix}diag-cslogact${local.env}${var.resource_suffix}"
  entra_id_log_diagnostic_settings_default_name = "${var.resource_prefix}diag-cslogentid${local.env}${var.resource_suffix}"
  subscription_scopes                           = [for id in var.subscription_ids : "/subscriptions/${id}"]
  should_deploy_eventhub_for_activity_log       = var.activity_log_settings.enabled && !var.activity_log_settings.existing_eventhub.use
  should_deploy_eventhub_for_entra_id_log       = var.entra_id_log_settings.enabled && !var.entra_id_log_settings.existing_eventhub.use
  should_deploy_eventhub_namespace              = local.should_deploy_eventhub_for_activity_log || local.should_deploy_eventhub_for_entra_id_log
  env                                           = var.env == "" ? "" : "-${var.env}"

  # Full set of Entra ID diagnostic log categories CrowdStrike ingests.
  # Kept as a list so gov-incompatible entries can be filtered below.
  entra_id_log_categories_all = [
    "AuditLogs",
    "SignInLogs",
    "NonInteractiveUserSignInLogs",
    "ServicePrincipalSignInLogs",
    "ManagedIdentitySignInLogs",
    "ADFSSignInLogs",
    "MicrosoftGraphActivityLogs",
    "ProvisioningLogs",
    "UserRiskEvents",
    "RiskyUsers",
    "RiskyServicePrincipals",
    "ServicePrincipalRiskEvents",
    "NetworkAccessTrafficLogs",
  ]

  # Categories tied to Microsoft Entra Internet Access / Private Access (Global Secure Access),
  # which is not available in Azure Government. Azure rejects the whole diagnostic setting
  # if any of these are included in a Gov deployment.
  entra_id_log_categories_gov_unsupported = [
    "NetworkAccessTrafficLogs",
  ]

  entra_id_log_categories = var.account_type == "gov" ? [
    for c in local.entra_id_log_categories_all :
    c if !contains(local.entra_id_log_categories_gov_unsupported, c)
  ] : local.entra_id_log_categories_all
}

data "azurerm_client_config" "this" {}

data "azurerm_resource_group" "this" {
  name = var.resource_group_name
}

resource "random_string" "eventhub_namespace" {
  count = local.should_deploy_eventhub_namespace ? 1 : 0

  length = 13
  keepers = {
    tenant_id           = data.azurerm_client_config.this.tenant_id
    subscription_id     = data.azurerm_client_config.this.subscription_id
    resource_group_name = data.azurerm_resource_group.this.name
    env                 = var.env
    location            = var.location
  }
  special = false
}

# tflint-ignore: azurerm_resources_missing_prevent_destroy
resource "azurerm_eventhub_namespace" "this" {
  count = local.should_deploy_eventhub_namespace ? 1 : 0

  name                          = "${var.resource_prefix}evhns-cslog-${random_string.eventhub_namespace[0].id}${var.resource_suffix}"
  location                      = data.azurerm_resource_group.this.location
  resource_group_name           = data.azurerm_resource_group.this.name
  sku                           = "Standard"
  capacity                      = 2
  auto_inflate_enabled          = true
  local_authentication_enabled  = true
  maximum_throughput_units      = 10
  minimum_tls_version           = "1.2"
  public_network_access_enabled = true
  network_rulesets {
    default_action                 = "Deny"
    public_network_access_enabled  = true
    trusted_service_access_enabled = true
    ip_rule = [for ip in var.falcon_ip_addresses : {
      ip_mask = ip
      action  = "Allow"
    }]
  }
  tags = var.tags
}

# tflint-ignore: azurerm_resources_missing_prevent_destroy
resource "azurerm_eventhub" "activity_log" {
  count             = local.should_deploy_eventhub_for_activity_log ? 1 : 0
  name              = "${var.resource_prefix}evh-cslogact${local.env}-${var.location}${var.resource_suffix}"
  namespace_id      = azurerm_eventhub_namespace.this[0].id
  partition_count   = 16
  message_retention = 1
}

# tflint-ignore: azurerm_resources_missing_prevent_destroy
resource "azurerm_eventhub" "entra_id_log" {
  count             = local.should_deploy_eventhub_for_entra_id_log ? 1 : 0
  name              = "${var.resource_prefix}evh-cslogentid${local.env}-${var.location}${var.resource_suffix}"
  namespace_id      = azurerm_eventhub_namespace.this[0].id
  partition_count   = 16
  message_retention = 1
}

resource "azurerm_eventhub_namespace_authorization_rule" "this" {
  count = local.should_deploy_eventhub_namespace ? 1 : 0

  name                = "${var.resource_prefix}rule-cslogevhns${local.env}-${var.location}${var.resource_suffix}"
  namespace_name      = azurerm_eventhub_namespace.this[0].name
  resource_group_name = data.azurerm_resource_group.this.name

  listen = false
  send   = true
  manage = false
}

resource "azurerm_eventhub_consumer_group" "activity_log" {
  count               = local.should_deploy_eventhub_for_activity_log ? 1 : 0
  name                = "crowdstrike"
  namespace_name      = azurerm_eventhub_namespace.this[0].name
  eventhub_name       = azurerm_eventhub.activity_log[0].name
  resource_group_name = data.azurerm_resource_group.this.name
}

resource "azurerm_eventhub_consumer_group" "entra_id_log" {
  count               = local.should_deploy_eventhub_for_entra_id_log ? 1 : 0
  name                = "crowdstrike"
  namespace_name      = azurerm_eventhub_namespace.this[0].name
  eventhub_name       = azurerm_eventhub.entra_id_log[0].name
  resource_group_name = data.azurerm_resource_group.this.name
}

locals {
  activity_log_eventhub_id                  = var.activity_log_settings.enabled ? (local.should_deploy_eventhub_for_activity_log ? azurerm_eventhub.activity_log[0].id : var.activity_log_settings.existing_eventhub.eventhub_resource_id) : ""
  activity_log_eventhub_consumer_group_name = var.activity_log_settings.enabled ? (local.should_deploy_eventhub_for_activity_log ? azurerm_eventhub_consumer_group.activity_log[0].name : var.activity_log_settings.existing_eventhub.eventhub_consumer_group_name) : ""
  entra_id_log_eventhub_id                  = var.entra_id_log_settings.enabled ? (local.should_deploy_eventhub_for_entra_id_log ? azurerm_eventhub.entra_id_log[0].id : var.entra_id_log_settings.existing_eventhub.eventhub_resource_id) : ""
  entra_id_log_eventhub_consumer_group_name = var.entra_id_log_settings.enabled ? (local.should_deploy_eventhub_for_entra_id_log ? azurerm_eventhub_consumer_group.entra_id_log[0].name : var.entra_id_log_settings.existing_eventhub.eventhub_consumer_group_name) : ""

  # Existing (customer-provided) Event Hubs, keyed by lowercased resource ID so that both log types pointing at
  # the same Event Hub produce a single set of role assignments.
  existing_eventhub_ids_by_key = {
    for id in compact([
      var.activity_log_settings.enabled && !local.should_deploy_eventhub_for_activity_log ? var.activity_log_settings.existing_eventhub.eventhub_resource_id : "",
      var.entra_id_log_settings.enabled && !local.should_deploy_eventhub_for_entra_id_log ? var.entra_id_log_settings.existing_eventhub.eventhub_resource_id : "",
    ]) : lower(id) => id...
  }
  existing_eventhub_role_assignments = merge([
    for key, ids in local.existing_eventhub_ids_by_key : {
      for role in [
        "Reader",                        # health checks read the Event Hub and its consumer group via ARM
        "Azure Event Hubs Data Receiver" # receive events over AMQP
      ] : "${role}|${key}" => { scope = ids[0], role = role }
    }
  ]...)
  cs_resource_group_id = "/subscriptions/${var.cs_infra_subscription_id}/resourceGroups/${var.resource_group_name}"
}

# Azure Event Hubs Data Receiver on the CrowdStrike resource group that holds the Event Hubs created by this module
resource "azurerm_role_assignment" "activity_log_event_hub_data_receiver" {
  count                            = local.should_deploy_eventhub_for_activity_log ? 1 : 0
  scope                            = local.cs_resource_group_id
  role_definition_name             = "Azure Event Hubs Data Receiver"
  principal_id                     = var.app_service_principal_id
  skip_service_principal_aad_check = false

  depends_on = [data.azurerm_resource_group.this]
}

# Only needed when the activity log Event Hub is not created by this module; otherwise the assignment above covers it
resource "azurerm_role_assignment" "entra_id_eventhub_data_receiver" {
  count                            = local.should_deploy_eventhub_for_entra_id_log && !local.should_deploy_eventhub_for_activity_log ? 1 : 0
  scope                            = local.cs_resource_group_id
  role_definition_name             = "Azure Event Hubs Data Receiver"
  principal_id                     = var.app_service_principal_id
  skip_service_principal_aad_check = false

  depends_on = [data.azurerm_resource_group.this]
}

# Existing Event Hubs may be outside the registration scope, so grant Reader (for health checks) and
# Data Receiver on each Event Hub itself rather than on its resource group.
resource "azurerm_role_assignment" "existing_eventhub" {
  for_each = local.existing_eventhub_role_assignments

  scope                            = each.value.scope
  role_definition_name             = each.value.role
  principal_id                     = var.app_service_principal_id
  skip_service_principal_aad_check = false
}
