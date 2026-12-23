#!/bin/bash
# Runs create-cluster.sh to the end, and load-samples.sh by itself, against stub tools
# and stub samples.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
kind_dir="$tmp/experimental/addons/agent-substrate/kind"
samples="$tmp/examples/kagent"
mkdir -p "$tmp/bin" "$kind_dir" "$tmp/experimental/addons/kagent" "$samples/coding"
cp "$here/create-cluster.sh" "$here/load-samples.sh" "$here/skills-registry.yaml" "$kind_dir/"
touch "$samples/one.yaml" "$samples/two.yaml"
cat > "$samples/coding/deploy.sh" <<'STUB'
echo "deploy key=$ANTHROPIC_API_KEY registry=$SKILLS_REGISTRY/$SKILLS_REPOSITORY push=${SKILLS_PUSH_REGISTRY:-none} github=${GITHUB_TOKEN:-${GH_TOKEN:-none}}" >> "$STUB_LOG"
STUB
cat > "$tmp/bin/kind" <<'STUB'
#!/bin/bash
case "$*" in
    "get nodes "*) echo substrate-control-plane ;;
    "get kubeconfig "*) echo "    server: https://0.0.0.0:12345" ;;
esac
STUB
cat > "$tmp/bin/kubectl" <<'STUB'
#!/bin/bash
echo "kubectl $* [$KUBECONFIG]" >> "$STUB_LOG"
case "$*" in
    *"get configmap coredns"*) printf '%s\n' '.:53 {' '    ready' '}' ;;
    *"create secret generic"*) cat > "$STUB_SECRET" ;;
    *"api-resources"*)
        printf '%s\n' 'clustertrustbundles certificates.k8s.io/v1 false ClusterTrustBundle' \
            'podcertificaterequests certificates.k8s.io/v1 true PodCertificateRequest' ;;
    *"get application addon-"*) echo running ;;
    *"get service registry"*) printf 10.96.0.9 ;;
    *"port-forward service/registry"*) echo 'Forwarding from 127.0.0.1:23456 -> 5000'; exec sleep 60 ;;
    *"--from-file=Corefile=/dev/stdin"*|*"-f -") cat >/dev/null ;;
    "apply -f "*) [ "$(basename "$3")" != "${STUB_BAD:-}" ] ;;
esac
STUB
printf '#!/bin/bash\n[ "$1" != version ] || echo "CLI Version: 1.12.0"\n' > "$tmp/bin/vela"
printf '#!/bin/bash\n' > "$tmp/bin/docker"
cp "$tmp/bin/docker" "$tmp/bin/helm"
chmod +x "$tmp/bin/"*
export PATH="$tmp/bin:$PATH" STUB_LOG="$tmp/log" STUB_SECRET="$tmp/secret"
unset ANTHROPIC_API_KEY SKILLS_REGISTRY SKILLS_REPOSITORY SKILL_REGISTRY_USER SKILL_REGISTRY_PASSWORD \
    SAMPLES_DIR KIND_CLUSTER_NAME KIND_NODE_IMAGE VELA_VERSION VELA_BIN REGISTRY_CA_BUNDLE

fail() { echo "FAIL: $*" >&2; exit 1; }

# No key: the cluster still comes up, and no sample is touched.
out="$(bash "$kind_dir/create-cluster.sh")" || fail "create-cluster.sh needs a key"
[[ "$out" == *"Sample agents skipped"* ]] || fail "missing key not reported"
grep -qE 'create secret|one.yaml' "$tmp/log" && fail "a sample was loaded without a key"

# Key from .env, no registry: the manifests load, and deploy.sh gets the in-cluster one.
echo 'ANTHROPIC_API_KEY="from-dotenv"' > "$tmp/.env"
: > "$tmp/log"
out="$(bash "$kind_dir/create-cluster.sh")" || fail "create-cluster.sh with .env"
[ "$(cat "$tmp/secret")" = "ANTHROPIC_API_KEY=from-dotenv" ] || fail "Secret does not hold the .env key"
grep -qF 'kubectl apply --server-side --force-conflicts -f - ' "$tmp/log" || fail "Secret not applied"
for f in one two; do
    grep -qF "kubectl apply -f $samples/$f.yaml [$kind_dir/substrate.kubeconfig]" "$tmp/log" || fail "$f.yaml not applied to the kind cluster"
    grep -q "kubectl wait -f $samples/$f.yaml " "$tmp/log" || fail "$f.yaml not awaited"
done
[[ "$out" == *"Sample agents loaded"* ]] || fail "success not reported"
grep -q 'kubectl apply -f skills-registry.yaml' "$tmp/log" || fail "in-cluster registry not started"
order="$(grep -nE 'rollout status deployment/registry|^deploy |kubectl wait -f' "$tmp/log" | sed -E 's/^[0-9]+:(kubectl )?(-n skills-registry )?([a-z]+).*/\3/' | uniq | xargs)"
[ "$order" = "rollout deploy wait" ] || fail "expected registry ready, then deploy.sh, then the waits; got: $order"
grep -qx 'deploy key=from-dotenv registry=10.96.0.9:5000/skills push=http://127.0.0.1:23456 github=none' "$tmp/log" ||
    fail "deploy.sh not pointed at the in-cluster registry"
grep '^kubectl' "$tmp/log" | grep -q from-dotenv && fail "the key is on a command line"

# The environment beats .env, and deploy.sh gets the registry but not GITHUB_TOKEN.
: > "$tmp/log"
ANTHROPIC_API_KEY=from-env GITHUB_TOKEN=gh GH_TOKEN=gh SKILLS_REGISTRY=reg SKILLS_REPOSITORY=repo \
    bash "$kind_dir/load-samples.sh" >/dev/null || fail "load-samples.sh"
grep -qx 'deploy key=from-env registry=reg/repo push=none github=none' "$tmp/log" || fail "deploy.sh environment"
grep -q skills-registry "$tmp/log" && fail "in-cluster registry started although SKILLS_REGISTRY is set"

# A SAMPLES_DIR that does not exist, or a key with a line break, stops before any change.
: > "$tmp/log"
if SAMPLES_DIR="$tmp/typo" bash "$kind_dir/load-samples.sh" >/dev/null 2>&1; then fail "a missing SAMPLES_DIR was accepted"; fi
if out="$(ANTHROPIC_API_KEY=$'one\ntwo' bash "$kind_dir/load-samples.sh" 2>&1)"; then fail "a key with a line break was accepted"; fi
[[ "$out" == *two* ]] && fail "part of the key was printed"
[ ! -s "$tmp/log" ] || fail "kubectl ran after a bad setting"

# A relative SAMPLES_DIR is resolved against the caller's directory.
mkdir -p "$tmp/elsewhere/mine"
touch "$tmp/elsewhere/mine/three.yaml"
: > "$tmp/log"
(cd "$tmp/elsewhere" && SAMPLES_DIR=mine bash "$kind_dir/load-samples.sh" >/dev/null) || fail "relative SAMPLES_DIR"
grep -qF "kubectl apply -f $tmp/elsewhere/mine/three.yaml " "$tmp/log" || fail "relative SAMPLES_DIR not resolved"
grep -qF "$samples/" "$tmp/log" && fail "the default samples were loaded although SAMPLES_DIR is set"

# One bad sample fails the run but does not stop the others.
: > "$tmp/log"
if out="$(STUB_BAD=one.yaml bash "$kind_dir/load-samples.sh" 2>&1)"; then fail "a bad sample was not reported"; fi
[[ "$out" == *"samples not loaded: one.yaml"* ]] || fail "bad sample not named"
grep -q "kubectl wait -f $samples/two.yaml " "$tmp/log" || fail "two.yaml not loaded after one.yaml failed"

echo "PASS: create-cluster.sh loads the sample agents, with its own registry for skill images unless one is set"
