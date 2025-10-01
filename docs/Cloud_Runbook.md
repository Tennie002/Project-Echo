# Project Echo – Cloud Runbook (GCP + GKE + GPUs)

This runbook documents what’s deployed, how it maps to your original goal (move Docker workloads to your own cloud with GPUs), and gives copy‑paste commands you can run in Google Cloud Shell to prove it end‑to‑end.

## 1) Project and environment
- GCP Project: tennie-projectecho-demo
- Region: australia-southeast1 (GPU‑capable)
- Cluster: echonet-gke (regional)
- Namespace: echonet-staging
- Cost budget: AUD 300/month (see `infra/terraform/README_budget.md`)
- CI/CD: GitHub Actions via Workload Identity Federation (OIDC)

## 2) Architecture overview
- GKE (regional, VPC‑native)
- Node pools
  - General pool: e2-standard-4
  - GPU pool: n1-standard-4 + 1x NVIDIA Tesla P4 (autoscaling min=0/max=1)
- Supporting services
  - Artifact Registry (container images)
  - GCS buckets
  - Secret Manager
  - Budget + alerts

## 3) What’s deployed (evidence)
- Application deployed via Helm to namespace `echonet-staging`
- Health endpoint and metrics exposed in the cluster
- GPU readiness proven with a smoke Job that runs `nvidia-smi`
- Public demo reachable via a temporary LoadBalancer Service

## 4) Cloud Shell – quick start env
Use these variables to keep commands concise.

```bash
export PROJECT_ID=tennie-projectecho-demo
export REGION=australia-southeast1
export CLUSTER=echonet-gke
export NS=echonet-staging
```

Optionally verify gcloud is pointed at the right project:
```bash
gcloud config set project "$PROJECT_ID"
```

## 5) Connect and inspect the cluster
```bash
gcloud container clusters get-credentials "$CLUSTER" --region "$REGION" --project "$PROJECT_ID"
kubectl get nodes -o wide
kubectl -n "$NS" get deploy,svc,ingress,pods
```

## 6) Public demo endpoint (health)
If already created, you’ll see `api-public` with an external IP. Otherwise, create it now.

Create or update a public Service (LoadBalancer):
```bash
cat > /tmp/echonet-api-lb.yaml <<'YAML'
apiVersion: v1
kind: Service
metadata:
  name: api-public
  namespace: echonet-staging
  annotations:
    cloud.google.com/l4-rbs: "enabled"
    cloud.google.com/neg: "{\"exposed_ports\":{\"80\":{}}}"
spec:
  type: LoadBalancer
  selector:
    app: api
  ports:
    - name: http
      port: 80
      targetPort: 8000
YAML

kubectl apply -f /tmp/echonet-api-lb.yaml
kubectl -n "$NS" get svc api-public -w
```

Health check:
```bash
EXTERNAL_IP=$(kubectl -n "$NS" get svc api-public -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
curl -sS "http://${EXTERNAL_IP}/health"
```

## 7) GPU smoke test (on‑demand)
Spin up one GPU node, run `nvidia-smi`, then scale back to zero to control cost.

```bash
# Scale GPU pool to 1
gcloud container clusters resize "$CLUSTER" --region "$REGION" --node-pool gpu-pool --num-nodes 1 --quiet

# Confirm a GPU node is present
kubectl get nodes -L cloud.google.com/gke-accelerator

# Run the GPU smoke job
cat > /tmp/gpu-smoke-job.yaml <<'YAML'
apiVersion: batch/v1
kind: Job
metadata:
  name: gpu-smoke-test
  namespace: kube-system
spec:
  template:
    metadata:
      labels:
        app: gpu-smoke-test
    spec:
      restartPolicy: Never
      tolerations:
        - key: "nvidia.com/gpu"
          operator: "Exists"
          effect: "NoSchedule"
        - key: "cloud.google.com/gke-accelerator"
          operator: "Exists"
          effect: "NoSchedule"
      containers:
        - name: nvidia-smi
          image: nvidia/cuda:12.2.0-base-ubuntu22.04
          command: ["bash","-lc","nvidia-smi && echo OK"]
          resources:
            limits:
              nvidia.com/gpu: 1
YAML

kubectl apply -f /tmp/gpu-smoke-job.yaml
kubectl -n kube-system wait --for=condition=complete --timeout=300s job/gpu-smoke-test
kubectl -n kube-system logs job/gpu-smoke-test | sed -n '1,60p'

# Teardown and scale down
kubectl -n kube-system delete job gpu-smoke-test --ignore-not-found
gcloud container clusters resize "$CLUSTER" --region "$REGION" --node-pool gpu-pool --num-nodes 0 --quiet
```

## 8) CI/CD (WIF) quick checks
```bash
# Workload Identity Federation resources
gcloud iam workload-identity-pools list --location=global --project "$PROJECT_ID"
gcloud iam workload-identity-pools providers list \
  --location=global --workload-identity-pool=github-pool --project "$PROJECT_ID"

# Show recent image(s) in Artifact Registry (adjust repo name if needed)
# gcloud artifacts repositories list --project "$PROJECT_ID" --location="$REGION"
```

## 9) Quotas and budget checks
```bash
# CPU/GPU global quotas
gcloud compute project-info describe --project "$PROJECT_ID" \
  --format="table(quotas.metric,quotas.limit,quotas.usage)" | egrep 'GPUS_ALL_REGIONS|CPUS_ALL_REGIONS'

# Budget is managed via Terraform; see:
# infra/terraform/README_budget.md
```

## 10) Cleanup and cost control
- Keep GPU node pool at min=0 except when running jobs.
- Remove the public Service when not demoing:
```bash
kubectl -n "$NS" delete svc api-public --ignore-not-found
```
- Use budgets and Monitoring alerts as configured in Terraform.

## 11) Troubleshooting quick tips
- Pod Pending with `Insufficient nvidia.com/gpu` → scale up gpu-pool.
- ScaleUpFailed with quota errors → check `GPUS_ALL_REGIONS` or `CPUS_ALL_REGIONS` and request increases if needed.
- Driver issues → ensure NVIDIA device plugin and driver installer DaemonSet are applied; recreate the GPU node.

---
References:
- Budget doc: `infra/terraform/README_budget.md`
- Namespace and selector for API: `echonet-staging`, label `app: api`.
