#!/usr/bin/env bash
#
# deploy-preview.sh – deploys a preview of a rancher-ai-ui checkout: the dashboard built from that checkout (the
# branch as it is there – nothing is fetched), served by nginx in Kubernetes and opened through Rancher's service
# proxy, on the Rancher's own domain: its API calls go to that Rancher, with the user's login. Adapted from
# rancher-interrupt-duty's preview/deploy-branch.sh (mode rancher-ai).
#
# Usage:
#   deploy-preview.sh up [<checkout>]     build and deploy (default checkout: the current directory)
#   deploy-preview.sh status [<checkout>] the preview URL if it is deployed
#   deploy-preview.sh down [<checkout>]   remove the preview
#
# Cluster: the one of DEPLOY_KUBECONFIG, like `deploy-branch.sh --kubeconfig` (else kubectl's current one).
# Environment:
#   DEPLOY_KUBECONFIG   kubeconfig content, e.g. Rancher → the cluster → Download KubeConfig
#   DEPLOY_KUBE_SERVER  optional: replaces its server URL (without TLS verification) – in a pod, where the downloaded
#                       one (https://127.0.0.1.sslip.io/…) is the pod itself, e.g. https://rancher.cattle-system.svc/k8s/clusters/local
#   DEPLOY_RANCHER_URL  the Rancher whose local cluster runs the preview, e.g. https://127.0.0.1.sslip.io (required)
#   DEPLOY_NAMESPACE    namespace of the previews (default rancher-harness-preview; created when missing)
#
# The last line of `up` and `status` is PREVIEW_URL=<url>.
set -euo pipefail

CMD="${1:-}"
DIR="$(cd "${2:-.}" && pwd)"
NS="${DEPLOY_NAMESPACE:-rancher-harness-preview}"
BIN="$HOME/.local/bin"
export PATH="$BIN:$PATH"

log() { echo "▸ $*" >&2; }
die() { echo "✖ $*" >&2; exit 1; }

ensure_kubectl() {
  command -v kubectl >/dev/null && return
  log "installing kubectl into $BIN"
  mkdir -p "$BIN"
  local arch; arch="$(uname -m | sed 's/x86_64/amd64/;s/aarch64/arm64/')"
  curl -fsSL -o "$BIN/kubectl" "https://dl.k8s.io/release/$(curl -fsSL https://dl.k8s.io/release/stable.txt)/bin/linux/$arch/kubectl"
  chmod +x "$BIN/kubectl"
}

BRANCH="$(git -C "$DIR" rev-parse --abbrev-ref HEAD)"
LEADING_NUM="$(echo "$BRANCH" | sed -E 's|^[^/]*/||' | grep -oE '^[0-9]+' || true)"
SLUG="$(echo "$BRANCH" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9]/-/g;s/--*/-/g;s/^-//;s/-$//' | cut -c1-40 | sed 's/-$//')"
[ -n "$LEADING_NUM" ] && SLUG="$LEADING_NUM"
NAME="rancher-ai-$SLUG"
# The service proxy path of the preview, opened on Rancher's root (Rancher serves its local cluster's API at /api). The
# build uses it as its router and resource base: the API server's proxy prefixes absolute links of the HTML with this
# path unless they already start with it.
BASE="/api/v1/namespaces/$NS/services/http:$NAME:80/proxy/"
if [ -n "${DEPLOY_KUBECONFIG:-}" ]; then
  export KUBECONFIG; KUBECONFIG="$(mktemp)"
  trap 'rm -f "$KUBECONFIG"' EXIT
  printf '%s\n' "$DEPLOY_KUBECONFIG" > "$KUBECONFIG"
fi
if [ -n "${DEPLOY_KUBE_SERVER:-}" ]; then
  ensure_kubectl
  KUBE_CLUSTER="$(kubectl config view --minify -o jsonpath='{.clusters[0].name}')"
  kubectl config set-cluster "$KUBE_CLUSTER" --server="$DEPLOY_KUBE_SERVER" --insecure-skip-tls-verify=true >/dev/null
  kubectl config unset "clusters.$KUBE_CLUSTER.certificate-authority-data" >/dev/null
fi
RANCHER="$(echo "${DEPLOY_RANCHER_URL:?DEPLOY_RANCHER_URL is not set (the Rancher that manages the cluster, e.g. https://127.0.0.1.sslip.io)}" | sed 's|/*$||')"

up() {
  ensure_kubectl
  kubectl get namespace "$NS" >/dev/null 2>&1 || kubectl create namespace "$NS" >&2
  kubectl auth can-i create deployments -n "$NS" >/dev/null || die "no rights to deploy in namespace $NS"
  local work; work="$(mktemp -d)"
  trap 'rm -rf "$work"' RETURN

  log "branch $BRANCH – building the dashboard from $DIR for $BASE"
  (cd "$DIR" && ROUTER_BASE="$BASE" RESOURCE_BASE="$BASE" OUTPUT_DIR=dist yarn build) >&2
  [ -f "$DIR/dist/index.html" ] || die "the build did not produce dist/index.html"
  tar czf "$work/dist.tar.gz" -C "$DIR/dist" .

  # Rancher's proxy strips the base path: nginx serves the build at / and the single-page app's routes as index.html.
  cat > "$work/default.conf" <<'EOF'
server {
  listen 80;
  root /usr/share/nginx/html;
  location / { try_files $uri $uri/ /index.html; }
}
EOF
  kubectl create configmap "$NAME-nginx" -n "$NS" --from-file=default.conf="$work/default.conf" --dry-run=client -o yaml | kubectl apply -f - >&2
  # A fresh pod: the files live in an emptyDir.
  kubectl delete deployment "$NAME" -n "$NS" --ignore-not-found >&2
  kubectl apply -f - >&2 <<EOF
apiVersion: apps/v1
kind: Deployment
metadata: { name: $NAME, namespace: $NS, labels: { app: rancher-ai-preview, branch: "$SLUG" } }
spec:
  replicas: 1
  selector: { matchLabels: { app: $NAME } }
  template:
    metadata: { labels: { app: $NAME, branch: "$SLUG" } }
    spec:
      containers:
        - name: nginx
          image: nginx:1.27-alpine
          ports: [{ containerPort: 80 }]
          volumeMounts:
            - { name: nginx-conf, mountPath: /etc/nginx/conf.d }
            - { name: dist, mountPath: /usr/share/nginx/html }
          resources:
            requests: { memory: 64Mi, cpu: 15m }
            limits: { memory: 256Mi, cpu: 200m }
      volumes:
        - { name: nginx-conf, configMap: { name: $NAME-nginx } }
        - { name: dist, emptyDir: {} }
---
apiVersion: v1
kind: Service
metadata: { name: $NAME, namespace: $NS, labels: { app: rancher-ai-preview, branch: "$SLUG" } }
spec:
  selector: { app: $NAME }
  ports: [{ port: 80, targetPort: 80 }]
EOF

  log "waiting for the pod"
  kubectl rollout status "deployment/$NAME" -n "$NS" --timeout=180s >&2
  local pod; pod="$(kubectl get pods -n "$NS" -l "app=$NAME" --field-selector=status.phase=Running -o jsonpath='{.items[0].metadata.name}')"
  [ -n "$pod" ] || die "no running pod for $NAME"

  log "copying the build into $pod"
  kubectl cp "$work/dist.tar.gz" "$NS/$pod:/tmp/dist.tar.gz" -c nginx >&2
  kubectl exec "$pod" -n "$NS" -c nginx -- sh -c 'cd /usr/share/nginx/html && tar xzf /tmp/dist.tar.gz && rm /tmp/dist.tar.gz && nginx -s reload' >&2
  # 127.0.0.1, not localhost: in the pod localhost is ::1 first, and nginx listens on IPv4.
  local code; code="$(kubectl exec "$pod" -n "$NS" -c nginx -- wget -qO /dev/null -S http://127.0.0.1/index.html 2>&1 | awk '/HTTP\//{c=$2} END{print c}' || true)"
  [ "$code" = 200 ] || die "the preview does not serve index.html (HTTP ${code:-none})"
  echo "PREVIEW_URL=$RANCHER$BASE"
}

status() {
  ensure_kubectl
  kubectl get deployment "$NAME" -n "$NS" >/dev/null 2>&1 || die "no preview for branch $BRANCH"
  echo "PREVIEW_URL=$RANCHER$BASE"
}

down() {
  ensure_kubectl
  kubectl delete deployment,service -n "$NS" -l "branch=$SLUG" --ignore-not-found >&2
  kubectl delete configmap "$NAME-nginx" -n "$NS" --ignore-not-found >&2
  log "removed $NAME"
}

case "$CMD" in
  up) up ;;
  status) status ;;
  down) down ;;
  *) sed -n '3,21p' "$0" >&2; exit 2 ;;
esac
