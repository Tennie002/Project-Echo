terraform {
  # Adjusted to allow local Terraform 1.5.7; can raise later
  required_version = ">= 1.5.0"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 5.0"
    }
    google-beta = {
      source  = "hashicorp/google-beta"
      version = "~> 5.0"
    }
  }
}
provider "google" {
  project               = var.project_id
  region                = var.region
  billing_project       = var.project_id
  user_project_override = true
}
provider "google-beta" {
  project               = var.project_id
  region                = var.region
  billing_project       = var.project_id
  user_project_override = true
}

# --- Networking (dedicated VPC because project has no default network) ---
resource "google_compute_network" "echonet" {
  name                    = "echonet-vpc"
  auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "echonet_primary" {
  name          = "echonet-subnet"
  ip_cidr_range = "10.10.0.0/20"
  region        = var.region
  network       = google_compute_network.echonet.id

  secondary_ip_range {
    range_name    = "pods"
    ip_cidr_range = "10.20.0.0/16"
  }
  secondary_ip_range {
    range_name    = "services"
    ip_cidr_range = "10.30.0.0/20"
  }
}
resource "google_container_cluster" "echonet" {
  name     = var.cluster_name
  location = var.region
  # For regional clusters, optionally constrain which zones host the nodes
  # to target GPU-capable zones only when needed.
  node_locations           = length(var.zones) > 0 ? var.zones : null
  remove_default_node_pool = true
  initial_node_count       = 1
  networking_mode          = "VPC_NATIVE"
  network                  = google_compute_network.echonet.id
  subnetwork               = google_compute_subnetwork.echonet_primary.name
  deletion_protection      = false

  ip_allocation_policy {
    cluster_secondary_range_name  = "pods"
    services_secondary_range_name = "services"
  }

  workload_identity_config {
    workload_pool = "${var.project_id}.svc.id.goog"
  }

  release_channel {
    channel = "REGULAR"
  }
}
resource "google_container_node_pool" "general" {
  name     = "general-pool"
  cluster  = google_container_cluster.echonet.name
  location = var.region

  node_config {
    machine_type = "e2-standard-4"
    # Use standard HDD to avoid SSD quota constraints and lower disk size for bootstrap
    disk_type    = "pd-standard"
    disk_size_gb = 50
    oauth_scopes = ["https://www.googleapis.com/auth/cloud-platform"]
    labels       = { role = "general" }
  }

  # For regional clusters, this is per-zone; keep minimal to fit quotas
  initial_node_count = var.general_min_nodes

  autoscaling {
    min_node_count = var.general_min_nodes
    max_node_count = var.general_max_nodes
  }
}
resource "google_container_node_pool" "gpu" {
  count    = var.enable_gpu ? 1 : 0
  name     = "gpu-pool"
  cluster  = google_container_cluster.echonet.name
  location = var.region
  # Limit GPU nodes to specific zones to match accelerator availability
  node_locations = length(var.gpu_node_locations) > 0 ? var.gpu_node_locations : (length(var.zones) > 0 ? var.zones : null)
  node_config {
    machine_type = var.gpu_machine_type
    guest_accelerator {
      type  = var.gpu_accelerator_type
      count = var.gpu_accelerator_count
    }
    labels = { role = "gpu" }
    taint {
      key    = "gpu"
      value  = "true"
      effect = "NO_SCHEDULE"
    }
    oauth_scopes = ["https://www.googleapis.com/auth/cloud-platform"]
    shielded_instance_config {
      enable_secure_boot = true
    }
  }
  initial_node_count = 0
  autoscaling {
    min_node_count = 0
    max_node_count = var.gpu_max_nodes
  }
}
resource "google_artifact_registry_repository" "echonet" {
  location      = var.region
  repository_id = var.artifact_repo_name
  description   = "EchoNet container images"
  format        = "DOCKER"
}

resource "google_storage_bucket" "model_stg" {
  name                        = replace(var.model_bucket_stg, "gs://", "")
  location                    = var.bucket_location != "" ? var.bucket_location : var.region
  force_destroy               = false
  uniform_bucket_level_access = true

  versioning {
    enabled = true
  }

  lifecycle_rule {
    action {
      type = "Delete"
    }
    condition {
      age = 120
    }
  }
  labels = {
    env = "staging"
    app = "echonet"
  }
}

resource "google_storage_bucket" "model_prod" {
  name                        = replace(var.model_bucket_prod, "gs://", "")
  location                    = var.bucket_location != "" ? var.bucket_location : var.region
  force_destroy               = false
  uniform_bucket_level_access = true

  versioning {
    enabled = true
  }

  lifecycle_rule {
    action {
      type = "Delete"
    }
    condition {
      age = 365
    }
  }
  labels = {
    env = "prod"
    app = "echonet"
  }
}

# Service accounts for workload identity
resource "google_service_account" "api" {
  account_id   = var.api_sa_id
  display_name = "API Workload"
}
resource "google_service_account" "engine" {
  account_id   = var.engine_sa_id
  display_name = "Engine Workload"
}
resource "google_service_account" "model" {
  account_id   = var.model_sa_id
  display_name = "Model Server Workload"
}

# Secret Manager secrets (placeholders)
resource "google_secret_manager_secret" "secrets" {
  for_each  = toset(var.secrets)
  secret_id = each.key
  replication {
    user_managed {
      replicas {
        location = var.region
      }
    }
  }
}

# Resolve project number for budget filter
data "google_project" "current" {
  project_id = var.project_id
}

# --- Cost controls: Budget & alerts ---
resource "google_monitoring_notification_channel" "budget_email" {
  for_each     = var.enable_budget && length(var.budget_email_recipients) > 0 ? toset(var.budget_email_recipients) : []
  display_name = "Budget Alert: ${each.value}"
  type         = "email"
  labels = {
    email_address = each.value
  }
}

resource "google_billing_budget" "monthly" {
  provider        = google-beta
  count           = var.enable_budget && var.billing_account_id != "" ? 1 : 0
  billing_account = var.billing_account_id
  display_name    = "Project Echo Monthly Budget"

  amount {
    specified_amount {
      currency_code = var.budget_currency_code
      units         = tostring(var.budget_amount)
    }
  }

  dynamic "threshold_rules" {
    for_each = var.budget_thresholds
    content {
      threshold_percent = threshold_rules.value
    }
  }

  # If you don't specify recipients, GCP will notify default Billing Admin recipients.
  # When budget_email_recipients is set, we'll deliver via Monitoring notification channels.
  all_updates_rule {
    monitoring_notification_channels = values(google_monitoring_notification_channel.budget_email)[*].name
    disable_default_iam_recipients   = false
  }

  budget_filter {
    credit_types_treatment = "INCLUDE_ALL_CREDITS"
    calendar_period        = "MONTH"
  }
}
