#!/bin/bash
# A kind cluster that runs the agent-substrate and kagent addons from this checkout.
#
#   1. kind cluster (Kubernetes 1.37, IPv4 only, proxy ARP on the nodes)
#   2. KubeVela core from the kubevela/vela-core Helm chart
#   3. vela addon enable of ../ (agent-substrate), then ../../kagent
#   4. the sample agents in examples/kagent (load-samples.sh), if ANTHROPIC_API_KEY is
#      set or in .env at the catalog root
#
# Usage: ./create-cluster.sh [--zscaler] [--cluster-only] [--recreate]
#   --zscaler       mount REGISTRY_CA_BUNDLE, or ~/zscaler/zscaler_root.crt, into every
#                   node at /etc/ssl/certs/registry-ca.crt, so containerd trusts a
#                   TLS-inspecting proxy. Read only when the cluster is created.
#   --cluster-only  stop after step 1
#   --recreate      delete a kind cluster of the same name first (without it, the
#                   script refuses to touch an existing cluster)
# Env: KIND_CLUSTER_NAME (substrate), KIND_NODE_IMAGE (kindest/node:v1.37.0),
#      VELA_VERSION (1.12.0), VELA_BIN (vela on PATH; must be the same version).
# Needs: docker, kind, kubectl, helm, and the vela CLI.
# Writes, next to this script (gitignored):
#   substrate.kubeconfig            for the host
#   substrate.container.kubeconfig  for a dev container (host.docker.internal)
# Tear down with ./delete-cluster.sh.
set -euo pipefail
# Resolve a relative CA bundle against the caller's directory, before the cd.
if [ -n "${REGISTRY_CA_BUNDLE:-}" ] && [ -f "$REGISTRY_CA_BUNDLE" ]; then
    REGISTRY_CA_BUNDLE="$(cd "$(dirname "$REGISTRY_CA_BUNDLE")" && pwd)/$(basename "$REGISTRY_CA_BUNDLE")"
fi
cd "$(dirname "$0")"

CLUSTER="${KIND_CLUSTER_NAME:-substrate}"
NODE_IMAGE="${KIND_NODE_IMAGE:-kindest/node:v1.37.0}"
VELA_VERSION="${VELA_VERSION:-1.12.0}"
VELA_BIN="${VELA_BIN:-vela}"
REGISTRY_CA_BUNDLE="${REGISTRY_CA_BUNDLE:-}"
NODE_CA_PATH="/etc/ssl/certs/registry-ca.crt"

cluster_only=false
recreate=false
for arg in "$@"; do
    case "$arg" in
        --zscaler) REGISTRY_CA_BUNDLE="${REGISTRY_CA_BUNDLE:-$HOME/zscaler/zscaler_root.crt}" ;;
        --cluster-only) cluster_only=true ;;
        --recreate) recreate=true ;;
        *) echo "✗ unknown argument $arg" >&2; exit 1 ;;
    esac
done
if [ -n "$REGISTRY_CA_BUNDLE" ] && [ ! -f "$REGISTRY_CA_BUNDLE" ]; then
    echo "✗ REGISTRY_CA_BUNDLE $REGISTRY_CA_BUNDLE is not a file" >&2
    exit 1
fi

tools=(docker kind kubectl)
[ "$cluster_only" = true ] || tools+=(helm "$VELA_BIN")
for tool in "${tools[@]}"; do
    command -v "$tool" >/dev/null || { echo "✗ $tool not found on PATH" >&2; exit 1; }
done
if [ "$cluster_only" = false ]; then
    cli="$("$VELA_BIN" version 2>/dev/null | sed -n 's/^CLI Version: *v\{0,1\}//p')"
    [ "$cli" = "$VELA_VERSION" ] || {
        echo "✗ $VELA_BIN is version '${cli:-unknown}', not $VELA_VERSION (set VELA_BIN)" >&2
        exit 1
    }
fi

if kind get clusters 2>/dev/null | grep -qx "$CLUSTER"; then
    if [ "$recreate" = false ]; then
        echo "✗ kind cluster '$CLUSTER' exists. Pass --recreate to delete it, or set KIND_CLUSTER_NAME." >&2
        exit 1
    fi
    echo "Deleting kind cluster '$CLUSTER'..."
    kind delete cluster --name "$CLUSTER"
fi

ca_mount=""
if [ -n "$REGISTRY_CA_BUNDLE" ]; then
    ca_mount="  extraMounts:
  - hostPath: $REGISTRY_CA_BUNDLE
    containerPath: $NODE_CA_PATH
    readOnly: true"
fi

# Kubernetes 1.37 serves the pod certificate and trust bundle APIs as
# certificates.k8s.io/v1, so no feature gates. IPv4 only: on some Docker VMs IPv6
# to ghcr.io hangs, which makes chart and image pulls time out.
cat > kind-config.yaml <<YAML
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
nodes:
- role: control-plane
  image: $NODE_IMAGE
${ca_mount}
networking:
  apiServerAddress: "0.0.0.0"
  ipFamily: ipv4
kubeadmConfigPatches:
- |
  kind: KubeletConfiguration
  serializeImagePulls: false
  maxParallelImagePulls: 4
YAML

echo "Creating kind cluster '$CLUSTER' ($NODE_IMAGE)..."
kind create cluster --name "$CLUSTER" --config kind-config.yaml --wait 120s

# gVisor loopback pod-to-pod networking needs proxy ARP on every node.
echo "Enabling proxy ARP on the nodes..."
for node in $(kind get nodes --name "$CLUSTER"); do
    docker exec "$node" sysctl -w net.ipv4.conf.all.proxy_arp=1 >/dev/null
done

echo "Writing kubeconfigs..."
kind get kubeconfig --name "$CLUSTER" > substrate.kubeconfig
port="$(sed -n 's#.*server: https://[^:]*:\([0-9]*\).*#\1#p' substrate.kubeconfig | head -1)"
# localhost is a SAN on the API server cert, so tls-server-name keeps TLS valid
# when the dev container reaches the host through host.docker.internal.
sed -e "s#server: https://[^:]*:$port#server: https://host.docker.internal:$port#" \
    -e '/certificate-authority-data/a\
    tls-server-name: localhost
' \
    substrate.kubeconfig > substrate.container.kubeconfig
export KUBECONFIG="$PWD/substrate.kubeconfig"

# The cluster is IPv4 only, so CoreDNS answers AAAA queries empty instead of
# forwarding them. Some Docker VMs (Rancher Desktop) take 8 s per AAAA lookup, and
# Go waits for both families, so every chart fetch would outlast vela-core's
# 10-second admission webhook.
echo "Answering AAAA queries locally in CoreDNS..."
corefile="$(kubectl -n kube-system get configmap coredns -o jsonpath='{.data.Corefile}')"
corefile="$(printf '%s\n' "$corefile" | sed '/^    ready$/a\
    template IN AAAA . {\
       rcode NOERROR\
    }
')"
case "$corefile" in
    *"template IN AAAA"*) ;;
    *) echo "✗ CoreDNS Corefile has no 'ready' line to patch after" >&2; exit 1 ;;
esac
printf '%s\n' "$corefile" | kubectl -n kube-system create configmap coredns --from-file=Corefile=/dev/stdin \
    --dry-run=client -o yaml | kubectl replace -f -
kubectl -n kube-system rollout restart deployment/coredns
kubectl -n kube-system rollout status deployment/coredns --timeout=120s

echo "Checking the certificates APIs..."
# Read the list first: grep -q in a pipeline can close it early, and under
# pipefail kubectl's SIGPIPE would fail the check.
cert_apis="$(kubectl api-resources --api-group=certificates.k8s.io)"
for r in podcertificaterequests clustertrustbundles; do
    printf '%s\n' "$cert_apis" | grep -q "^$r .*certificates.k8s.io/v1 " || {
        echo "✗ the cluster does not serve $r at certificates.k8s.io/v1; use a Kubernetes 1.37 node image" >&2
        exit 1
    }
done

if [ "$cluster_only" = true ]; then
    echo "✓ Cluster '$CLUSTER' is ready (context kind-$CLUSTER). KUBECONFIG=$KUBECONFIG"
    exit 0
fi

echo "Installing KubeVela core $VELA_VERSION..."
helm repo add kubevela https://kubevela.github.io/charts >/dev/null 2>&1 || true
helm repo update kubevela >/dev/null
helm upgrade --install kubevela kubevela/vela-core -n vela-system --create-namespace \
    --version "$VELA_VERSION" --wait --timeout 10m

# vela-core's Application webhook fetches each chart within its timeout. On a fresh
# install the first attempt can fail with "context deadline exceeded" until the
# charts are cached, so each addon gets three tries.
enable_addon() {
    local dir="$1" name try
    name="$(basename "$dir")"
    for try in 1 2 3; do
        echo "Enabling addon $name (try $try)..."
        "$VELA_BIN" addon enable "$dir" --yes && break
        [ "$try" = 3 ] && { echo "✗ vela addon enable $name failed three times" >&2; exit 1; }
        sleep 10
    done
    echo "Waiting for Application addon-$name to run (up to 20m)..."
    local deadline=$((SECONDS + 1200)) phase=""
    while [ $SECONDS -lt $deadline ]; do
        phase="$(kubectl -n vela-system get application "addon-$name" -o jsonpath='{.status.status}' 2>/dev/null || true)"
        case "$phase" in
            running) echo "✓ addon $name is running"; return 0 ;;
            workflowFailed) break ;;
        esac
        sleep 10
    done
    echo "✗ addon $name is '${phase:-unknown}'; check: vela status addon-$name -n vela-system" >&2
    exit 1
}

enable_addon "$(cd .. && pwd)"            # agent-substrate
enable_addon "$(cd ../../kagent && pwd)"  # kagent needs agent-substrate first

cat <<MSG

✓ Cluster '$CLUSTER' runs KubeVela $VELA_VERSION with the agent-substrate and kagent addons.
  Host:       export KUBECONFIG=$PWD/substrate.kubeconfig   (or --context kind-$CLUSTER)
  Container:  KUBECONFIG=$PWD/substrate.container.kubeconfig
  Check:      vela addon list | grep -E 'agent-substrate|kagent'
  The kagent README says where the model API key goes.
MSG

./load-samples.sh
