#!/bin/bash
# Loads the sample agents in examples/kagent into the cluster made by
# create-cluster.sh, which runs this last. Safe to run again.
#
#   examples/kagent/*.yaml        applied, then awaited until the Application runs
#   examples/kagent/*/deploy.sh   run; it pushes its skill images to SKILLS_REGISTRY, or
#                                 without one to a registry this script runs in the
#                                 cluster (skills-registry.yaml)
#
# Usage: ./load-samples.sh
# Env, or the same names in .env at the catalog root (the environment wins):
#   ANTHROPIC_API_KEY   stored in Secret kagent/kagent-anthropic. Without it no sample
#                       is loaded.
#   SKILLS_REGISTRY, SKILLS_REPOSITORY, SKILL_REGISTRY_USER, SKILL_REGISTRY_PASSWORD
#                       passed to each deploy.sh; set the first two together
#   SAMPLES_DIR         load the samples of another checkout (examples/kagent here)
# GITHUB_TOKEN and GH_TOKEN are withheld from deploy.sh, so that a token in your shell does not give
# the agents write access to GitHub. Run deploy.sh yourself for that.
set -euo pipefail
# Resolve SAMPLES_DIR against the caller's directory, before the cd.
if [ -n "${SAMPLES_DIR:-}" ]; then
    [ -d "$SAMPLES_DIR" ] || { echo "✗ SAMPLES_DIR $SAMPLES_DIR is not a directory" >&2; exit 1; }
    SAMPLES_DIR="$(cd "$SAMPLES_DIR" && pwd)"
fi
cd "$(dirname "$0")"
root="$(cd ../../../.. && pwd)"
samples="${SAMPLES_DIR:-$root/examples/kagent}"

[ -f substrate.kubeconfig ] || { echo "✗ no substrate.kubeconfig here; run create-cluster.sh first" >&2; exit 1; }
export KUBECONFIG="$PWD/substrate.kubeconfig"

for var in ANTHROPIC_API_KEY SKILLS_REGISTRY SKILLS_REPOSITORY SKILL_REGISTRY_USER SKILL_REGISTRY_PASSWORD; do
    if [ -z "${!var:-}" ] && [ -f "$root/.env" ]; then
        value="$(set +u; . "$root/.env" >/dev/null; printf '%s' "${!var:-}")"
        [ -z "$value" ] || export "$var=$value"
    fi
done
if [ -z "${ANTHROPIC_API_KEY:-}" ]; then
    echo "- Sample agents skipped: set ANTHROPIC_API_KEY, or put it in $root/.env, then run $PWD/load-samples.sh"
    exit 0
fi
# kubectl would print the rest of a key with a line break in it as an invalid entry.
case "$ANTHROPIC_API_KEY" in
    *[[:space:]]*) echo "✗ ANTHROPIC_API_KEY contains white space" >&2; exit 1 ;;
esac
export ANTHROPIC_API_KEY

# Through stdin, so the key is never on a command line. Server-side, so it is not
# copied into a last-applied annotation either.
echo "Updating Secret kagent/kagent-anthropic..."
printf 'ANTHROPIC_API_KEY=%s\n' "$ANTHROPIC_API_KEY" |
    kubectl -n kagent create secret generic kagent-anthropic --from-env-file=/dev/stdin --dry-run=client -o yaml |
    kubectl apply --server-side --force-conflicts -f -

failed=""
applied=()
for file in "$samples"/*.yaml; do
    [ -f "$file" ] || continue
    echo "Loading sample $(basename "$file")..."
    if kubectl apply -f "$file"; then applied+=("$file"); else failed="$failed $(basename "$file")"; fi
done

# atelet pulls over plain HTTP only from a private IP address, so the images are named by
# the Service's cluster IP. This machine cannot reach that, so the push goes through a
# port-forward.
start_registry() {
    local log try port=""
    echo "Starting the in-cluster skills registry..."
    kubectl apply -f skills-registry.yaml
    kubectl -n skills-registry rollout status deployment/registry --timeout=180s
    log="$(mktemp)"
    kubectl -n skills-registry port-forward service/registry :5000 >"$log" 2>&1 &
    forward=$!
    trap 'kill "$forward" 2>/dev/null || true' EXIT
    for try in $(seq 1 30); do
        port="$(sed -n 's/^Forwarding from 127.0.0.1:\([0-9]*\) .*/\1/p' "$log")"
        [ -z "$port" ] || break
        sleep 0.5
    done
    rm -f "$log"
    [ -n "$port" ] || { echo "✗ no port-forward to the skills registry" >&2; exit 1; }
    SKILLS_REGISTRY="$(kubectl -n skills-registry get service registry -o jsonpath='{.spec.clusterIP}'):5000"
    export SKILLS_REGISTRY
    export SKILLS_REPOSITORY=skills SKILLS_PUSH_REGISTRY="http://127.0.0.1:$port"
    # The local registry takes no credentials, and push_skill.py sends none over HTTP.
    unset SKILL_REGISTRY_USER SKILL_REGISTRY_PASSWORD
}

for script in "$samples"/*/deploy.sh; do
    [ -f "$script" ] || continue
    name="$(basename "$(dirname "$script")")"
    [ -n "${SKILLS_REGISTRY:-}" ] || start_registry
    echo "Loading sample $name..."
    env -u GITHUB_TOKEN -u GH_TOKEN bash "$script" || failed="$failed $name"
done

# After the deploy scripts, in case a manifest uses an image one of them pushes.
for file in ${applied[@]+"${applied[@]}"}; do
    kubectl wait -f "$file" --for=jsonpath='{.status.status}'=running --timeout=300s ||
        failed="$failed $(basename "$file")"
done

if [ -n "$failed" ]; then
    echo "✗ samples not loaded:$failed. The cluster itself is up; fix them and run $PWD/load-samples.sh" >&2
    exit 1
fi
echo "✓ Sample agents loaded"
