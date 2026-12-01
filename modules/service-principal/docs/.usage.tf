terraform {
  required_version = ">= 1.9.0"
  required_providers {
    azuread = {
      source  = "hashicorp/azuread"
      version = ">= 3.0.0"
    }
  }
}

provider "azuread" {}

# Create service principal
module "service_principal" {
  source = "CrowdStrike/cloud-registration/azurerm//modules/service-principal"

  # Client ID of CrowdStrike's multi-tenant app
  azure_client_id = "0805b105-a007-49b3-b575-14eed38fc1d0"

  # Customize Microsoft Graph app roles
  microsoft_graph_permission_ids = [
    "9a5d68dd-52b0-4cc2-bd40-abcf44ac3a30", # Application.Read.All (Role)
    "98830695-27a2-44f7-8c18-0c3ebc9698f6", # GroupMember.Read.All (Role)
    "246dd0d5-5bd0-4def-940b-0421030a5b68", # Policy.Read.All (Role)
    "230c1aed-a721-4c5d-9cb4-a90514e508ef", # Reports.Read.All (Role)
    "483bed4a-2ad3-4361-a73b-c83ccdbdc53c", # RoleManagement.Read.Directory (Role)
    "df021288-bdef-4463-88db-98f22de89214", # User.Read.All (Role)
    "dbb9058a-0e50-45d7-ae91-66909b5d4664", # Domain.Read.All (Role)
    "b0afded3-3588-46d8-8b3d-9842eff778da", # AuditLog.Read.All (Role)
    "7438b122-aefc-4978-80ed-43db9fcc7715", # Device.Read.All (Role)
    "81b4724a-58aa-41c1-8a55-84ef97466587"  # DelegatedPermissionGrant.Read.All (Role)
  ]
}
