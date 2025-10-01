terraform {
  # Temporary: use local backend to proceed without GCS state bucket access.
  # Once IAM on the state bucket is granted, switch back to the GCS backend.
  backend "local" {}
}
