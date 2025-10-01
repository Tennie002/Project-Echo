variable "project_id" {
  description = "GCP project ID where resources will be created"
  default     = "tennie-projectecho-demo"
}

variable "region" {
  description = "Primary region for GKE cluster and Artifact Registry"
  default     = "australia-southeast2"
}

variable "zones" {
  type        = list(string)
  description = "Optional list of zones; if empty GKE uses regional defaults"
  default     = []
}
variable "gpu_node_locations" {
  type        = list(string)
  description = "Optional list of zones specifically for GPU node pool; falls back to zones"
  default     = []
}
variable "cluster_name" {
  default = "echonet-gke"
}
variable "model_buckets" {
  type    = list(string)
  default = []
}
variable "artifact_repo_name" {
  default = "echonet"
}
variable "model_bucket_stg" {}
variable "model_bucket_prod" {}
variable "bucket_location" {
  description = "Location/region for GCS buckets (can differ from GKE region to avoid migration)"
  type        = string
  default     = ""
}
variable "api_sa_id" {
  default = "api-sa"
}
variable "engine_sa_id" {
  default = "engine-sa"
}
variable "model_sa_id" {
  default = "model-sa"
}
variable "secrets" {
  type    = list(string)
  default = ["mongo-uri", "twilio-auth-token"]
}

# --- General pool autoscaling controls ---
variable "general_min_nodes" {
  description = "Minimum nodes for the general node pool"
  type        = number
  default     = 1
}

variable "general_max_nodes" {
  description = "Maximum nodes for the general node pool"
  type        = number
  default     = 1
}

# --- GPU related toggles (disabled by default to control cost) ---
variable "enable_gpu" {
  description = "Whether to create the GPU node pool (cost control)"
  type        = bool
  default     = false
}

variable "gpu_machine_type" {
  description = "Machine type for GPU nodes (ensure available in region)"
  default     = "g2-standard-4"
}

variable "gpu_accelerator_type" {
  description = "NVIDIA accelerator type (e.g. nvidia-l4, nvidia-tesla-t4)"
  default     = "nvidia-l4"
}

variable "gpu_accelerator_count" {
  description = "Number of GPUs per node"
  type        = number
  default     = 1
}

# --- Budget & alerts ---
variable "enable_budget" {
  description = "Whether to create a GCP billing budget"
  type        = bool
  default     = true
}

variable "billing_account_id" {
  description = "Billing account ID for budgets (format: ########-######-######)"
  type        = string
  default     = ""
}

variable "budget_amount" {
  description = "Monthly budget amount in USD"
  type        = number
  default     = 300
}

variable "budget_currency_code" {
  description = "Currency code for the budget (must match billing account, e.g., AUD, USD)"
  type        = string
  default     = "AUD"
}

variable "budget_email_recipients" {
  description = "List of email addresses to receive budget alerts via Cloud Monitoring notification channels"
  type        = list(string)
  default     = []
}

variable "budget_thresholds" {
  description = "Threshold rules (percentages 0-1) at which to notify"
  type        = list(number)
  default     = [0.5, 0.9, 1.0]
}

variable "gpu_max_nodes" {
  description = "Maximum number of GPU nodes to autoscale to"
  type        = number
  default     = 1
}
