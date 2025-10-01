#!/usr/bin/env bash
set -euo pipefail

# Project Echo cloud demo helper
# Usage: ENV var overrides supported; run in Cloud Shell or local with gcloud configured.
#   PROJECT_ID=tennie-projectecho-demo REGION=australia-southeast1 CLUSTER=echonet-gke NS=echonet-staging ./scripts/cloud-demo.sh

PROJECT_ID=${PROJECT_ID:-tennie-projectecho-demo}
REGION=${REGION:-australia-southeast1}
CLUSTER=${CLUSTER:-echonet-gke}
NS=${NS:-echonet-staging}

step() { echo -e "\n==> $*\n"; }

step "Set gcloud project and get cluster credentials"
gcloud config set project "$PROJECT_ID" >/dev/null
gcloud container clusters get-credentials "$CLUSTER" --region "$REGION" --project "$PROJECT_ID"

step "Cluster nodes and namespace resources"
kubectl get nodes -o wide || true
kubectl -n "$NS" get deploy,svc,ingress,pods || true

step "Ensure public demo Service (LoadBalancer) exists"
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

step "Wait for external IP"
for i in {1..30}; do
  EXTERNAL_IP=$(kubectl -n "$NS" get svc api-public -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)
  if [[ -n "${EXTERNAL_IP:-}" ]]; then
    echo "External IP: $EXTERNAL_IP"
    break
  fi
  sleep 5
done

if [[ -z "${EXTERNAL_IP:-}" ]]; then
  echo "Timed out waiting for external IP for api-public" >&2
  exit 1
fi

step "Health check"
curl -sS "http://${EXTERNAL_IP}/health" || true

step "GPU smoke test: scale up GPU pool to 1"
gcloud container clusters resize "$CLUSTER" --region "$REGION" --node-pool gpu-pool --num-nodes 1 --quiet

step "Confirm GPU node present"
kubectl get nodes -L cloud.google.com/gke-accelerator

step "Run GPU smoke job (nvidia-smi)"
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
kubectl -n kube-system wait --for=condition=complete --timeout=300s job/gpu-smoke-test || true
kubectl -n kube-system logs job/gpu-smoke-test | sed -n '1,60p' || true

step "GPU teardown: delete job and scale down"
kubectl -n kube-system delete job gpu-smoke-test --ignore-not-found
gcloud container clusters resize "$CLUSTER" --region "$REGION" --node-pool gpu-pool --num-nodes 0 --quiet

step "Done. Public demo URL: http://${EXTERNAL_IP}/health"
