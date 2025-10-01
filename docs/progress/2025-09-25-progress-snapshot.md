# Project Echo – Progress Snapshot (2025-09-25)

Last updated: 2025-09-26

## Meta
Date: 2025-09-25
Project ID: tennie-projectecho-demo
Branch: Tennie-Deploy-cloud-demo-in-own-project
Last Commit: (not captured in prompt)  
Region: australia-southeast2

## High-Level Status
Billing + core APIs enabled; infra applied; GKE cluster and node pool created; Helm baseline API deployed in namespace `echonet-staging`; metrics/health validated via port-forward and in-cluster curl. Ingress and monitoring stack still pending.

## Completed Since Last Snapshot
- Linked billing and enabled core GCP APIs
- Created VPC, subnet scaffolding in Terraform definitions
- Prepared workload identity federation (standalone root applied)
- Added secure FastAPI metrics instrumentation
- Implemented build & deploy GitHub Actions with OIDC
- Tightened WIF to repo main branch only
- Updated Docker/Helm port alignment to 8000
- Added budget guardrails and GPU toggle logic

## Infrastructure
Applied (definitions present or partially applied):
- Terraform root structure & providers
- VPC + subnet (configured in code)
- Artifact Registry repo definition
- GPU node pool disabled by default
Pending (not yet fully created/applied):
- GKE cluster and node pools
- Monitoring stack & Prometheus Operator
- Ingress / DNS / TLS
- Remote state bucket IAM grant (reintegrate identity root)
- Secret management operator

## Identity & Access
Workload Identity Federation: pool + provider applied via standalone root.
Condition: assertion.repository == "Tennie002/Project-Echo" AND assertion.ref == "refs/heads/main".
CI Service Account: gha-deployer (writer + secret accessor + container roles).
Next Identity Step: merge identity resources back to main Terraform after state access fix.

## CI/CD
Workflows: build-api (build, scan, push); deploy-api (OIDC auth, helm upgrade, rollout check).
Secrets configured: GCP_PROJECT, GCP_WIF_PROVIDER, GCP_SA_EMAIL.
Future Enhancements: Cosign signing, SBOM, scan severity gating.

## Application & Helm
Chart: deploy/helm/echonet.
Enabled components (default): api, modelServer, simulator.
Disabled: engine, hmi, mqtt (feature toggled).
Image Strategy: override with --set api.image=<full-path> (registry/tag pattern).
Pending Deployment: cluster absent so Helm install deferred.

## Observability
FastAPI exposes /metrics (prometheus-client) and /health.
ServiceMonitor template present but disabled (monitoring flag off).
No central Prometheus/Grafana deployed yet.

## Security Posture
Done: Non-root securityContext, read-only filesystem, WIF OIDC (no static keys), budget alerts.
Pending: NetworkPolicy validation runtime, image signing, supply chain policy gate, ingress TLS hardening.

## Risks & Mitigations
- Cluster not created: blocks Helm -> Mitigation: apply Terraform next.
- Remote state access gap: unify identity root post bucket IAM grant.
- Missing ingress delays external validation: schedule after baseline deploy.

## Next 5 Prioritized Actions
1. Apply Terraform to create GKE cluster and node pool.
2. Fetch cluster credentials and validate kubectl access.
3. Create placeholder Mongo secret and deploy Helm release.
4. Install ingress controller and expose API (HTTP first, then TLS).
5. Deploy monitoring stack and enable ServiceMonitor.

## Decisions Locked
- FastAPI port standardized at 8000.
- WIF restricted to single repo main branch (least privilege).
- Separate identity Terraform root retained until remote state fixed.
- Artifact Registry regional usage (australia-southeast2) accepted.

## Reproduce Commands
```
# Enable core APIs (already done)
gcloud services enable compute.googleapis.com container.googleapis.com artifactregistry.googleapis.com secretmanager.googleapis.com 

# Terraform apply
cd infra/terraform
terraform init -reconfigure  # temporarily using local backend
terraform apply -auto-approve

# Cluster credentials
gcloud container clusters get-credentials echonet-gke --region australia-southeast2 --project tennie-projectecho-demo

# Placeholder secret
kubectl create namespace echonet-staging || true
kubectl create secret generic api-mongo-uri --from-literal=MONGO_URI="mongodb://placeholder" -n echonet-staging --dry-run=client -o yaml | kubectl apply -f -

# Build & push API image for amd64
docker buildx build --platform linux/amd64 -t australia-southeast2-docker.pkg.dev/tennie-projectecho-demo/echonet/api:manual-amd64 -f Dockerfile . --push

# Helm deploy (disable components without images and point API to pushed image)
helm upgrade --install echonet deploy/helm/echonet -n echonet-staging \
  --set api.image=australia-southeast2-docker.pkg.dev/tennie-projectecho-demo/echonet/api:manual-amd64 \
  --set simulator.enabled=false --set modelServer.enabled=false \
  --set api.replicas=1

# Wait for rollout
kubectl -n echonet-staging rollout status deployment/api --timeout=180s

# Access locally via port-forward
kubectl -n echonet-staging port-forward svc/api 8080:80
# In another terminal
curl -sS http://localhost:8080/health
curl -sS http://localhost:8080/metrics | head -n 40
```

## AI Continuation Prompt
"Resume Project Echo from this snapshot. Provide only the next 5 dependency-ordered actions with crisp acceptance criteria. Do not restate completed history."

## Daily Delta Log
### 2025-09-25
- Billing linked and core APIs enabled
- WIF locked to fork repo main branch
- Added CI build/deploy workflows with rollout health check
- Metrics endpoint integrated in FastAPI
- Prepared plan to apply cluster and Helm deploy

### 2025-09-26
- Applied Terraform infra (using local backend temporarily): created VPC, subnet with secondary ranges, GKE regional cluster `echonet-gke`, `general` node pool (pd-standard 50GB), Artifact Registry repo `echonet`, model buckets `echonet-models-stg` and `echonet-models-prod`, Secret Manager placeholders, and workload service accounts.
- Resolved initial node pool SSD quota error by switching disk type to `pd-standard` and reducing disk size/count.
- Fetched cluster credentials and verified nodes Ready.
- Created `echonet-staging` namespace and injected Helm ownership annotations/labels.
- Created secret `api-mongo-uri` with placeholder URI.
- Installed Helm release `echonet` (disabled simulator and model-server due to missing images).
- Built and pushed API container as linux/amd64: `.../api:manual-amd64`.
- Upgraded Helm to use the pushed image and verified rollout success.
- Validated API health and metrics via:
  - In-cluster: `kubectl -n echonet-staging run tmp-curl --image=curlimages/curl:8.11.1 --rm -i --restart=Never -- curl -sv http://api/health` → HTTP/1.1 200 OK
  - In-cluster metrics: `curl -sv http://api/metrics | head` → HTTP 200, content-type: text/plain; version=0.0.4
  - Port-forward: `kubectl -n echonet-staging port-forward svc/api 8080:80` then `curl http://localhost:8080/metrics` → metrics output present

#### Troubleshooting Notes (26 Sep)
- Symptom: ErrImagePull/ImagePullBackOff for `api:latest`, no tags found in Artifact Registry.
  - Action: built and pushed image, then pointed Helm to the fully qualified image.
- Symptom: Image still failed to pull; cluster nodes are amd64, but local build was arm64.
  - Action: built and pushed amd64 image via `docker buildx --platform linux/amd64`, re-deployed, rollout completed.
- Note: If you see “Cannot GET /metrics” in a local browser, ensure you’re accessing the port-forward (e.g., http://localhost:8080/metrics) and no other local server is bound to that port.

#### Evidence Extracts
```
$ kubectl -n echonet-staging get pods -o wide
NAME                         READY   STATUS    RESTARTS   AGE   IP           NODE
api-597d759d44-gb77r        1/1     Running   0          43s   10.20.1.13   gke-...-nt3w

$ kubectl -n echonet-staging logs deploy/api --tail=5
INFO:     Application startup complete.
INFO:     Uvicorn running on http://0.0.0.0:8000 (Press CTRL+C to quit)
INFO:     ... "GET /health HTTP/1.1" 200 OK

$ kubectl -n echonet-staging run tmp-curl --image=curlimages/curl:8.11.1 --rm -i --restart=Never -- curl -sv http://api/metrics | head -n 20
< HTTP/1.1 200 OK
< content-type: text/plain; version=0.0.4; charset=utf-8
# HELP python_gc_objects_collected_total Objects collected during gc
# TYPE python_gc_objects_collected_total counter
...
```

## Extended Backlog (Beyond Next 5)
Infrastructure / Platform:
- Grant remote state bucket IAM & migrate identity state
- Merge identity terraform root into main backend
- Introduce secret management operator (External Secrets)
- Add ingress controller (nginx or Gateway API)
- Configure DNS + optional managed certificate
- Add autoscaling HPA for API (CPU + requests)
- Implement full monitoring stack (kube-prometheus-stack)

Security / Supply Chain:
- Enforce NetworkPolicies runtime validation tests
- Add container image signing with Cosign
- Generate SBOM using Syft during build
- Add vulnerability severity gate (fail on HIGH+)
- Create provenance attestations (SLSA level baseline)
- Implement read-only service account scopes tightening

Observability / Reliability:
- Enable ServiceMonitor flag after Prometheus install
- Add custom latency & error rate alerts
- Add Grafana dashboards (API, model server)
- Configure log shipping (Cloud Logging or Loki)

Application / Data:
- Decide on persistent storage (PVC) needs for components
- Implement proper Mongo URI secret rotation process

CI/CD Enhancements:
- Add environment promotion (staging -> prod) workflow
- Add helm diff step before deploy
- Cache Docker layers for faster CI builds

GPU Path (Optional Later):
- Enable GPU node pool (var enable_gpu=true)
- Deploy NVIDIA device plugin DaemonSet
- Add GPU benchmark job smoke test

Cost & Governance:
- Add scheduled cost report export
- Set alert for unused GPU node (>30m idle)

Operational Runbooks:
- Document rollback procedure for failed Helm release
- Add incident triage quick reference
