#!/usr/bin/env bash
set -euo pipefail

# Collects live evidence of the deployment and writes files under docs/evidence/ with a timestamp.
# Designed to run in Cloud Shell or locally. It assumes you already have kubectl context set to the target cluster.

PROJECT_ID=${PROJECT_ID:-tennie-projectecho-demo}
REGION=${REGION:-australia-southeast1}
CLUSTER=${CLUSTER:-echonet-gke}
NAMESPACE=${NAMESPACE:-echonet-staging}
LB_SVC_NAME=${LB_SVC_NAME:-api-public}
OUT_DIR=${OUT_DIR:-docs/evidence}
TS=$(date +%Y%m%d-%H%M%S)

mkdir -p "$OUT_DIR"

info() { echo "[info] $*"; }
warn() { echo "[warn] $*"; }

info "Writing evidence to $OUT_DIR (timestamp $TS)"

# 1) Cluster & nodes
info "Collecting cluster and nodes info"
{
  echo "# kubectl cluster-info"; kubectl cluster-info || true
  echo; echo "# kubectl get nodes -o wide"; kubectl get nodes -o wide || true
  echo; echo "# kubectl get nodes with accelerator label"; kubectl get nodes -L cloud.google.com/gke-accelerator -o wide || true
} > "$OUT_DIR/${TS}_cluster_nodes.txt" 2>&1

# 2) Namespace resources
info "Collecting namespace resources"
{
  echo "# kubectl -n $NAMESPACE get all"; kubectl -n "$NAMESPACE" get all || true
} > "$OUT_DIR/${TS}_ns_resources.txt" 2>&1

# 3) Public service & health
info "Collecting service and health status"
EXTERNAL_IP=$(kubectl -n "$NAMESPACE" get svc "$LB_SVC_NAME" -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)
{
  echo "# kubectl -n $NAMESPACE get svc $LB_SVC_NAME -o wide"; kubectl -n "$NAMESPACE" get svc "$LB_SVC_NAME" -o wide || true
  echo; echo "# kubectl -n $NAMESPACE describe svc $LB_SVC_NAME"; kubectl -n "$NAMESPACE" describe svc "$LB_SVC_NAME" || true
  if [ -n "$EXTERNAL_IP" ]; then
    echo; echo "# curl http://$EXTERNAL_IP/health"; curl -sS "http://$EXTERNAL_IP/health" || true
  else
    echo; echo "(No external IP found for $LB_SVC_NAME)"
  fi
} > "$OUT_DIR/${TS}_public_health.txt" 2>&1

# 4) GPU job evidence if present
info "Collecting GPU job evidence (if exists)"
GPU_POD=$(kubectl -n "$NAMESPACE" get pods -l job-name=gpu-smoke-test -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)
{
  echo "# kubectl -n $NAMESPACE get job gpu-smoke-test"; kubectl -n "$NAMESPACE" get job gpu-smoke-test || true
  echo; echo "# kubectl -n $NAMESPACE describe job gpu-smoke-test"; kubectl -n "$NAMESPACE" describe job gpu-smoke-test || true
  if [ -n "$GPU_POD" ]; then
    echo; echo "# kubectl -n $NAMESPACE logs $GPU_POD"; kubectl -n "$NAMESPACE" logs "$GPU_POD" || true
  else
    echo; echo "(No gpu-smoke-test pod found)"
  fi
} > "$OUT_DIR/${TS}_gpu_job.txt" 2>&1

# 5) Quotas and WIF
info "Collecting quota and WIF provider listing"
{
  echo "# gcloud compute project-info describe (filtered)";
  gcloud compute project-info describe --project "$PROJECT_ID" \
    --format="table(quotas.metric, quotas.limit, quotas.usage)" | egrep 'GPUS_ALL_REGIONS|CPUS_ALL_REGIONS' || true
  echo; echo "# gcloud iam workload-identity-pools providers list";
  gcloud iam workload-identity-pools providers list \
    --location=global \
    --workload-identity-pool=github-pool \
    --project "$PROJECT_ID" || true
} > "$OUT_DIR/${TS}_quotas_wif.txt" 2>&1

info "Evidence collection complete. Files:"
ls -1 "$OUT_DIR" | sed "s/^/ - /"
