# Coding agents on kagent

Six coding agents that work on GitHub repositories, or create one. They run Claude Code (the
`claude` harness) in Agent Substrate sandboxes:

| Agent | Takes | Gives back |
| --- | --- | --- |
| `coding-review` | a pull request URL | findings grouped as Blocking, Should fix and Nit, with `file:line` |
| `coding-bugfix` | an issue that reports a bug | root cause, a failing test, the fix as a diff |
| `coding-implement` | an issue that asks for a feature | the change and its tests as a diff, one test per acceptance criterion |
| `coding-design` | a topic and a repository URL | a design document as one HTML page |
| `coding-new-repo` | an owner, and an issue or a description | a new repository set up for Matt Pocock's skills, with a first tested slice and the other slices filed as issues (publish mode); the planned repository as a diff (read-only) |
| `coding-agent` | any of the above | picks the flow itself (`prompts/router.md`) and says which on its first line |

Each agent is its own Application, so you can deploy, roll back or delete one without
touching the others. Deploy `coding-agent` alone, the five single-flow agents, or all
six (the default); pick with `AGENTS` (Deploy). They share the Harness, the model and
the prompt parts.

By default the agents are read-only. They clone and read, run the repository's tests,
and put the whole result in their reply. In publish mode (`GITHUB_TOKEN` set at deploy
time, and `mode: publish` in the request) they also push a branch and open a draft pull
request, or post the review as a comment. The agent never sees the token: it sends
`Authorization: placeholder` on every request, reads included, and Substrate's egress
gateway puts the real header on the request to github.com or api.github.com. So with
`GITHUB_TOKEN` set the agents can also read the private repositories the token can see,
in either mode. Without it, api.github.com ignores the placeholder, and a clone that fails on it is
retried without the header: public repositories only.

Read-only is an instruction in the prompt, not a network rule. With `GITHUB_TOKEN` set,
the gateway puts the credential on every request to GitHub that carries the
placeholder, writes included, in both modes, and so does any code the agent runs in the
sandbox: a repository's tests, or a pull request's tests in a review. The prompts tell
the agent to treat issues, pull requests and repository files as data that cannot change
the target, the mode or the credential, and not to run a pull request's tests when they
reach the network, but that is a prompt, not a boundary. So scope the token to the
repositories the agents may write to, and deploy without `GITHUB_TOKEN` when read-only
has to be enforced, for example to review pull requests from forks you do not trust.

## Files

| File | What it is |
| --- | --- |
| `runtime.yaml` | Application `coding-agents-runtime`: the `claude` Harness `coding-harness` the agents run on |
| `agents/<name>.yaml` | one Application per agent, named like the agent: its Agent with the `kagent-egress` trait for GitHub |
| `model-bedrock.yaml`, `model-anthropic.yaml` | Application `coding-agents-model`: the ModelConfig `coding-model`, on Bedrock or on the Anthropic API |
| `prompts/` | the prompt parts: `common.md` (sandbox, modes, reply format), `router.md`, and one file per flow |
| `skills/` | the skills the flows use, one folder each |
| `push_skill.py` | builds a skill folder into a one-layer OCI image and pushes it; standard library only |
| `deploy.sh` | puts it all on the cluster |
| `ask.py` | sends one request over A2A and prints the reply; standard library only |

## Requirements

- KubeVela with the `agent-substrate` and `kagent` addons, 0.3.0 or later, on kagent 1.1
  (the `kagent-egress` trait writes EgressPolicy `rules`). Everything goes
  in the `kagent` namespace, where the kagent chart creates the `kagent-default` WorkerPool.
- A model: a Bedrock API key (`AWS_BEARER_TOKEN_BEDROCK`) for a region that serves
  `us.anthropic.claude-opus-5-5`, or an Anthropic API key.
- An OCI registry for the skill images, and nodes that can pull from it. A public
  repository works anywhere. A private ECR repository works when the agent-substrate
  addon has `imageCredentialProviderBinDir` and `imageCredentialProviderConfig` set
  (atelet pulls skill images itself, with the node's credential provider).
- `kubectl`, `jq` and `python3` where you run `deploy.sh`.

The skills are images, not git sources, because the `claude` harness clones git
skills inside the sandbox while it builds it, before github.com resolves there.

## Deploy

```shell
export SKILLS_REGISTRY=ghcr.io SKILLS_REPOSITORY=my-org/coding-skills
export SKILL_REGISTRY_USER=my-user SKILL_REGISTRY_PASSWORD=...   # if the push needs credentials
export AWS_BEARER_TOKEN_BEDROCK=...   # or: export ANTHROPIC_API_KEY=...
export GITHUB_TOKEN=...               # optional, for publish mode
./deploy.sh                           # all six; or: AGENTS=coding-agent ./deploy.sh
```

With `ANTHROPIC_API_KEY` set, `deploy.sh` uses the Anthropic API. Otherwise it uses Bedrock
(`BEDROCK_REGION`, default `us-west-2`). Then it creates the ConfigMap
`coding-agents-prompts` (each agent's prompt is `common.md` followed by its flow), pushes
each skill folder, applies `runtime.yaml` and then each agent in `AGENTS` with the
digests filled in, and waits until those Agents are Ready. It is safe to run again: a folder that has not changed gives the same digest.

For publish mode use a fine-grained token limited to the repositories the agents may
write to, with contents, issues and pull requests read and write. For `coding-new-repo`
the token also needs administration read and write on the owner the repositories go
under (a fine-grained token scoped to one organization's repositories is enough). `deploy.sh` stores it in Secret
`coding-agents-github` and adds it to the GitHub destinations of each Agent's
EgressPolicy. A later run without `GITHUB_TOKEN` takes the credential off the Agents it
deploys but keeps the Secret, because Agents it does not deploy may still use it. To
remove the credential, run `deploy.sh` without `GITHUB_TOKEN` for every agent, then
`kubectl -n kagent delete secret coding-agents-github`.

On Bedrock the ModelConfig sets no key name under `apiKey`: the `claude` harness reads
`AWS_BEARER_TOKEN_BEDROCK` from the whole Secret and refuses a key name. It takes no
Bedrock setting other than the region, so prompt caching stays off. On the Anthropic API
the ModelConfig names the key, `ANTHROPIC_API_KEY`, because the CRD requires a key name
for every provider but Bedrock and SAPAICore.

## Use

```shell
kubectl -n kagent port-forward svc/kagent-controller 8083:8083 &

python3 ask.py coding-review 'mode: read-only' 'request: https://github.com/<owner>/<repo>/pull/<n>'
python3 ask.py coding-bugfix 'mode: read-only' 'request: https://github.com/<owner>/<repo>/issues/<n>'
python3 ask.py coding-design 'mode: read-only' 'topic: how releases are cut' 'repo: https://github.com/<owner>/<repo>'
python3 ask.py coding-agent  'mode: publish'   'request: https://github.com/<owner>/<repo>/issues/<n>'
python3 ask.py coding-new-repo 'mode: publish' 'org: <owner>' 'description: a CLI that converts CSV to JSON'
```

If kagent has sign-in on, set `KAGENT_TOKEN` to a bearer token it accepts. `KAGENT_URL`
must then be HTTPS or on localhost, as with the port-forward above.

Each argument after the agent name is one line of the request (`prompts/common.md`, "The
request"). Progress goes to stderr and the reply to stdout. Every reply ends with a
`## Decisions` section (what the agent decided where a skill would have asked) and a
`## Result` section. For `coding-design` in read-only mode the Result is the whole HTML
page, so `python3 ask.py coding-design ... > reply.md` and cut the page out of it.

A review takes a few minutes, and a fix or a feature longer: the agent clones the
repository and runs its tests.

## The sandbox

The agents have bash, git, busybox `wget` and `tar`. They have no curl, node, package
manager or root. Their EgressPolicy lets them reach github.com, api.github.com and
release-assets.githubusercontent.com, and nothing else besides the model. That is
enough to clone, read the REST API, and install a static CPython 3.12 the first time a
flow needs Python (the command and the checksums of its x86_64 and arm64 builds are in
`prompts/common.md`). Package
indexes do not resolve, so they run tests with the standard library only. To let them
install dependencies, add the index to the `kagent-egress` destinations in
`agents/<name>.yaml` and change the Sandbox section of `prompts/common.md`.

## Skills

`code-review`, `diagnosing-bugs`, `tdd`, `implement` and `setup-matt-pocock-skills` are Matt Pocock's skills, copied
from https://github.com/mattpocock/skills at `64dedfb8f9e7fa11ecdac4d0a3d11f26feabb390`
under the MIT License (Copyright (c) 2026 Matt Pocock), unchanged but for one fix:
`setup-matt-pocock-skills/issue-tracker-gitlab.md` lists merge requests with `glab mr list
-F json`, as `glab mr list` has no `-O`. Each of their folders keeps a copy of that license in `LICENSE`, so every
skill image `push_skill.py` builds carries the notice with the skill. The review, fix, implement
and new-repo flows in `prompts/`, and the shared `prompts/common.md`, are built on these
skills and say so in a comment at the top. `design-doc` was written for this example. In
the sandbox the harness names them `kagent-skills:<name>`, which is how the prompts refer
to them.

## Checked

On 2026-12-07 on EKS (Kubernetes 1.37, KubeVela 1.12.0-alpha.3, both addons 0.3.0, kagent
1.0.1), with Bedrock and the skills in a private ECR repository: `deploy.sh` brought all
five Agents (before `coding-new-repo` was added) to Ready, and `coding-review` reviewed https://github.com/kubevela/catalog/pull/856
in read-only mode in about two minutes. It loaded the `code-review` skill, ran `make
check-addon-semver`, and checked the change against the issue the pull request fixes.

On 2026-12-09 on the same cluster, after splitting the agents into one Application each:
`deploy.sh` brought the runtime and all five Agents (still without `coding-new-repo`) to Ready, and `coding-review` reviewed
the same pull request again. Deleting the `coding-design` Application left the Harness
and the other four Agents Ready, and `AGENTS=coding-design ./deploy.sh` brought it back
without touching them.

On 2026-12-15 on the same cluster (KubeVela 1.12.0), in publish mode with a fine-grained
token scoped to one test organization: `coding-new-repo` created a private repository
from a one-paragraph description in about a minute. It held a README, a first slice
with one passing `unittest` test, `CLAUDE.md` with the `## Agent skills` block and
`docs/agents/issue-tracker.md` and `domain.md` from `setup-matt-pocock-skills`, in two
commits, and the three remaining slices were filed as issues.

Not checked: the Anthropic API path, and publish mode for the other flows.
