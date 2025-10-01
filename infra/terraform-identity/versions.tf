terraform {
  # Relaxed to support local Terraform 1.5.7. Consider upgrading to >=1.6 later for optional features.
  required_version = ">= 1.5.0"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = ">= 5.0"
    }
  }
}

provider "google" {
  project = var.project_id
}
