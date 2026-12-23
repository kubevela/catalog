#!/usr/bin/env bash
# Deploy the coding agents (README.md). Re-runnable: each run pushes the skills again
# (same folder, same digest), refreshes the Secrets and the prompts, and applies the
# model, the runtime (the Harness) and one Application per agent.
#
#   SKILLS_REGISTRY=ghcr.io SKILLS_REPOSITORY=my-org/coding-skills ./deploy.sh
#
# Model, picked by what is set:
#   ANTHROPIC_API_KEY          the Anthropic API (model-anthropic.yaml)
#   AWS_BEARER_TOKEN_BEDROCK   otherwise, Amazon Bedrock (model-bedrock.yaml, the
#                              default); BEDROCK_REGION overrides its us-west-2
# Skills:
#   SKILLS_REGISTRY, SKILLS_REPOSITORY   where push_skill.py pushes the skill images;
#                              the cluster's nodes have to be able to pull from there
#   SKILL_REGISTRY_USER, SKILL_REGISTRY_PASSWORD   push credentials, if it needs any
#   SKILLS_PUSH_REGISTRY       the same registry as this machine reaches it, if not as
#                              SKILLS_REGISTRY, e.g. http://127.0.0.1:5001 for a port-forward
# Agents:
#   AGENTS                     which agents/<name>.yaml to deploy, separated by spaces;
#                              default all six, e.g. AGENTS=coding-agent for the one-agent
#                              shape or AGENTS="coding-review coding-bugfix"
# Publish mode (optional):
#   GITHUB_TOKEN               a token that may push branches and open pull requests (and,
#                              for coding-new-repo, create repositories);
#                              without it the agents can only read public repositories
#
# Needs kubectl (context on the target cluster), jq and python3. No credential is
# printed or passed on a command line.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NS=kagent
: "${SKILLS_REGISTRY:?set SKILLS_REGISTRY, for example ghcr.io}"
: "${SKILLS_REPOSITORY:?set SKILLS_REPOSITORY, for example my-org/coding-skills}"

step() { printf '\n== %s\n' "$1"; }

read -r -a agents <<<"${AGENTS:-coding-agent coding-review coding-bugfix coding-implement coding-design coding-new-repo}"
(( ${#agents[@]} )) || { echo "AGENTS is empty" >&2; exit 1; }
for agent in "${agents[@]}"; do
  [[ -f "$HERE/agents/$agent.yaml" ]] || { echo "AGENTS: no agents/$agent.yaml" >&2; exit 1; }
done

# secret NAME VARIABLE|KEY=VARIABLE...: create or update Secret NAME, each key holding the
# value of an environment variable (named like the key unless KEY= says otherwise). The
# values go through stdin, never the command line.
secret() {
  local name="$1" pair var
  shift
  for pair in "$@"; do
    var="${pair#*=}"
    printf '%s=%s\n' "${pair%%=*}" "${!var}"
  done | kubectl -n "$NS" create secret generic "$name" --from-env-file=/dev/stdin --dry-run=client -o yaml |
    kubectl apply -f - >/dev/null
  echo "Secret $name updated"
}

# render FILE: the file as JSON, so jq can fill it in before kubectl applies it.
render() { kubectl create --dry-run=client -o json -f "$1"; }

step "Model"
if [[ -n "${ANTHROPIC_API_KEY:-}" ]]; then
  echo "Anthropic API (ANTHROPIC_API_KEY is set)"
  secret coding-agents-anthropic ANTHROPIC_API_KEY
  render "$HERE/model-anthropic.yaml" | kubectl apply -f -
elif [[ -n "${AWS_BEARER_TOKEN_BEDROCK:-}" ]]; then
  echo "Amazon Bedrock in ${BEDROCK_REGION:-us-west-2}"
  secret coding-agents-bedrock AWS_BEARER_TOKEN_BEDROCK
  render "$HERE/model-bedrock.yaml" |
    jq --arg region "${BEDROCK_REGION:-us-west-2}" '.spec.components[0].properties.bedrock.region = $region' |
    kubectl apply -f -
else
  echo "Set AWS_BEARER_TOKEN_BEDROCK (a Bedrock API key) or ANTHROPIC_API_KEY." >&2
  exit 1
fi

step "Prompts"
# Every agent's prompt is common.md plus its flow; coding-agent gets every flow and
# router.md, which picks one.
# Plain assignments, so a missing part stops the script instead of shortening a prompt.
part() { cat "$HERE/prompts/common.md" || return 1; for p in "$@"; do printf '\n'; cat "$HERE/prompts/$p.md" || return 1; done; }
coder="$(part router review bugfix implement design new-repo)"
review="$(part review)"
bugfix="$(part bugfix)"
implement="$(part implement)"
design="$(part design)"
new_repo="$(part new-repo)"
kubectl -n "$NS" create configmap coding-agents-prompts \
  --from-literal=coder="$coder" --from-literal=review="$review" --from-literal=bugfix="$bugfix" \
  --from-literal=implement="$implement" --from-literal=design="$design" --from-literal=new-repo="$new_repo" \
  --dry-run=client -o yaml | kubectl apply --server-side -f -

step "Skills -> $SKILLS_REGISTRY/$SKILLS_REPOSITORY"
# The claude harness clones git skills inside the sandbox before github.com resolves
# there, so it takes skills only as OCI images, which the node pulls.
digests='{}'
for dir in "$HERE"/skills/*/; do
  skill="$(basename "$dir")"
  digest="$(python3 "$HERE/push_skill.py" "$dir" "${SKILLS_PUSH_REGISTRY:-$SKILLS_REGISTRY}" "$SKILLS_REPOSITORY" "$skill")"
  echo "$skill $digest"
  digests="$(jq -c --arg s "$skill" --arg d "$digest" '.[$s] = $d' <<<"$digests")"
done

step "GitHub credential"
publish=false
if [[ -n "${GITHUB_TOKEN:-}" ]]; then
  # The egress gateway replaces the agent's "Authorization: placeholder" header with
  # these: Basic for git over HTTPS on github.com, Bearer for api.github.com.
  GIT_AUTH="Basic $(printf 'x-access-token:%s' "$GITHUB_TOKEN" | base64 | tr -d '\n')"
  API_AUTH="Bearer $GITHUB_TOKEN"
  secret coding-agents-github git=GIT_AUTH api=API_AUTH
  unset GIT_AUTH API_AUTH
  publish=true
  echo "publish mode available"
else
  echo "GITHUB_TOKEN is not set: read-only mode, public repositories only"
  if kubectl -n "$NS" get secret coding-agents-github >/dev/null 2>&1; then
    echo "Secret coding-agents-github from an earlier run still holds a GitHub token. README, Deploy, says how to remove it."
  fi
fi

step "Agents"
# fill: an agent Application as JSON, with its skill digests and, in publish mode, the
# GitHub credential on its egress destinations.
fill() {
  jq --arg image "$SKILLS_REGISTRY/$SKILLS_REPOSITORY" --argjson digests "$digests" --argjson publish "$publish" '
    {"https://github.com": "git", "https://api.github.com": "api"} as $auth
    | .spec.components |= map(
        if .type == "kagent-agent" then
          .properties.skills |= map(.oci = "\($image)@\($digests[.name] // error("no skills/\(.name)"))")
          | if $publish then
              .traits |= map(if .type == "kagent-egress" then
                .properties.destinations |= map(if $auth[.origin] then
                  . + {secret: {name: "coding-agents-github", key: $auth[.origin]}} else . end)
              else . end)
            else . end
        else . end)'
}

# The runtime first: an agent applied before its Harness exists stays not Ready until the
# Harness appears.
render "$HERE/runtime.yaml" | kubectl apply -f -
for agent in "${agents[@]}"; do
  render "$HERE/agents/$agent.yaml" | fill | kubectl apply -f -
done

kubectl -n "$NS" wait application/coding-agents-model --for=jsonpath='{.status.status}'=running --timeout=300s
kubectl -n "$NS" wait application/coding-agents-runtime --for=jsonpath='{.status.status}'=running --timeout=900s
kubectl -n "$NS" wait "${agents[@]/#/application/}" --for=jsonpath='{.status.status}'=running --timeout=900s
kubectl -n "$NS" wait "${agents[@]/#/agent/}" --for=condition=Ready --timeout=900s

step "Done"
cat <<'MSG'
Ask an agent (README.md, "Use"):
  kubectl -n kagent port-forward svc/kagent-controller 8083:8083 &
  python3 ask.py coding-review 'mode: read-only' 'request: https://github.com/<owner>/<repo>/pull/<n>'
MSG
