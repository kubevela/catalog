#!/bin/bash
# Runs create-cluster.sh --cluster-only against stub kind, docker and kubectl,
# and checks the files it writes and that it leaves an existing cluster alone.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/kind"
cp "$here/create-cluster.sh" "$tmp/kind/"

cat > "$tmp/bin/kind" <<'STUB'
#!/bin/bash
echo "kind $*" >> "$STUB_LOG"
case "$*" in
    "get clusters") [ -n "${STUB_EXISTING:-}" ] && echo "$STUB_EXISTING"; exit 0 ;;
    "get nodes "*) echo substrate-control-plane ;;
    "create cluster "*|"delete cluster "*) ;;
    "get kubeconfig "*)
        cat <<'YAML'
apiVersion: v1
clusters:
- cluster:
    certificate-authority-data: test-ca
    server: https://0.0.0.0:12345
  name: kind-substrate
YAML
        ;;
    *) echo "unexpected: kind $*" >&2; exit 1 ;;
esac
STUB
printf '#!/bin/bash\necho "docker $*" >> "$STUB_LOG"\n' > "$tmp/bin/docker"
cat > "$tmp/bin/kubectl" <<'STUB'
#!/bin/bash
echo "kubectl $*" >> "$STUB_LOG"
case "$*" in
    "-n kube-system get configmap coredns -o jsonpath={.data.Corefile}") printf '%s\n' '.:53 {' '    errors' '    ready' '    kubernetes cluster.local {' '    }' '}' ;;
    "-n kube-system create configmap coredns --from-file=Corefile=/dev/stdin --dry-run=client -o yaml") cat ;;
    *"replace -f -"*) cat > "$STUB_COREFILE" ;;
    "-n kube-system rollout restart deployment/coredns"|"-n kube-system rollout status deployment/coredns --timeout=120s") ;;
    *"api-resources"*)
        printf '%s\n' 'NAME APIVERSION NAMESPACED KIND' \
            'clustertrustbundles certificates.k8s.io/v1 false ClusterTrustBundle' \
            'podcertificaterequests certificates.k8s.io/v1 true PodCertificateRequest' ;;
    *) echo "unexpected: kubectl $*" >&2; exit 1 ;;
esac
STUB
chmod +x "$tmp/bin/"*
touch "$tmp/registry-ca.crt"
export PATH="$tmp/bin:$PATH" STUB_LOG="$tmp/log" STUB_COREFILE="$tmp/corefile"

fail() { echo "FAIL: $*" >&2; exit 1; }

REGISTRY_CA_BUNDLE="$tmp/registry-ca.crt" bash "$tmp/kind/create-cluster.sh" --zscaler --cluster-only

grep -q '^    server: https://0.0.0.0:12345$' "$tmp/kind/substrate.kubeconfig" || fail "host kubeconfig server"
grep -q tls-server-name "$tmp/kind/substrate.kubeconfig" && fail "host kubeconfig was changed"
cat > "$tmp/expected.container.kubeconfig" <<'YAML'
apiVersion: v1
clusters:
- cluster:
    certificate-authority-data: test-ca
    tls-server-name: localhost
    server: https://host.docker.internal:12345
  name: kind-substrate
YAML
diff -u "$tmp/expected.container.kubeconfig" "$tmp/kind/substrate.container.kubeconfig"
grep -q "hostPath: $tmp/registry-ca.crt" "$tmp/kind/kind-config.yaml" || fail "CA mount missing"

# A relative CA path is resolved against the caller's directory.
(cd "$tmp" && REGISTRY_CA_BUNDLE=registry-ca.crt bash kind/create-cluster.sh --cluster-only >/dev/null)
grep -q "hostPath: $tmp/registry-ca.crt" "$tmp/kind/kind-config.yaml" || fail "relative CA path not resolved"
grep -q 'image: kindest/node:v1.37.0' "$tmp/kind/kind-config.yaml" || fail "node image missing"
grep -q 'ipFamily: ipv4' "$tmp/kind/kind-config.yaml" || fail "ipFamily missing"
grep -q 'featureGates' "$tmp/kind/kind-config.yaml" && fail "feature gates are not needed on 1.37"
grep -q 'kind create cluster --name substrate --config kind-config.yaml' "$tmp/log" || fail "cluster not created"
printf '%s\n' '    ready' '    template IN AAAA . {' '       rcode NOERROR' '    }' '    kubernetes cluster.local {' > "$tmp/expected.corefile"
grep -A4 '^    ready$' "$tmp/corefile" | diff -u "$tmp/expected.corefile" - || fail "CoreDNS does not answer AAAA locally"
grep -q 'rollout restart deployment/coredns' "$tmp/log" || fail "CoreDNS not restarted"
grep -q 'rollout status deployment/coredns' "$tmp/log" || fail "CoreDNS rollout not awaited"
grep -q 'docker exec substrate-control-plane sysctl -w net.ipv4.conf.all.proxy_arp=1' "$tmp/log" || fail "proxy ARP"

: > "$tmp/log"
if STUB_EXISTING=substrate bash "$tmp/kind/create-cluster.sh" --cluster-only 2>/dev/null; then
    fail "an existing cluster was not refused"
fi
grep -qE 'kind (delete|create)' "$tmp/log" && fail "an existing cluster was touched without --recreate"
STUB_EXISTING=substrate bash "$tmp/kind/create-cluster.sh" --cluster-only --recreate >/dev/null
grep -q 'kind delete cluster --name substrate' "$tmp/log" || fail "--recreate did not delete"

echo "PASS: create-cluster.sh writes the kind config and both kubeconfigs, and only replaces a cluster with --recreate"
