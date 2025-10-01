# Project Echo — Cloud Deployment Presentation

Date: 28 Sep 2025

## Objectives
- Migrate Docker workloads to own GCP project with Terraform-managed infra
- CI/CD via GitHub OIDC (Workload Identity Federation)
- Observability and cost guardrails (budget, GPU autoscaling)
- GPU readiness proven on GKE
- Provide a repeatable, public demo and evidence

## Architecture Overview
- GCP Project: tennie-projectecho-demo
- Region: australia-southeast1 (regional GKE cluster)
- Core services:
  - GKE: `echonet-gke`
    - General node pool for app workloads
    - GPU node pool (NVIDIA Tesla P4) with autoscaling min=0/max=1
  - Artifact Registry: container images
  - GCS: artifacts/state as needed
  - Secret Manager: app/infra secrets
  - Budget: alerts for monthly spend
  - Workload Identity Federation: GitHub → GCP OIDC

Optional diagrams:
- Design/DataflowOverview.jpg
- Design/ProductConceptDesign.jpg

## CI/CD (OIDC) Highlights
- Workload Identity Pool + Provider for GitHub
- Federated service account allows CI to deploy to GKE without long‑lived keys
- Validate with:

```
# Lists providers under the pool
gcloud iam workload-identity-pools providers list \
  --location=global \
  --workload-identity-pool=github-pool \
  --project=tennie-projectecho-demo
```

## Cost Controls
- Budget configured (e.g., AUD 300) with email alerts
- GPU pool autoscaling min=0 to avoid idle costs
- Optional: preemptible GPUs for batch workloads

## Observability
- /health and /metrics endpoints exposed internally; /health can be made public for demo via LoadBalancer Service
- Can integrate Cloud Monitoring/Logging via GKE defaults

## GPU Readiness
- NVIDIA k8s-device-plugin deployed in kube-system
- COS GPU driver installer DaemonSet
- GPU smoke test Job runs `nvidia-smi` on GPU node

## Live Demo (Cloud Shell friendly)
This demo avoids writing to disk by routing configs to /tmp and piping YAML to kubectl.

```
# Required variables
export PROJECT_ID=tennie-projectecho-demo
export REGION=australia-southeast1
export CLUSTER=echonet-gke
export NAMESPACE=echonet-staging
export LB_SVC_NAME=api-public

# Route configs to tmpfs (prevents disk-full issues)
export CLOUDSDK_CONFIG=/tmp/gcloud
export KUBECONFIG=/tmp/kubeconfig
mkdir -p "$CLOUDSDK_CONFIG" "$(dirname "$KUBECONFIG")"

echo "==> Auth & kubeconfig"
gcloud config set core/project "$PROJECT_ID"
gcloud container clusters get-credentials "$CLUSTER" --region "$REGION" --project "$PROJECT_ID"

# Ensure namespace exists
kubectl get ns "$NAMESPACE" >/dev/null 2>&1 || kubectl create ns "$NAMESPACE"

echo "==> Public Service (LoadBalancer)"
cat <<'EOF' | kubectl -n "$NAMESPACE" apply -f -
apiVersion: v1
kind: Service
metadata:
  name: api-public
spec:
  type: LoadBalancer
  selector:
    app: api
  ports:
  - name: http
    port: 80
    targetPort: 8080
EOF

echo "==> Wait for external IP"
for i in {1..60}; do
  EXTERNAL_IP=$(kubectl -n "$NAMESPACE" get svc "$LB_SVC_NAME" -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null)
  [ -n "$EXTERNAL_IP" ] && break || sleep 5
done
[ -z "$EXTERNAL_IP" ] && echo "No external IP yet" && kubectl -n "$NAMESPACE" describe svc "$LB_SVC_NAME" && exit 1

echo "URL: http://${EXTERNAL_IP}/health"
curl -sS "http://${EXTERNAL_IP}/health" || true

# NVIDIA components (idempotent)
kubectl -n kube-system get ds nvidia-device-plugin-daemonset >/dev/null 2>&1 || \
  kubectl -n kube-system apply -f https://raw.githubusercontent.com/NVIDIA/k8s-device-plugin/v0.14.5/nvidia-device-plugin.yml

# GPU smoke Job
kubectl -n "$NAMESPACE" delete job gpu-smoke-test --ignore-not-found
cat <<'EOF' | kubectl -n "$NAMESPACE" apply -f -
apiVersion: batch/v1
kind: Job
metadata:
  name: gpu-smoke-test
spec:
  backoffLimit: 0
  template:
    spec:
      restartPolicy: Never
      tolerations:
      - key: nvidia.com/gpu
        operator: Exists
        effect: NoSchedule
      nodeSelector:
        cloud.google.com/gke-accelerator: nvidia-tesla-p4
      containers:
      - name: nvidia-smi
        image: nvidia/cuda:12.2.0-base-ubuntu22.04
        resources:
          limits:
            nvidia.com/gpu: "1"
        command: ["bash","-lc","nvidia-smi || (echo 'nvidia-smi failed' && exit 1)"]
EOF

kubectl -n "$NAMESPACE" wait --for=condition=complete job/gpu-smoke-test --timeout=900s || true
POD=$(kubectl -n "$NAMESPACE" get pods -l job-name=gpu-smoke-test -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)
[ -n "$POD" ] && kubectl -n "$NAMESPACE" logs "$POD" || kubectl -n "$NAMESPACE" describe job gpu-smoke-test

# Optional: scale GPU pool back to min=0 after test
# gcloud container node-pools update gpu-pool \
#   --cluster "$CLUSTER" --region "$REGION" \
#   --enable-autoscaling --min-nodes 0 --max-nodes 1
```

## Evidence (what to show)
- Public endpoint: curl to `/health` returns OK
- GPU job logs: `nvidia-smi` output showing Tesla P4 and CUDA version
- Nodes with accelerator label:

```
kubectl get nodes -L cloud.google.com/gke-accelerator -o wide
```

- Quota availability (CPU and GPU):

```
gcloud compute project-info describe --project "$PROJECT_ID" \
  --format="table(quotas.metric, quotas.limit, quotas.usage)" | egrep 'GPUS_ALL_REGIONS|CPUS_ALL_REGIONS'
```

- WIF provider listing:

```
gcloud iam workload-identity-pools providers list \
  --location=global --workload-identity-pool=github-pool \
  --project "$PROJECT_ID"
```

Tip: Use `scripts/collect_cloud_evidence.sh` to snapshot these into `docs/evidence/`.

## Teardown (cost hygiene)
- Delete public LoadBalancer Service if not needed:

```
kubectl -n "$NAMESPACE" delete svc api-public
```

- Ensure GPU pool autoscaling min=0:

```
gcloud container node-pools update gpu-pool \
  --cluster "$CLUSTER" --region "$REGION" \
  --enable-autoscaling --min-nodes 0 --max-nodes 1
```

---
Prepared for: Project Echo Cloud migration demo and review
