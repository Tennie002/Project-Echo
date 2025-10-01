Cloud deploy checklist (Project Echo)

Infra (Terraform)
- Set vars in infra/terraform/terraform.tfvars (project_id, region=australia-southeast1, zones [a, c])
- Optional: set bucket_location (we keep buckets in australia-southeast2)
- Cost guardrails: general_max_nodes=1; enable_budget=true; budget_amount=300; budget_currency_code=AUD
- Optional: budget_email_recipients=["you@example.com"] to get email alerts via Monitoring channels
- GPU disabled by default (enable_gpu=false); gpu_max_nodes=1 when enabled
- Apply: terraform init; terraform apply

CI/CD & Images
- Ensure Artifact Registry exists (terraform creates it) and CI pushes linux/amd64 image
- Helm release uses image registry australia-southeast1-docker.pkg.dev/<project>/<repo>

Cluster access & deploy
- gcloud container clusters get-credentials echonet-gke --region australia-southeast1 --project <project>
- helm upgrade --install echonet deploy/helm/echonet -n echonet-staging --create-namespace
- Verify rollout: kubectl -n echonet-staging get deploy

Health & metrics
- Port-forward service to validate /health and /metrics endpoints
- Confirm Prometheus-style metrics are exposed

GPU (optional)
- enable_gpu=true and terraform apply (requires billing tier that allows GPUs)
- Install NVIDIA components:
	- Device plugin: https://raw.githubusercontent.com/NVIDIA/k8s-device-plugin/v0.16.2/deployments/static/nvidia-device-plugin.yml
	- COS drivers: infra/k8s/gpu/nvidia-driver-installer-cos.yaml
- Smoke test: apply infra/k8s/gpu/gpu-smoke-job.yaml then check nvidia-smi logs
- Note: Free-tier billing blocks non-TPU accelerators; upgrade billing first if scale-up fails

Budget & alerts
- terraform variables: budget_amount=300, budget_thresholds=[0.5,0.9,1.0], budget_currency_code=AUD
- If budget_email_recipients is empty, default Billing Admins receive emails
- Optionally add recipients via terraform and re-apply
