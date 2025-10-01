# Standalone identity root to unblock WIF apply while remote state bucket access is pending.
# After successful apply, you can migrate these resources back into main terraform state via import.

resource "google_project_service" "iam" {
  project = var.project_id
  service = "iam.googleapis.com"
}
resource "google_project_service" "iamcredentials" {
  project    = var.project_id
  service    = "iamcredentials.googleapis.com"
  depends_on = [google_project_service.iam]
}
resource "google_project_service" "sts" {
  project    = var.project_id
  service    = "sts.googleapis.com"
  depends_on = [google_project_service.iam]
}

resource "google_iam_workload_identity_pool" "github" {
  project                   = var.project_id
  workload_identity_pool_id = "github-pool"
  display_name              = "GitHub Actions Pool"
  description               = "OIDC pool for GitHub Actions"
  disabled                  = false
  depends_on                = [google_project_service.sts]
}

resource "google_iam_workload_identity_pool_provider" "github" {
  project                            = var.project_id
  workload_identity_pool_id          = google_iam_workload_identity_pool.github.workload_identity_pool_id
  workload_identity_pool_provider_id = "github-actions"
  display_name                       = "GitHub OIDC Provider"
  description                        = "OIDC provider for GitHub Actions"
  attribute_mapping = {
    "google.subject"       = "assertion.sub"
    "attribute.repository" = "assertion.repository"
    "attribute.ref"        = "assertion.ref"
  }
  # Tightened: only allow tokens from this repo on main branch.
  # GitHub OIDC expression language does not support startswith(); enforce exact main branch ref.
  attribute_condition = "assertion.repository == \"Tennie002/Project-Echo\" && assertion.ref == \"refs/heads/main\""
  oidc {
    issuer_uri = "https://token.actions.githubusercontent.com"
  }
  depends_on = [google_iam_workload_identity_pool.github]
}

resource "google_service_account" "gha_deployer" {
  project      = var.project_id
  account_id   = "gha-deployer"
  display_name = "GitHub Actions Deployer"
}

locals {
  gha_roles = [
    "roles/artifactregistry.writer",
    "roles/container.developer",
    "roles/secretmanager.secretAccessor"
  ]
}

resource "google_project_iam_member" "gha_role_bindings" {
  for_each = toset(local.gha_roles)
  project  = var.project_id
  role     = each.value
  member   = "serviceAccount:${google_service_account.gha_deployer.email}"
}

data "google_project" "current" {
  project_id = var.project_id
}

resource "google_service_account_iam_member" "gha_wif_binding" {
  service_account_id = google_service_account.gha_deployer.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/projects/${data.google_project.current.number}/locations/global/workloadIdentityPools/${google_iam_workload_identity_pool.github.workload_identity_pool_id}/attribute.repository/Tennie002/Project-Echo"
}

output "gha_service_account_email" {
  description = "Service account email for GitHub Actions to impersonate"
  value       = google_service_account.gha_deployer.email
}

output "wif_provider_resource" {
  description = "Fully qualified Workload Identity Provider resource string"
  value       = "projects/${data.google_project.current.number}/locations/global/workloadIdentityPools/${google_iam_workload_identity_pool.github.workload_identity_pool_id}/providers/${google_iam_workload_identity_pool_provider.github.workload_identity_pool_provider_id}"
}
