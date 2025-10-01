# Infrastructure Bootstrap (GCP - australia-southeast2)

This directory contains Terraform configuration for the EchoNet demo environment.

## Quick Start

Prerequisites:
- Project ID: `sit744-25t2-tennie-le-0e4d5a2`
- Billing linked, budget $100 with 50/75/90% alerts
- gcloud SDK >= 440
- Terraform >= 1.6

### 1. Environment Variables
```bash
export PROJECT_ID=sit744-25t2-tennie-le-0e4d5a2
export REGION=australia-southeast2
export STATE_BUCKET=echonet-tf-state-<unique>
```

### 2. Enable APIs
```bash
gcloud config set project $PROJECT_ID
gcloud services enable container.googleapis.com artifactregistry.googleapis.com secretmanager.googleapis.com iam.googleapis.com compute.googleapis.com monitoring.googleapis.com logging.googleapis.com serviceusage.googleapis.com
```

### 3. Remote State Bucket
```bash
gsutil mb -l $REGION gs://$STATE_BUCKET
gsutil versioning set on gs://$STATE_BUCKET
```

### 4. Terraform Init
```bash
cd infra/terraform
terraform init -backend-config="bucket=$STATE_BUCKET" -backend-config="prefix=infra/root"
```

### 5. Plan / Apply (CPU Only First)
```bash
terraform plan -var="project_id=$PROJECT_ID" \
  -var="model_bucket_stg=gs://$PROJECT_ID-model-stg" \
  -var="model_bucket_prod=gs://$PROJECT_ID-model-prod" \
  -out tfplan
terraform apply tfplan
```

### 6. Get Cluster Credentials
```bash
gcloud container clusters get-credentials echonet-gke --region $REGION --project $PROJECT_ID
kubectl get nodes
```

### 7. Enable GPU Later
When ready, re-run with `-var="enable_gpu=true"` after confirming GPU quota:
```bash
gcloud compute accelerator-types list --zones=${REGION}-a | grep -i nvidia || echo "No GPUs in region"
terraform apply -var="project_id=$PROJECT_ID" -var="enable_gpu=true"
```
If region lacks GPUs, either request quota or temporarily switch `region` variable before apply (cluster recreation required).

## Variables Overview
- `enable_gpu` (bool): default false. Set true to create GPU node pool.
- `gpu_machine_type`: g2-standard-4 by default.
- `gpu_accelerator_type`: nvidia-l4 (change if different GPU family available).

## Cost Control Tips
- Keep `enable_gpu=false` except during active GPU testing.
- Scale workloads down when idle.
- Use `kubectl top pods/nodes` to monitor resource waste.

## Next Steps After Cluster
1. Push container images to Artifact Registry.
2. Deploy Helm chart to a staging namespace.
3. Add GitHub Actions OIDC & automated build/deploy.
4. Add Prometheus / alerting.

---
Generated scaffold; refine as infrastructure evolves.
