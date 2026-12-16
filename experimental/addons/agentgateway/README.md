# agentgateway

[agentgateway](https://agentgateway.dev) is a gateway for AI traffic. It sits between your agents and the things they call: MCP tool servers, LLM providers and other agents. It is configured through the Kubernetes Gateway API.

This addon installs agentgateway 1.7.0 and a crate of definitions, so you can run and control all of that from a KubeVela Application.

## Why you would want it

Without a gateway, every agent and every app talks to tools and models directly. That causes the same problems on every team:

| Problem | What the gateway does about it |
| --- | --- |
| Each agent is configured with a different list of MCP server addresses | One address. Every MCP server is a path on it |
| An MCP server exposes twenty tools, and an agent should use three | Hides the rest, and refuses calls to them |
| Every app holds its own copy of the model provider's API key | The key lives in one Secret. Apps call the gateway and never see it |
| Nobody knows, or limits, how many tokens are being spent | Caps tokens or requests per period, for everyone or per caller |
| Prompts carry data that must not leave the company | Refuses prompts that match a pattern or contain personal data |
| Anyone who can reach a tool or a model can use it | Signs callers in with your identity provider or with API keys, and lets only the right groups through |
| Every app picks its own model, usually the most expensive one | Apps ask for one name, and the gateway picks the real model by rule, by cost tier or by asking a decision service |

## What you get

| Definition | Kind | In one line |
| --- | --- | --- |
| [`gateway`](#gateway) | component | The entry point agents and apps talk to |
| [`mcp-route`](#mcp-route) | trait | Puts an MCP server you run on a gateway |
| [`mcp-backend`](#mcp-backend) | component | One endpoint in front of MCP servers that already exist, inside or outside the cluster |
| [`tool-access`](#tool-access) | trait | Chooses which MCP tools are visible |
| [`llm-backend`](#llm-backend) | component | An LLM provider on a gateway, with its key kept in a Secret |
| [`usage-limit`](#usage-limit) | trait | Caps tokens or requests to a model per period: the cost control |
| [`prompt-guard`](#prompt-guard) | trait | Refuses or masks sensitive content going to and from a model |
| [`sign-in`](#sign-in) | trait | Makes callers sign in with your OIDC identity provider |
| [`api-keys`](#api-keys) | trait | Makes callers present an API key, one per agent |
| [`caller-access`](#caller-access) | trait | Lets only some groups, users or keys call an endpoint |
| [`external-auth`](#external-auth) | trait | Asks your own policy service, such as OPA, about each request |
| [`model`](#model) | component | One model that clients ask the gateway for by name |
| [`model-router`](#model-router) | component | One name for clients, behind which the gateway picks the real model |
| [`vela-mcp`](#vela-mcp) | component | KubeVela's own MCP server, so agents can inspect Applications |

Everything except `vela-mcp` is generic: it works with any MCP server and any supported provider.

**Every control is optional.** A gateway with one endpoint and no traits works. Add sign-in, access rules, limits and routing one at a time, when you need them. No trait needs another, with one exception: rules about who the caller is need `sign-in` or `api-keys`, so there is a caller to look at.

**Contents**

- [Before you install](#before-you-install) and [Install](#install)
- [How the pieces fit](#how-the-pieces-fit) and [Security: read this first](#security-read-this-first)
- [Golden paths](#golden-paths)
- [The levers](#the-levers) and [Who sets what](#who-sets-what)
- [How callers sign in](#how-callers-sign-in): people, agents, SPIFFE, and notes for Okta, Auth0, Entra and Keycloak
- [Reference](#reference), one section per definition
- [Connecting a client](#connecting-a-client)
- [Checking that it works](#checking-that-it-works)
- [Good to know](#good-to-know), [Versions](#versions) and [Removing and upgrading](#removing-and-upgrading)
- [Not covered yet](#not-covered-yet) and [What was tested](#what-was-tested)

## Before you install

- **KubeVela v1.12.0-alpha.3 or later**, with the `EnableAddonComponent` and `EnableCrateComponent` feature gates on. The definitions ship as a crate, which needs both.
- **The Gateway API CRDs.** The addon does not install them, because other gateways on the cluster share them. Install them once:

  ```shell
  kubectl apply --server-side -f https://github.com/kubernetes-sigs/gateway-api/releases/download/v1.6.3/standard-install.yaml
  ```

  Without them the install stops and names the CRDs that are missing. Nothing else is installed until they exist.
- **Optional: SPIRE**, only if in-cluster agents will sign in with SPIFFE. The `spire` addon installs it; see [An agent that runs in the cluster](#an-agent-that-runs-in-the-cluster-with-spiffe-and-spire).

## Install

Install the addon as a component, so its crate is installed with it:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: agentgateway
  namespace: vela-system
spec:
  components:
    - name: agentgateway
      type: addon
      properties:
        registry: experimental
        version: 0.1.0
```

`vela addon enable agentgateway` installs the gateway but not the crate, so the definitions below are missing after it.

### Addon parameters

| Name | Default | Description |
| --- | --- | --- |
| `namespace` | `agentgateway-system` | Namespace the agentgateway controller is installed into |
| `version` | `v1.7.0` | Version of agentgateway, which is also the version of its two Helm charts |
| `values` | | Extra Helm values for the agentgateway controller chart |
| `clusters` | every cluster | Clusters to install agentgateway on |

With `type: addon`, set them under `properties.properties`.

## How the pieces fit

```mermaid
flowchart LR
    C["Agent, IDE or app"] --> G["gateway"]
    G -- "/mcp/<namespace>/<name>" --> M["mcp-route or mcp-backend"]
    G -- "/llm/<namespace>/<name>" --> L["llm-backend"]
    M --> S1["Your MCP servers"]
    M --> S2["vela-mcp"]
    L --> P["LLM provider"]
    G -- "/v1, by model name" --> R["model-router"]
    R --> MO["model"]
    MO --> P
    A["sign-in, api-keys, external-auth"] -. "who is calling" .-> G
    CA["caller-access"] -. "who may call" .-> M
    T["tool-access"] -. "hides tools" .-> M
    U["usage-limit"] -. "caps tokens" .-> L
    PG["prompt-guard"] -. "checks content" .-> L
```

- A **gateway** is the one address clients talk to.
- An **MCP endpoint** on it is made by `mcp-route` or `mcp-backend`.
- A **model endpoint** on it is made by `llm-backend`.
- The **traits** are the controls. You add them to a gateway or to an endpoint.

**Two ways to serve models.** Pick either, or use both on one gateway.

| | `llm-backend` | `model` and `model-router` |
| --- | --- | --- |
| Clients call | `/llm/<namespace>/<name>`, one path per provider | `/v1/chat/completions`, and name the model in the request |
| Good for | One provider behind one path, with its own limits and prompt guard | Many models behind one API, and choosing between them per request |
| Needs | Nothing extra | `models: true` on the gateway |

The crate is `agentgateway`, and its API line is `v1alpha1`, the same as agentgateway's own API. Use a definition as `agentgateway/v1alpha1/<name>`.

## Security: read this first

A gateway holds provider keys and reaches your tools, so the defaults lean safe. This is what they are, and what they do not cover.

**What is safe by default**

- **A gateway is reachable only inside the cluster.** Set `exposure: External` to get an outside address, and add `sign-in` or `api-keys` first.
- **Controls on a gateway cannot be replaced by a team.** `sign-in`, `api-keys`, `external-auth` and a gateway-wide `usage-limit` win over the same control on an endpoint. Set `enforce: false` to turn one into a default that endpoints may replace.
- **A team's access rule can only narrow.** A caller must pass the gateway's `caller-access` and the endpoint's. An endpoint cannot let in someone the gateway refuses.
- **Teams on a shared gateway stay in their own space.** An endpoint from another namespace is served under `/mcp/<its namespace>/` or `/llm/<its namespace>/`, and a model is named `<its namespace>/<name>`. Asking for anything else is refused when the Application is applied.
- **Values cannot change a rule.** Group names, subjects, tool names and claim names are written into rules as quoted strings.
- **`sign-in` needs an audience.** Otherwise a token your identity provider issued for some other application would get in. `anyAudience: true` is the explicit way out.
- **`vela-mcp` accepts connections only from gateway proxies**, through a NetworkPolicy.
- **The SPIFFE listener is mutual TLS.** A caller without a certificate from the trust domain cannot connect.

**What you still have to do**

- **Sign-in is not on until you add it.** A gateway without `sign-in` or `api-keys` serves anyone who can reach it, and adds your provider key to their requests.
- **Traffic is plain HTTP unless you set `tlsSecret`.**
- **Choose who may attach.** Prefer `allowNamespaces` over `allowRoutesFrom: All`.
- **An MCP server outside the cluster is called over plain HTTP unless you set `tls: true`** on it.
- **A team can point an endpoint at any host** the gateway can reach, with `host` on `mcp-backend` and `llm-backend`, or `url` on a decision service.
- **These guards live in the definitions.** Someone who can create agentgateway or Gateway API resources directly, without an Application, is not bound by them. Limit that with Kubernetes RBAC.
- **NetworkPolicy needs a cluster network that enforces it.**

## Golden paths

Each path is the short, supported way to do one common job. They build on each other: path 1 is done once by the platform team, and the rest are done by application teams.

### 1. Platform team: one shared gateway

Do this once per cluster, or once per environment. Name the namespaces that may attach endpoints, and make callers sign in from the start.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: ai-gateway
  namespace: platform
spec:
  components:
    - name: ai-gateway
      type: agentgateway/v1alpha1/gateway
      properties:
        allowNamespaces: ["platform", "payments", "support"]
      traits:
        - type: agentgateway/v1alpha1/sign-in
          properties:
            issuer: https://id.example.com/realms/acme
            jwksUrl: https://id.example.com/realms/acme/protocol/openid-connect/certs
            audiences: ["ai-gateway"]
```

Teams then refer to it as `gateway: {name: ai-gateway, namespace: platform}`. Their endpoints need a token, and they cannot switch that off.

The gateway is reachable inside the cluster at `http://ai-gateway.platform:8080`. A team that wants its own gateway adds the same component to its own Application.

### 2. You run an MCP server: put it on the gateway

Your server is a normal component. Two traits put it on the gateway and choose its tools.

```yaml
components:
  - name: docs-search
    type: webservice
    properties:
      image: acme/docs-mcp:1.4
      ports:
        - port: 8080
          expose: true
    traits:
      - type: agentgateway/v1alpha1/mcp-route
        properties:
          gateway: {name: ai-gateway, namespace: platform}
          port: 8080
      - type: agentgateway/v1alpha1/tool-access
        properties:
          allow: ["search", "get_page"]
```

Agents connect to `/mcp/<your namespace>/docs-search` on the gateway. The server ships, scales and rolls back with the rest of your Application.

### 3. The MCP server already exists: front it

Use `mcp-backend` when you do not deploy the server yourself. It covers three cases.

**A Service already in the cluster:**

```yaml
  - name: tickets
    type: agentgateway/v1alpha1/mcp-backend
    properties:
      gateway: {name: ai-gateway, namespace: platform}
      servers:
        - name: tickets
          service: tickets-mcp
          port: 8080
```

**A server hosted outside the cluster**, such as a vendor's:

```yaml
      servers:
        - name: issues
          host: mcp.issues.example.com
          port: 443
          tls: true
          authSecret: issues-token
```

**Several servers behind one address**, so an agent is configured once and sees every tool:

```yaml
  - name: tools
    type: agentgateway/v1alpha1/mcp-backend
    properties:
      gateway: {name: ai-gateway, namespace: platform}
      servers:
        - {name: docs, service: docs-search, port: 8080}
        - {name: tickets, service: tickets-mcp, port: 8080}
        - {name: issues, host: mcp.issues.example.com, port: 443, tls: true}
    traits:
      - type: agentgateway/v1alpha1/tool-access
        properties:
          allow: ["search"]
          expressions:
            - 'mcp.tool.target == "issues" && mcp.tool.name == "create"'
```

Agents connect to `/mcp/<your namespace>/tools` and see each tool as `<server>_<tool>`.

### 4. A model for your apps: key in one place, spend capped, prompts checked

Create the Secret once. The key must be under `Authorization`:

```shell
kubectl create secret generic openai-key --from-literal=Authorization=<your key>
```

```yaml
components:
  - name: openai
    type: agentgateway/v1alpha1/llm-backend
    properties:
      gateway: {name: ai-gateway, namespace: platform}
      provider: OpenAI
      apiKeySecret: openai-key
    traits:
      - type: agentgateway/v1alpha1/usage-limit
        properties:
          tokens: 200000
          per: Hours
      - type: agentgateway/v1alpha1/prompt-guard
        properties:
          refusePersonalData: ["CreditCard", "Ssn"]
          refuse: ["(?i)project-atlas"]
```

Apps send OpenAI chat requests to `/llm/<your namespace>/openai` on the gateway. They hold no key, they cannot spend past the cap, and guarded prompts never reach the provider.

For a model you host yourself, set `host` and `port` in place of `apiKeySecret`; see [llm-backend](#llm-backend).

### 5. Let agents inspect KubeVela itself

`vela-mcp` runs KubeVela's own MCP server. Add the same two traits as any other MCP server, and allow only the tools that read:

```yaml
components:
  - name: kubevela
    type: agentgateway/v1alpha1/vela-mcp
    properties:
      serviceAccount: vela-mcp
    traits:
      - type: agentgateway/v1alpha1/mcp-route
        properties:
          gateway: {name: ai-gateway, namespace: platform}
          port: 3000
      - type: agentgateway/v1alpha1/tool-access
        properties:
          allow: ["list_applications", "get_application", "explain_application", "diagnose_application"]
```

An agent can then ask "why is the orders app unhealthy?" and get KubeVela's own answer.

### 6. Sign callers in, and open each endpoint to the right groups

The platform team adds `sign-in` to the shared gateway once, as in path 1. Every endpoint on it then needs a token from your identity provider, and a team cannot replace that with its own.

```yaml
components:
  - name: ai-gateway
    type: agentgateway/v1alpha1/gateway
    properties:
      allowNamespaces: ["platform", "payments", "support"]
    traits:
      - type: agentgateway/v1alpha1/sign-in
        properties:
          issuer: https://id.example.com/realms/acme
          jwksUrl: https://id.example.com/realms/acme/protocol/openid-connect/certs
          audiences: ["ai-gateway"]
```

An application team then says who may use its endpoint. No identity provider settings are needed on their side:

```yaml
    traits:
      - type: agentgateway/v1alpha1/mcp-route
        properties:
          gateway: {name: ai-gateway, namespace: platform}
          port: 8080
      - type: agentgateway/v1alpha1/caller-access
        properties:
          groups: ["payments"]
```

Callers without a token get `401`. Callers outside the group get `403`. If the gateway has its own `caller-access`, a caller must pass both.

### 7. Give each agent a key and its own budget

When agents have no user behind them, give each one an API key. Keys live in a Secret, one entry per agent, and each can carry details such as a group:

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: agent-keys
stringData:
  support-bot: |
    {"key": "<a long random key>", "metadata": {"group": "support", "agent": "support-bot"}}
```

```yaml
# on the gateway
    traits:
      - type: agentgateway/v1alpha1/api-keys
        properties:
          secret: agent-keys
# on a model endpoint
    traits:
      - type: agentgateway/v1alpha1/usage-limit
        properties:
          tokens: 100000
          per: Hours
          perCaller: apiKey.agent
```

Each agent now has its own 100,000 tokens an hour. One agent running wild cannot spend another's share.

### 8. One model name for apps, and the gateway picks the real model

Turn on `models` on the gateway, describe the real models once, and put a router in front of them. Apps ask for `auto` and never change when you change what is behind it.

```yaml
components:
  - name: small
    type: agentgateway/v1alpha1/model
    properties:
      gateway: {name: ai-gateway}
      provider: OpenAI
      upstreamModel: gpt-4o-mini
      apiKeySecret: openai-key
      internal: true
  - name: large
    type: agentgateway/v1alpha1/model
    properties:
      gateway: {name: ai-gateway}
      provider: OpenAI
      upstreamModel: gpt-4o
      apiKeySecret: openai-key
      internal: true
  - name: auto
    type: agentgateway/v1alpha1/model-router
    properties:
      gateway: {name: ai-gateway}
      tiers:
        - when: 'default(llmRequest.max_tokens, 1024) <= 1024'
          model: small
        - model: large
```

A router picks in one of four ways. Use the one that fits:

| Way | Set | Use it to |
| --- | --- | --- |
| Rules | `tiers` | Send cheap requests to a cheap model, or premium users to a better one |
| Order of preference | `failover` | Keep working when a provider is down |
| Shares | `split` | Try a new model on part of the traffic |
| Ask a service | `decisionService` | Let a decision model, such as a router built on Jev, choose per request |

### 9. Decide with your own policy engine

When a rule in the gateway is not enough, `external-auth` asks a service you run, such as Open Policy Agent, about every request:

```yaml
    traits:
      - type: agentgateway/v1alpha1/external-auth
        properties:
          service: {name: opa, port: 9191}
```

[`examples/external-auth.yaml`](examples/external-auth.yaml) deploys OPA with a small policy to start from.

## The levers

What you can control, and where.

| You want to | Use | Set |
| --- | --- | --- |
| **Cap what a model costs** | `usage-limit` on an `llm-backend` | `tokens` and `per` |
| Cap how many calls a model gets | `usage-limit` on an `llm-backend` | `requests`, `burst` and `per` |
| Make every app use a cheaper model | `llm-backend` | `model`, which overrides what the client asks for |
| Keep provider keys out of apps | `llm-backend` | `apiKeySecret` |
| Use your own hosted model | `llm-backend` | `host`, `port`, `serverPath` |
| Choose which tools an agent sees | `tool-access` | `allow` |
| Different tools for different servers or users | `tool-access` | `expressions` |
| Keep sensitive data out of prompts | `prompt-guard` | `refuse`, `refusePersonalData` |
| Mask personal data in replies | `prompt-guard` | `maskInReplies` |
| Share one gateway, or give a team its own | `gateway` | `allowRoutesFrom` |
| Serve HTTPS | `gateway` | `tlsSecret` |
| **Make callers sign in** | `sign-in` on a gateway or one endpoint | `issuer`, `jwksUrl` |
| Let MCP clients log users in by themselves | `sign-in` with `mcp`, and `signInFlow` on the endpoint | `mcp.provider` |
| Identify agents without an identity provider | `api-keys` | `secret` |
| **Open an endpoint only to some groups** | `caller-access` | `groups`, `subjects`, `keyGroups` |
| Let an agent in by its client ID | `caller-access` | `clients` |
| **Let in-cluster agents in with no secret at all** | `gateway` and `caller-access` | `spiffe` and `workloads` |
| Decide with OPA or another policy service | `external-auth` | `service` |
| **Give each agent or user its own cap** | `usage-limit` | `perCaller`, such as `jwt.sub` or `apiKey.agent` |
| Cap everything on a gateway at once | `usage-limit` | `gateway` |
| **Send cheap requests to a cheap model** | `model-router` | `tiers` |
| Give some groups a better model | `model-router` | `tiers` with a rule such as `"payments" in jwt.groups` |
| Keep working when a provider fails | `model-router` | `failover` |
| Try a new model on part of the traffic | `model-router` | `split` |
| Let a decision model choose per request | `model-router` | `decisionService` |
| Say who may use a model | `model` | `allowIf` |

**How the token cap behaves.** The gateway learns how many tokens a call used only when the reply comes back. So the call that crosses the cap is served, and the calls after it are refused with `429` until the period ends. Treat the cap as a ceiling you will slightly overshoot, not an exact budget.

**Caps are in tokens and requests, not money.** To cap spend, work out the token count your budget buys and cap that, per agent or per user with `perCaller`.

**Caps are counted by each gateway pod.** agentgateway documents these limits as kept by each proxy on its own, so a gateway with three replicas can allow up to three times the cap. This was tested with one replica only.

## Who sets what

The left column wins: a control on the gateway cannot be replaced from an endpoint unless the platform team sets `enforce: false`. Who may create a gateway at all is for Kubernetes RBAC and KubeVela's own permissions to decide.

| Platform team, once, on the gateway | Application team, on its own endpoint |
| --- | --- |
| The `gateway` itself | `mcp-route`, `mcp-backend`, `llm-backend` |
| `sign-in`: which identity provider and audience | `caller-access`: which groups may call |
| `api-keys`: where agents' keys live | `tool-access`: which tools are visible |
| `external-auth`: the policy service | `usage-limit` and `prompt-guard` for its own endpoint |
| `usage-limit` with `gateway`: a default cap for everyone | |
| `model` and `model-router`: which models exist and how they are chosen | |
| `spiffe` on the gateway: a listener for in-cluster workloads | `workloads` in `caller-access`: which workloads may call |

Sign-in is the clearest case. Set once on the gateway, every endpoint inherits it, and teams only write rules such as "group `payments` may call this".

## How callers sign in

`sign-in` on the gateway checks a token. This section is about the other half: how each kind of caller gets one. It works the same with Okta, Auth0, Microsoft Entra, Keycloak or any other OIDC identity provider.

### Four kinds of caller

| Caller | How it gets a token | How you let it in |
| --- | --- | --- |
| **A person**, using an IDE or an MCP client | The client logs them in through the browser. Set `mcp` on `sign-in` so MCP clients can do this by themselves | `caller-access` with `groups` |
| **An agent or service acting as itself** | It has its own client ID and secret in the identity provider, and trades them for a token. This is the "client credentials" flow | `caller-access` with `clients` |
| **An agent acting for a person** | It passes on the token the person signed in with | `caller-access` with `groups`, as for the person |
| **An agent that runs in the cluster** | It needs no token. SPIRE gives its pod a certificate, and it connects with that | `caller-access` with `workloads` |

Agents with no place in your identity provider can use [`api-keys`](#api-keys) instead. That is simpler, but the keys do not expire by themselves.

### An agent that signs in as itself

**1. Register the agent in your identity provider.** Create one application per agent, of the kind your provider calls a service, machine-to-machine or API application. You get a client ID and a client secret. Give it access to the audience the gateway expects.

**2. Give the agent its ID and secret.** Keep the secret in a Kubernetes Secret and pass both as environment variables.

**3. The agent asks the identity provider for a token.** The address is `token_endpoint` in the provider's `/.well-known/openid-configuration` document.

```shell
curl https://id.example.com/realms/acme/protocol/openid-connect/token \
  -d grant_type=client_credentials \
  -d client_id=support-bot \
  -d client_secret=<the secret>
```

The answer holds an `access_token`. Some providers also want `-d audience=<your audience>` or `-d scope=<a scope>`; see the notes below.

**4. The agent sends the token to the gateway**, on every request:

```shell
curl http://ai-gateway.platform:8080/v1/chat/completions \
  -H "authorization: Bearer <the access token>" \
  -H 'content-type: application/json' \
  -d '{"model": "auto", "messages": [{"role": "user", "content": "hello"}]}'
```

**5. The agent asks for a new token before the old one expires.** A token lives for minutes, not days. The gateway answers `401` to an expired one, after a short allowance for clocks that disagree: in testing a token was still accepted 20 seconds after it expired and refused at 90. Most OAuth libraries fetch a new token for you.

### What an agent's token looks like

It is not like a person's token, and rules written for people do not match it.

| | A person's token | An agent's token |
| --- | --- | --- |
| `groups` | The person's groups, if the provider is set to include them | None |
| `sub` | The person | The agent's client ID, or an ID the provider made up for it |
| Client ID claim | The app the person used | The agent's own client ID |

So an endpoint opened with `groups` refuses every agent. Name agents with `clients`:

```yaml
    traits:
      - type: agentgateway/v1alpha1/caller-access
        properties:
          groups: ["payments"]        # people
          clients: ["support-bot"]    # agents
```

And give each agent its own cap by the same claim:

```yaml
      - type: agentgateway/v1alpha1/usage-limit
        properties:
          requests: 100
          perCaller: jwt.azp
```

### Notes for each provider

Only Keycloak was run against a cluster. The other columns come from each provider's documentation and have not been tested here. Check them against your own tenant.

| | Keycloak (tested) | Okta | Auth0 | Microsoft Entra |
| --- | --- | --- | --- | --- |
| Register an agent as | A client with "Service accounts roles" on | A service app (API Services) | A Machine to Machine application, authorized for your API | An app registration with a client secret |
| The token request also needs | Nothing | `scope`, with a scope you granted the app | `audience`, set to your API's identifier | `scope`, set to `<your API's ID>/.default` |
| Claim with the agent's client ID | `azp` | `cid` | `azp` | `azp` |
| `clientClaim` to set | leave the default | `cid` | leave the default | leave the default |
| Good to know | Add an audience mapper so the token carries your audience | Use a custom authorization server, such as `default`, not the org one. `sub` is the client ID too | `sub` is the client ID followed by `@clients` | Ask for version 2 tokens in the API's app manifest, so the issuer ends in `/v2.0`. The audience is the API's own client ID |

For every provider, take `issuer` and `jwksUrl` for `sign-in` from its `/.well-known/openid-configuration` document, and copy them exactly.

### An agent that runs in the cluster, with SPIFFE and SPIRE

An agent that runs as a pod can be known by where it runs. [SPIRE](https://spiffe.io) gives the pod a short-lived certificate that names it, such as `spiffe://acme.org/ns/support/sa/support-bot`, and renews it. There is no client secret to create, store or rotate.

**What you need.** SPIRE and its CSI driver on the cluster. We suggest the [`spire` addon](../spire/README.md): it installs both, and has the traits that hand an agent its certificate. agentgateway does not depend on it, and nothing here is needed unless you turn `spiffe` on.

#### Install SPIRE with the `spire` addon

Do this once per cluster, before turning `spiffe` on.

**Choose a trust domain first.** It is the first part of every SPIFFE ID, as in `spiffe://acme.org/...`, and it is awkward to change later. A DNS name you control is the usual choice; it does not have to resolve.

**Check the cluster has what SPIRE needs:**

- a default StorageClass, because the SPIRE server keeps its data on a volume
- permission for privileged pods in one namespace, for the parts of SPIRE that run on every node

**Enable the addon**, with your trust domain and a name for the cluster:

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental
vela addon enable experimental/spire trustDomain=acme.org clusterName=prod
```

**Wait until SPIRE is running.** The addon reports healthy before its pods are up, so look at them:

```shell
kubectl get pods -n spire-server
kubectl get pods -n spire-system
```

You should see the SPIRE server, and on every node an agent and a CSI driver pod, all `Running`.

After that:

| You get | Used for |
| --- | --- |
| The SPIFFE CSI driver | The gateway's proxy reads its certificate through it, when `spiffe` is on |
| A default identity for every pod, `spiffe://<trust domain>/ns/<namespace>/sa/<service account>` | The ID you put in `workloads` |
| The `spiffe-helper` trait | Gives an agent its certificate, key and trust bundle as files |
| The `spiffe-workload-api` trait | For an agent that uses a SPIFFE library and fetches its own certificate |
| The `spiffe-id` trait | Gives one component an ID of its own |

The `spire` addon's README covers the rest: its parameters, federation, more than one cluster, and its web UI.

**Already running SPIRE another way?** That works too, as long as it has the standard CSI driver, `csi.spiffe.io`. Set `spiffe.className` on the gateway to the class your SPIRE controller manager uses, or set `spiffe.dnsNames: false` and register the gateway's proxy yourself.

#### Use it

**1. The platform team adds a SPIFFE listener to the gateway.**

```yaml
components:
  - name: ai-gateway
    type: agentgateway/v1alpha1/gateway
    properties:
      spiffe: {}
    traits:
      - type: agentgateway/v1alpha1/sign-in
        properties:
          listener: http
          issuer: https://id.example.com/realms/acme
          jwksUrl: https://id.example.com/realms/acme/protocol/openid-connect/certs
          audiences: ["ai-gateway"]
```

The gateway now has two doors:

| Listener | Port | Who uses it | How they prove who they are |
| --- | --- | --- | --- |
| `http` | 8080 | People, and agents with a token or key | `sign-in` or `api-keys` |
| `spiffe` | 8443 | Workloads in the cluster | A certificate from SPIRE. A caller without one cannot connect at all |

`listener: http` on `sign-in` matters. Without it the token is asked for on both listeners, and a workload would need a certificate and a token.

**2. The agent's team gives the agent its certificate.** With the `spire` addon that is one trait:

```yaml
components:
  - name: support-bot
    type: webservice
    properties:
      image: acme/support-bot:1.0
    traits:
      - type: spiffe-helper
```

The agent finds its certificate, key and trust bundle as files under `/var/run/secrets/spiffe`.

**3. The agent calls the SPIFFE listener with them.**

```shell
curl https://ai-gateway.platform:8443/v1/chat/completions \
  --cacert /var/run/secrets/spiffe/ca.crt \
  --cert /var/run/secrets/spiffe/tls.crt \
  --key /var/run/secrets/spiffe/tls.key \
  -H 'content-type: application/json' \
  -d '{"model": "auto", "messages": [{"role": "user", "content": "hello"}]}'
```

**4. An endpoint's team names the workloads that may call**, next to the people:

```yaml
    traits:
      - type: agentgateway/v1alpha1/caller-access
        properties:
          groups: ["payments"]
          workloads: ["spiffe://acme.org/ns/support/sa/support-bot"]
      - type: agentgateway/v1alpha1/usage-limit
        properties:
          requests: 100
          perCaller: source.spiffeId
```

**Which ID does my agent have?** With the `spire` addon's defaults it is `spiffe://<trust domain>/ns/<namespace>/sa/<service account>`. A component with the addon's `spiffe-id` trait gets one of its own, `spiffe://<trust domain>/ns/<namespace>/app/<application>/component/<component>`. A team cannot choose its ID, which is what makes a rule by ID safe.

**Good to know**

- **The gateway's certificate carries its Service's names**, so an ordinary TLS client can check it, as the `curl` call above does. That is the `dnsNames` setting, which registers the gateway with SPIRE.
- **One trust domain.** agentgateway accepts certificates from its own trust domain only. SPIRE federation does not carry through the gateway.
- **If SPIRE is not installed**, an Application with `spiffe: {}` fails when applied and names the missing `ClusterSPIFFEID` kind. With `dnsNames: false` it is accepted and reports healthy, but the proxy pod cannot start, because the CSI driver is missing. Check the pod.

## Reference

Each definition reports health, and `vela status` shows a message that says where it is served or what it is waiting for.


### gateway

**What it is for.** The entry point. It starts an agentgateway proxy and listens on one port. Create one per team, or one shared by everyone.

```yaml
components:
  - name: ai-gateway
    type: agentgateway/v1alpha1/gateway
    properties:
      allowNamespaces: ["platform", "payments"]
```

| Parameter | Default | Description |
| --- | --- | --- |
| `exposure` | `Cluster` | Where the gateway can be reached from: `Cluster` for only inside the cluster, `External` to ask the cluster for an outside address (a LoadBalancer). Add `sign-in` or `api-keys` before choosing `External` |
| `port` | `8080` | Port the gateway listens on |
| `tlsSecret` | | Name of a TLS Secret in the application's namespace. With it the listener serves HTTPS; without it, HTTP |
| `allowRoutesFrom` | `Same` | Which namespaces may attach endpoints: `Same` for only the application's namespace, `All` for every namespace |
| `allowNamespaces` | | Names of the namespaces that may attach endpoints, for a gateway shared with chosen teams. Used instead of `allowRoutesFrom`. Include the gateway's own namespace if it has endpoints too |
| `models` | `false` | Serve models by name on the gateway's `/v1` API, so `model` and `model-router` components can attach. Endpoints made with routes keep working |
| `spiffe` | | Add a second listener for workloads that prove who they are with a certificate from SPIRE. Write `spiffe: {}` for the defaults. Needs SPIRE and its CSI driver on the cluster |
| `spiffe.port` | `8443` | Port of the SPIFFE listener |
| `spiffe.dnsNames` | `true` | Put the gateway's Service names in its certificate, so ordinary TLS clients can check it by name. Creates a `ClusterSPIFFEID` for the gateway's proxy |
| `spiffe.className` | `vela-spire` | Class of the SPIRE controller manager that registers identities, used with `dnsNames`. `vela-spire` is the `spire` addon's |
| `replicas` | one | Number of proxy pods. Limits from `usage-limit` are counted by each pod on its own |
| `resources` | agentgateway's | CPU and memory for each proxy pod, as Kubernetes `requests` and `limits` |
| `logLevel` | agentgateway's | How much the proxy logs, such as `info` or `debug`. Every request is logged at `info` |
| `gatewayClassName` | `agentgateway` | GatewayClass to use |

**Status.** `Listening on <address>:<port>` once the proxy is programmed. With `exposure: Cluster` the address is the Service's cluster address.

**Shared gateway.** Set `allowNamespaces`. Applications in those namespaces then name it with `gateway: {name: ai-gateway, namespace: <its namespace>}`. An application in any other namespace is told `Gateway ... has not accepted the route`.

### mcp-route

**What it is for.** You run an MCP server as a component, and want agents to reach it through a gateway. This trait does that. The component needs a Service; with `webservice`, set `expose: true` on the port.

```yaml
components:
  - name: docs-search
    type: webservice
    properties:
      image: acme/docs-mcp:1.4
      ports:
        - port: 8080
          expose: true
    traits:
      - type: agentgateway/v1alpha1/mcp-route
        properties:
          gateway:
            name: ai-gateway
          port: 8080
```

| Parameter | Default | Description |
| --- | --- | --- |
| `gateway.name` | required | Name of the gateway |
| `gateway.namespace` | the application's | Namespace of the gateway |
| `port` | required | Port of the component's Service that serves MCP |
| `path` | `/mcp/<namespace>/<component name>` | URL path the endpoint is served on. On a gateway in another namespace it must start with `/mcp/<your namespace>/` |
| `protocol` | `StreamableHTTP` | How the gateway talks to the component: `StreamableHTTP` or `SSE` |
| `service` | the component's name | Name of the component's Service |
| `serverPath` | | URL path of the MCP endpoint on the component, when it is not the protocol's usual one |
| `signInFlow` | `false` | Also serve the paths MCP clients read to log users in. Set it to `true` when a `sign-in` trait with `mcp` protects this endpoint |

**Status.** `Served at /mcp/payments/docs-search on gateway ai-gateway`.

It goes on the component that runs your server. On a `gateway`, `mcp-backend`, `llm-backend` or `model` component it is refused.

### mcp-backend

**What it is for.** The MCP servers already exist, in the cluster or outside it, and you want one endpoint in front of one or several. With several, clients get all their tools from one URL.

```yaml
components:
  - name: tools
    type: agentgateway/v1alpha1/mcp-backend
    properties:
      gateway:
        name: ai-gateway
      servers:
        - name: docs
          service: docs-search
          port: 8080
        - name: issues
          host: mcp.issues.example.com
          port: 443
          tls: true
          authSecret: issues-token
```

| Parameter | Default | Description |
| --- | --- | --- |
| `gateway.name` | required | Name of the gateway |
| `gateway.namespace` | the application's | Namespace of the gateway |
| `path` | `/mcp/<namespace>/<component name>` | URL path the endpoint is served on. On a gateway in another namespace it must start with `/mcp/<your namespace>/` |
| `servers[].name` | required | Name of the server, unique in this backend |
| `servers[].service` | | A Service in the application's namespace that serves MCP. Set this or `host` |
| `servers[].host` | | Host name or IP address of the server. Set this or `service` |
| `servers[].port` | required | Port of the server |
| `servers[].protocol` | `StreamableHTTP` | `StreamableHTTP` or `SSE` |
| `servers[].serverPath` | | URL path of the MCP endpoint on the server, when it is not the usual one |
| `servers[].tls` | `false` | Talk to the server over HTTPS, checking its certificate against the public certificate authorities. Set it for servers outside the cluster on port 443; without it the gateway speaks plain HTTP and such a server refuses it |
| `servers[].authSecret` | | Secret in the application's namespace whose `Authorization` key holds the credential the server asks for. The gateway adds it to every request |
| `signInFlow` | `false` | Also serve the paths MCP clients read to log users in. Set it to `true` when a `sign-in` trait with `mcp` protects this endpoint |

**Status.** `Served at /mcp/payments/tools on gateway ai-gateway`.

Give at least one server, and for each exactly one of `service` and `host`.

**Tool names.** With more than one server, clients see each tool as `<server>_<tool>`, for example `docs_search` and `issues_create`.

### tool-access

**What it is for.** An MCP server often has more tools than an agent should use. This trait lists the ones clients may see and call. Every other tool is hidden, and calling it is refused.

Add it to a component that has `mcp-route`, or to an `mcp-backend`:

```yaml
    traits:
      - type: agentgateway/v1alpha1/tool-access
        properties:
          allow: ["search", "get_page"]
```

| Parameter | Default | Description |
| --- | --- | --- |
| `allow` | `[]` | Names of the tools clients may see and call, as the MCP server names them |
| `expressions` | `[]` | [CEL](https://agentgateway.dev/docs/kubernetes/latest/mcp/tool-access/) expressions for finer rules. A tool is allowed when any expression, or any name in `allow`, matches |
| `backend` | the component's name | Name of the backend to protect, when it is not the one this component created |

**Status.** `2 rule(s) in force; tools that match none are hidden`.

**With several servers.** A name in `allow` is the tool's own name, without the server prefix, and allows it on every server. To allow a tool on one server only, use an expression:

```yaml
          allow: ["search"]
          expressions:
            - 'mcp.tool.target == "issues" && mcp.tool.name == "create"'
```

**By user or group.** With [`sign-in`](#sign-in) on the gateway or endpoint, an expression can use the caller's token. This shows `echo` to everyone and `get-sum` only to the payments group:

```yaml
          expressions:
            - 'mcp.tool.name == "echo"'
            - 'mcp.tool.name == "get-sum" && "payments" in jwt.groups'
```

### llm-backend

**What it is for.** Applications call the gateway with the OpenAI chat API, and the gateway forwards to the provider and adds the API key. Applications never hold the key.

Create the Secret first. The key must be under `Authorization`:

```shell
kubectl create secret generic openai-key --from-literal=Authorization=<your key>
```

```yaml
components:
  - name: openai
    type: agentgateway/v1alpha1/llm-backend
    properties:
      gateway:
        name: ai-gateway
      provider: OpenAI
      apiKeySecret: openai-key
```

| Parameter | Default | Description |
| --- | --- | --- |
| `gateway.name` | required | Name of the gateway |
| `gateway.namespace` | the application's | Namespace of the gateway |
| `provider` | required | `OpenAI`, `Anthropic` or `Gemini` |
| `path` | `/llm/<namespace>/<component name>` | URL path the provider is served on. On a gateway in another namespace it must start with `/llm/<your namespace>/` |
| `model` | | Model to use for every request, whatever the client asks for. The client chooses when not set |
| `apiKeySecret` | | Secret in the application's namespace holding the provider's API key under `Authorization` |
| `host` | | Host of a self-hosted server that speaks the provider's API. Set it together with `port` |
| `port` | | Port to send requests to, used with `host` |
| `serverPath` | `/v1/chat/completions` for OpenAI | URL path of the chat API on `host`. Required with `host` for other providers |

**Status.** `OpenAI served at /llm/payments/openai on gateway ai-gateway`.

**Call it.** Send a chat request to the endpoint's path:

```shell
curl http://localhost:8080/llm/<namespace>/openai \
  -H 'content-type: application/json' \
  -d '{"model": "gpt-4o-mini", "messages": [{"role": "user", "content": "hello"}]}'
```

**A self-hosted model.** Point `host` and `port` at a server that speaks the OpenAI API, such as vLLM or Ollama. No key is needed unless the server asks for one:

```yaml
      provider: OpenAI
      host: vllm.models.svc.cluster.local
      port: 8000
```

### usage-limit

**What it is for.** Caps how much a model endpoint is used. Cap tokens to control cost, requests to control load, or both.

Add it to an `llm-backend`:

```yaml
    traits:
      - type: agentgateway/v1alpha1/usage-limit
        properties:
          tokens: 200000
          per: Hours
          perCaller: jwt.sub
```

| Parameter | Default | Description |
| --- | --- | --- |
| `tokens` | | LLM tokens allowed in each period. Set this, `requests`, or both |
| `requests` | | Requests allowed in each period |
| `per` | `Minutes` | The period: `Seconds`, `Minutes` or `Hours` |
| `burst` | | Extra requests allowed in a short burst above the `requests` cap |
| `perCaller` | | CEL expression that names the caller, such as `jwt.sub` or `request.headers["x-team"]`. Each caller then gets the caps separately. Everyone shares them when not set |
| `route` | | Name of one HTTPRoute to limit. Not needed on an endpoint component, whose own route is covered |
| `gateway` | | Name of a gateway to limit as a whole, models included. Not needed on a `gateway` component |
| `enforce` | `true` | On a gateway, stop endpoints from replacing the limit with their own. Set it to `false` to make it only a default |

Set `tokens`, `requests` or both; with neither the Application is refused. `burst` needs `requests`.

**Status.** `1 limit(s) in force`.

**What callers see.** `429 rate limit exceeded` until the period ends.

**Per agent or per user.** `perCaller` is what turns one shared cap into a budget for each caller. What you can put there depends on how callers are identified:

| Callers are identified by | `perCaller` |
| --- | --- |
| A SPIFFE certificate | `source.spiffeId` |
| `sign-in` | `jwt.sub` for each user, or another claim such as `jwt.preferred_username` or `jwt.team` |
| `api-keys` | Any field of the key's metadata, such as `apiKey.agent` or `apiKey.group` |
| Nothing | A header the caller sends, such as `request.headers["x-team"]`. Callers can lie about it |

**Model traffic only.** On an MCP endpoint the limit is accepted but agentgateway 1.7.0 does not enforce it. Use this trait on an `llm-backend`, or on a `gateway` for models.

**Every request counts**, including ones `prompt-guard` refuses.

### prompt-guard

**What it is for.** Checks what goes to a model and what comes back. Use it to keep secrets and personal data from leaving, and to mask personal data in replies.

Add it to an `llm-backend`:

```yaml
    traits:
      - type: agentgateway/v1alpha1/prompt-guard
        properties:
          refuse: ["(?i)project-atlas"]
          refusePersonalData: ["CreditCard", "Ssn"]
          maskInReplies: ["Email"]
```

| Parameter | Default | Description |
| --- | --- | --- |
| `refuse` | `[]` | Regular expressions. A prompt that matches any of them is refused |
| `refusePersonalData` | `[]` | Kinds of personal data. A prompt that contains any of them is refused: `CreditCard`, `Email`, `PhoneNumber`, `Ssn`, `CaSin` |
| `maskInReplies` | `[]` | Kinds of personal data to mask in the provider's replies |
| `message` | `The request was refused by the gateway's prompt guard` | What a refused caller is told |
| `backend` | the component's name | Name of the backend to guard, when it is not the one this component created |

**Status.** `Prompts are checked before they reach the model`, with `Replies are masked, except streamed ones` when `maskInReplies` is set.

Set at least one of `refuse`, `refusePersonalData` and `maskInReplies`.

**What callers see.** `403` with the message. The prompt is not sent to the provider.

**Streamed replies are not masked.** agentgateway applies `maskInReplies` only to replies sent in one piece. Most chat clients stream, so do not rely on it for them.

### sign-in

**What it is for.** Checks that every caller has a valid token (a JWT) from your OIDC identity provider.

**What it covers.** This is the same for `sign-in`, `api-keys`, `external-auth`, `caller-access` and `usage-limit`. On a `gateway` component the trait covers the whole gateway. On any other component it covers that component's own endpoint. Set `gateway` or `route` only to point it somewhere else; setting both is refused.

```yaml
components:
  - name: ai-gateway
    type: agentgateway/v1alpha1/gateway
    traits:
      - type: agentgateway/v1alpha1/sign-in
        properties:
          issuer: https://id.example.com/realms/acme
          jwksUrl: https://id.example.com/realms/acme/protocol/openid-connect/certs
          audiences: ["ai-gateway"]
```

Both values are in your provider's `/.well-known/openid-configuration` document, as `issuer` and `jwks_uri`.

| Parameter | Default | Description |
| --- | --- | --- |
| `issuer` | required | The issuer of the tokens, exactly as in the token's `iss` claim |
| `jwksUrl` | | URL of the issuer's signing keys. Set this or `jwks` |
| `jwks` | | The signing keys as a JSON Web Key Set, written inline, for when the gateway cannot reach the issuer. Set this or `jwksUrl` |
| `audiences` | required | Audiences the token must be for (its `aud` claim) |
| `anyAudience` | `false` | Accept tokens made for any application, in place of `audiences`. Leave it false: otherwise a token your identity provider issued for some other application also gets in |
| `enforce` | `true` | On a gateway, stop endpoints from replacing this with their own `sign-in`. Set it to `false` to make it only a default. Has no effect with `route` |
| `mode` | `Strict` | `Strict` refuses requests without a valid token. `Optional` lets requests without a token through but refuses bad tokens. `Permissive` refuses nobody and only reads valid tokens |
| `keepToken` | `false` | Pass the caller's token on to the server behind the gateway. The gateway removes it when false |
| `mcp.provider` | | Serve the MCP sign-in flow for this provider: `Auth0`, `Authentik`, `Descope`, `Entra`, `Keycloak` or `Okta`. Needs `mode: Strict` |
| `mcp.clientId` | | A client ID registered with the provider for MCP clients to use |
| `mcp.resourceMetadata` | | Fields for the metadata document MCP clients read, such as `resource` and `scopesSupported` |
| `gateway` | | Name of a gateway to protect as a whole. Not needed on a `gateway` component |
| `route` | | Name of one HTTPRoute to protect. Not needed on an endpoint component, whose own route is covered |
| `listener` | every listener | Name of one listener of the gateway to cover: `http` (or `https` with `tlsSecret`) for the main one, `spiffe` for the SPIFFE one. On a gateway with a SPIFFE listener, set it to the main listener so workloads with a certificate need no token or key |

**Status.** `Callers must present a token from <issuer>`.

**What callers see.** `401 authentication failed` without a token, or with one that is expired, tampered with, from another issuer or for another audience. Callers send the token as `Authorization: Bearer <token>`.

**How callers get a token** is in [How callers sign in](#how-callers-sign-in).

**Using who the caller is.** Once sign-in is on, the token's claims are available as `jwt.<claim>` to `caller-access`, `tool-access`, `usage-limit` and `model-router` rules.

**Letting MCP clients log users in.** MCP clients can discover how to sign in by themselves. Add `mcp` to the gateway's `sign-in`, and set `signInFlow: true` on each MCP endpoint that should offer it, so its discovery paths are served:

```yaml
# on the gateway
    traits:
      - type: agentgateway/v1alpha1/sign-in
        properties:
          issuer: https://id.example.com/realms/acme
          jwksUrl: https://id.example.com/realms/acme/protocol/openid-connect/certs
          audiences: ["ai-gateway"]
          mcp:
            provider: Keycloak
            clientId: mcp-clients
# on an MCP endpoint
    traits:
      - type: agentgateway/v1alpha1/mcp-route
        properties:
          gateway: {name: ai-gateway, namespace: platform}
          port: 8080
          signInFlow: true
```

**One endpoint with its own sign-in.** Set `route` on a `sign-in` trait to cover a single endpoint. This only takes effect when the gateway has no `sign-in`, or has it with `enforce: false`.

### api-keys

**What it is for.** Checks that every caller has an API key you issued. It needs no identity provider, which makes it a good fit for agents and scripts. Add it to a `gateway`, or set `route` to cover one endpoint.

Keys live in a Secret. Each entry is one caller. The value is the key itself, or JSON with the key and any details you want to attach to it:

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: agent-keys
stringData:
  support-bot: |
    {"key": "<a long random key>", "metadata": {"group": "support", "agent": "support-bot"}}
  simple-script: "<another key>"
```

```yaml
    traits:
      - type: agentgateway/v1alpha1/api-keys
        properties:
          secret: agent-keys
```

| Parameter | Default | Description |
| --- | --- | --- |
| `secret` | | Name of one Secret in the application's namespace that holds the keys. Set this or `secretLabels` |
| `secretLabels` | | Labels that select several Secrets, for example one per team. Set this or `secret` |
| `header` | `Authorization`, with a `Bearer ` prefix | Header the key is read from, as its whole value |
| `mode` | `Strict` | `Strict` refuses requests without a valid key. `Optional` lets requests without a key through but refuses bad keys. `Permissive` refuses nobody |
| `enforce` | `true` | On a gateway, stop endpoints from replacing this with their own `api-keys`. Has no effect with `route` |
| `gateway` | | Name of a gateway to protect as a whole. Not needed on a `gateway` component |
| `route` | | Name of one HTTPRoute to protect. Not needed on an endpoint component, whose own route is covered |
| `listener` | every listener | Name of one listener of the gateway to cover: `http` (or `https` with `tlsSecret`) for the main one, `spiffe` for the SPIFFE one. On a gateway with a SPIFFE listener, set it to the main listener so workloads with a certificate need no token or key |

**Status.** `Callers must present an API key`.

**What callers see.** `401 authentication failed` without a valid key.

**Using who the caller is.** The key's metadata is available as `apiKey.<field>`, such as `apiKey.group`, to `caller-access`, `usage-limit` and other rules.

**Tokens and keys on one gateway.** You can add both `sign-in` and `api-keys`. Give `api-keys` its own `header`, such as `x-api-key`, so the two do not read the same one.

- Both `Strict`: a caller needs a token and a key.
- Both `Optional`: a caller may bring either, or neither. Add a `caller-access` rule to turn "neither" away.

### caller-access

**What it is for.** Says who may call an endpoint. Callers that match no rule are refused. It needs `sign-in` or `api-keys` on the gateway or the endpoint, so there is a caller to check.

A rule on an endpoint adds to a rule on its gateway. A caller must pass both, so a team can narrow who gets in but never widen it.

```yaml
    traits:
      - type: agentgateway/v1alpha1/caller-access
        properties:
          groups: ["payments", "platform"]
```

| Parameter | Default | Description |
| --- | --- | --- |
| `groups` | `[]` | Groups allowed to call, read from the list in the token's groups claim. Used with `sign-in` |
| `groupsClaim` | `groups` | Name of the token claim that lists the caller's groups |
| `subjects` | `[]` | Token subjects (the `sub` claim) allowed to call, for naming single users or agents |
| `clients` | `[]` | Client IDs allowed to call, for agents and services that sign in as themselves. Their tokens have no groups |
| `clientClaim` | `azp` | Name of the token claim that holds the client ID. `azp` for Auth0, Entra and Keycloak; `cid` for Okta |
| `workloads` | `[]` | SPIFFE IDs allowed to call, such as `spiffe://acme.org/ns/support/sa/support-bot`, for workloads that connect to the gateway's SPIFFE listener |
| `keyGroups` | `[]` | API key groups allowed to call, read from `group` in the key's metadata. Used with `api-keys` |
| `expressions` | `[]` | CEL expressions for anything else, such as `request.headers["x-team"] == "a"` |
| `route` | | Name of one HTTPRoute to protect. Not needed on an endpoint component, whose own route is covered |
| `gateway` | | Name of a gateway to protect as a whole, models included. Not needed on a `gateway` component |

Within one trait, a caller is allowed when any one rule matches. Set at least one; with none the Application is refused.

Group names, subjects and the claim name are written into the rule as quoted strings, so names with quotes, backslashes, colons or slashes are safe. That includes claim names such as `https://acme.com/groups`.

**Status.** `Only callers that match a rule may call; this adds to any rule on the gateway`.

**What callers see.** `403 authorization failed`.

**Does your token list groups?** Many identity providers leave groups out of tokens until you ask for them. In Keycloak, add a "Group Membership" mapper to the client. A caller whose token has no groups claim is refused.

### external-auth

**What it is for.** Asks a service you run whether each request may go through. Use it when the decision needs your own policy engine, such as Open Policy Agent, or data the gateway does not have. Add it to a `gateway`, or set `route` to cover one endpoint.

```yaml
    traits:
      - type: agentgateway/v1alpha1/external-auth
        properties:
          service:
            name: opa
            port: 9191
```

| Parameter | Default | Description |
| --- | --- | --- |
| `service.name` | required | Name of the Service that makes the decision |
| `service.port` | required | Port of the Service |
| `service.namespace` | the application's | Namespace of the Service. That namespace must allow the reference with a ReferenceGrant |
| `protocol` | `grpc` | `grpc` is the Envoy external authorization API, which OPA's Envoy plugin speaks. `http` sends a plain HTTP request and reads the status code |
| `path` | the request's path | Path to call on the service, for `http` |
| `forwardHeaders` | only `Authorization` | Extra request headers to send to the service, for `http` |
| `returnHeaders` | | Headers from the service's answer to add to the request that goes on to the backend, for `http` |
| `sendBodyBytes` | the body is not sent | Send the request body too, up to this many bytes. Larger requests are refused |
| `failOpen` | `false` | Let requests through when the service cannot be reached. They are refused when false |
| `enforce` | `true` | On a gateway, stop endpoints from replacing this with their own `external-auth`. Has no effect with `route` |
| `gateway` | | Name of a gateway to protect as a whole. Not needed on a `gateway` component |
| `route` | | Name of one HTTPRoute to protect. Not needed on an endpoint component, whose own route is covered |
| `listener` | every listener | Name of one listener of the gateway to cover: `http` (or `https` with `tlsSecret`) for the main one, `spiffe` for the SPIFFE one. On a gateway with a SPIFFE listener, set it to the main listener so workloads with a certificate need no token or key |

**Status.** `Every request is checked with opa:9191`.

**What callers see.** `403` when the service says no, and also when it cannot be reached, unless `failOpen` is true.

**The Service for gRPC.** The tested setup marks the Service's port as HTTP/2 with `appProtocol: kubernetes.io/h2c`; see [`examples/external-auth.yaml`](examples/external-auth.yaml).

### model

**What it is for.** One LLM model that clients ask the gateway for by name. Clients use the standard API on the gateway, `/v1/chat/completions`, and put the model's name in the request. The gateway needs `models: true`.

```yaml
components:
  - name: fast
    type: agentgateway/v1alpha1/model
    properties:
      gateway:
        name: ai-gateway
      provider: OpenAI
      upstreamModel: gpt-4o-mini
      apiKeySecret: openai-key
```

Clients now ask for the model `fast`. You can change what is behind that name without touching them.

| Parameter | Default | Description |
| --- | --- | --- |
| `gateway.name` | required | Name of the gateway. Its `models` setting must be `true` |
| `gateway.namespace` | the application's | Namespace of the gateway |
| `provider` | required | The provider that serves the model, such as `OpenAI`, `Anthropic`, `Gemini`, `Mistral`, `Groq` or `Ollama`. `vela show` lists them all |
| `requestName` | the component's name | The model name clients ask for. May end or start with `*` to match many names, such as `oss/*`. On a gateway in another namespace the default is `<namespace>/<component name>`, and a name you set must start with `<namespace>/` |
| `upstreamModel` | the name the client asked for | The model name sent to the provider |
| `baseURL` | the provider's public address; required for `Ollama` | Address of a server that speaks the provider's API, including the base path, such as `http://vllm.models.svc.cluster.local:8000/v1` |
| `apiKeySecret` | | Secret in the application's namespace holding the provider's API key under `Authorization` |
| `internal` | `false` | Hide the model from clients, so only a `model-router` can choose it |
| `allowIf` | everyone | CEL expressions that say who may use the model, such as `"ml" in jwt.groups` |

**Status.** `Clients ask gateway ai-gateway for model fast`, or `Hidden from clients; a model-router on gateway ai-gateway can choose it`.

**What callers see.** `404` for a model that does not exist or is internal, and `403` when `allowIf` says no. `GET /v1/models` lists the models a client can ask for.

### model-router

**What it is for.** A model name that clients ask for, behind which the gateway picks the real model for each request. It chooses between `model` components on the same gateway. Set exactly one of `tiers`, `failover`, `split` and `decisionService`.

**By rules, such as cost tiers.** Rules are tried in order. The last one has no `when` and is the default.

```yaml
  - name: auto
    type: agentgateway/v1alpha1/model-router
    properties:
      gateway: {name: ai-gateway}
      tiers:
        - when: '"payments" in jwt.groups'
          model: large
        - when: 'default(llmRequest.max_tokens, 1024) <= 1024'
          model: small
        - model: large
```

**By order of preference.** The lowest `priority` is used while it works.

```yaml
      failover:
        - model: primary
        - model: backup
          priority: 1
```

**By shares.** For trying a new model on part of the traffic.

```yaml
      split:
        - {model: current, weight: 90}
        - {model: candidate, weight: 10}
```

**By asking a decision service.** The gateway sends the conversation to a service, and the service answers with JSON that names the model. This is where a decision model fits, such as a router that scores how hard a prompt is with Jev, the model agentgateway's own routing example uses.

```yaml
      decisionService:
        url: http://model-decider.ai.svc.cluster.local:8000/route
        fallback: {model: small}
```

The service receives `{"messages": [...]}` and answers `{"model": "small"}`. The name must be one a `model` on the gateway answers to.

| Parameter | Default | Description |
| --- | --- | --- |
| `gateway.name` | required | Name of the gateway. Its `models` setting must be `true` |
| `gateway.namespace` | the application's | Namespace of the gateway |
| `tiers[].when` | | CEL expression that selects this rule. The last rule needs none |
| `tiers[].model` | required | Name of the `model` component to use |
| `failover[].model` | required | Name of the `model` component to use |
| `failover[].priority` | `0` | Order of preference, lowest first. Models with the same priority share traffic |
| `split[].model` | required | Name of the `model` component to use |
| `split[].weight` | `1` | Share of traffic relative to the other weights |
| `tiers[].as`, `failover[].as`, `split[].as` | | Model name to request from the model, when that model matches many names |
| `decisionService.url` | | URL of the service. Set this or `service` |
| `decisionService.service` | | A Service in the cluster to ask: `name`, `port` and optional `namespace`. Set this or `url` |
| `decisionService.path` | `/` | Path to call on `service` |
| `decisionService.body` | `{"messages": llmRequest.messages}` | CEL expression for the body sent to the service |
| `decisionService.set` | `{model: callout.body.model}` | Request fields to set from the service's answer, as CEL expressions over `callout.body`. `model` is required |
| `decisionService.headers` | | Extra headers to send to the service, as CEL expressions |
| `decisionService.fallback.model` | requests are refused | The model to use when the service fails or names an unknown model |
| `decisionService.rememberFor` | every request asks | Reuse the service's answer for this long, such as `10m` |
| `decisionService.rememberBy` | `[]` | CEL expressions whose values identify requests that share an answer, such as `request.headers["x-session-id"]` |

**Status.** `Clients ask gateway ai-gateway for model auto; the gateway picks the real model`. When a model it names is missing, the message says which.

**Refused when applied:** none or more than one of the four ways; a decision service without exactly one of `url` and `service`; `rememberFor` without `rememberBy`; a tier without `when` that is not the last.

**On a gateway in another namespace** clients ask for the router as `<namespace>/<component name>`.

**Setting more than the model.** `set` can change other request fields from the service's answer. This also sets the reasoning effort:

```yaml
        set:
          model: callout.body.model
          reasoning_effort: callout.body.effort
```

**Failover is not a retry.** When the preferred model fails, the request that hit the failure gets the error. The gateway then stops using that model, and the requests after it go to the next one.

### vela-mcp

**What it is for.** KubeVela has its own MCP server, `vela mcp`, which lets an agent list, explain and diagnose Applications. It speaks MCP over stdio only. This component runs it in a pod and serves it over HTTP, so it can go on a gateway like any other MCP server.

```yaml
components:
  - name: kubevela
    type: agentgateway/v1alpha1/vela-mcp
    properties:
      serviceAccount: vela-mcp
    traits:
      - type: agentgateway/v1alpha1/mcp-route
        properties:
          gateway:
            name: ai-gateway
          port: 3000
      - type: agentgateway/v1alpha1/tool-access
        properties:
          allow: ["list_applications", "get_application", "explain_application", "diagnose_application"]
```

| Parameter | Default | Description |
| --- | --- | --- |
| `serviceAccount` | required | ServiceAccount the server runs as. The component does not create it |
| `velaVersion` | `v1.12.0-alpha.3` | Version of the vela CLI to run. Use the version of KubeVela on the cluster |
| `namespaces` | every namespace the account can read | Namespaces the server may read Applications, resources and logs from |
| `port` | `3000` | Port the server listens on |
| `velaImage` | `oamdev/vela-cli` | Image that holds the vela CLI |
| `bridgeImage` | `cr.agentgateway.dev/agentgateway:v1.7.0` | Image of the proxy that turns the server's stdio into HTTP |
| `networkPolicy` | `true` | Let only gateway proxies connect to the server, with a NetworkPolicy. With `false` any pod in the cluster can use every tool |
| `allowGateways` | any gateway proxy in the cluster | The gateways whose proxies may connect, each with `name` and optional `namespace` |

**Status.** `vela mcp is served by Service kubevela on port 3000`.

**Reach it only through a gateway.** The server has no sign-in of its own. The component adds a NetworkPolicy so that only gateway proxies can connect; everything else must come through a gateway, where `sign-in` and `tool-access` apply. This needs a cluster network that enforces NetworkPolicy.

**Access.** The server reads the cluster as the ServiceAccount you name, so that account's RBAC decides what agents can see. Give it read access to the kinds your applications create, or the server reports them as unreadable. [`examples/vela-mcp.yaml`](examples/vela-mcp.yaml) has a read-only account to start from.

## Connecting a client

Every endpoint is a URL on the gateway:

| Endpoint | URL |
| --- | --- |
| MCP, from `mcp-route` or `mcp-backend` | `http://<gateway address>:<port>/mcp/<namespace>/<component name>` |
| Model, from `llm-backend` | `http://<gateway address>:<port>/llm/<namespace>/<component name>` |
| Models, from `model` and `model-router` | `http://<gateway address>:<port>/v1/chat/completions`, with the model's name in the request. `/v1/models` lists them |

- **Inside the cluster**, the gateway's address is its Service: `http://ai-gateway.<namespace>:8080`.
- **From your machine**, forward the port:

  ```shell
  kubectl port-forward svc/ai-gateway 8080:8080
  ```

When the gateway asks callers to sign in, send the token or key with every request:

```shell
curl http://localhost:8080/v1/chat/completions \
  -H 'authorization: Bearer <token or API key>' \
  -H 'content-type: application/json' \
  -d '{"model": "auto", "messages": [{"role": "user", "content": "hello"}]}'
```

Point any MCP client at the MCP URL with the Streamable HTTP transport. To look around by hand, the MCP Inspector works:

```shell
npx @modelcontextprotocol/inspector
```

## Checking that it works

```shell
vela status <application>
```

shows each component and trait with its message. The common ones:

| Message | Meaning |
| --- | --- |
| `Served at ... on gateway ...` | The endpoint is live |
| `Gateway ... has not accepted the route` | The gateway does not exist, or does not allow routes from this namespace. Set `allowRoutesFrom: All` on it, or fix the name |
| `The agentgateway controller has not accepted the backend` | The backend's settings are invalid. `kubectl describe agentgatewaybackend <name>` says why |
| `The endpoint is not working: ...` | Something the endpoint needs is missing, such as the Secret named in `apiKeySecret`. The message says what |
| `The rule is not in force yet`, `The limit is not in force yet`, `The guard is not in force yet` | The endpoint the trait names does not exist, or is not on a gateway |
| `Waiting for the agentgateway controller to start the proxy` | The gateway is new, or the addon is not installed |
| `Sign-in is not in force yet`, `API keys are not checked yet`, `The check is not in force yet` | The gateway or route the trait names does not exist |
| `Gateway ... has not accepted the model` or `the router` | The gateway does not exist, does not have `models: true`, or does not allow this namespace |
| `The router is not working: model target ... not found` | The router names a `model` component that does not exist |

What callers get when a control turns them away:

| Status | From | Meaning |
| --- | --- | --- |
| `401 authentication failed` | `sign-in`, `api-keys` | No token or key, or a bad one |
| `403 authorization failed` | `caller-access`, `external-auth`, `model` with `allowIf` | The caller is known but not allowed |
| `403` with your message | `prompt-guard` | The prompt was refused |
| `404` | `model` | No such model, or it is internal |
| `429 rate limit exceeded` | `usage-limit` | The cap is used up until the period ends |

## Good to know

- **Paths.** An endpoint is served at `/mcp/<namespace>/<component name>`, and a provider at `/llm/<namespace>/<component name>`, unless you set `path`. Two teams with the same component name therefore do not collide.
- **Refused Applications.** When settings do not make sense together, the Application is refused when you apply it, and the error names the rule, for example `_errorSetExactlyOneOfJwksUrlAndJwks` or `_errorOnASharedGatewayPathMustStartWithMcpAndYourNamespace`.
- **agentgateway's CRDs are installed by Helm and only watched by KubeVela.** Two of them are too large for KubeVela to apply itself.
- **`sign-in` on a gateway and on an endpoint.** The gateway's is used. The endpoint's is used only when the gateway's has `enforce: false`.
- **After the agentgateway controller restarts**, applications can show as unhealthy for a few minutes although their resources are accepted. KubeVela corrects it on its next check.

## Versions

| | Tested with |
| --- | --- |
| KubeVela | v1.12.0-alpha.3 |
| agentgateway | 1.7.0, set by the addon's `version` parameter |
| Gateway API CRDs | v1.6.3, standard channel |
| Kubernetes | 1.31 (k3s) |
| SPIRE, for `spiffe` only | The `spire` addon, 0.1.0 |

The definitions are written for agentgateway 1.7.0's resources. Changing `version` installs another agentgateway, but the definitions and the proxy image `vela-mcp` uses stay as they are, so move versions with care.

## Removing and upgrading

- **Removing the addon removes agentgateway and its CRDs.** Every agentgateway resource on the cluster goes with them: backends, policies and models. Gateways and routes stay, because the Gateway API CRDs are not the addon's.
- **While the addon is gone, Applications that use the definitions do not work.** Their endpoints have no backend or policy.
- **Installing it again brings Applications back by themselves.** KubeVela creates their agentgateway resources again on its next check, within about five minutes. Until then their endpoints have no backend or policy.
- **Upgrading agentgateway** by changing `version` has not been tested.

## Not covered yet

agentgateway does more than these definitions expose. For the rest, use its own resources directly, with the `k8s-objects` component:

- **Rate limits on MCP endpoints.** `usage-limit` only takes effect on model traffic.
- **Budgets in money.** `usage-limit` caps tokens and requests. agentgateway works out what each request cost, but these definitions do not cap on it.
- **Caps shared across gateway replicas.** That needs agentgateway's global rate limit and a rate-limit service. The caps here are counted by each pod.
- **Semantic routing** with an inference extension, and routing to Kubernetes InferencePools.
- **Prompt guards and limits on one `model`.** `prompt-guard` works on `llm-backend`. For models, limit the gateway with `usage-limit` and `gateway`.
- **Sign-in with several issuers at once**, signing keys fetched through a Service reference, and reading the token from a cookie or query parameter.
- **Basic (user and password) sign-in**, and a browser login for people (OIDC redirect).
- **Agent-to-agent traffic.**
- **The gateway presenting its SPIFFE identity to servers behind it**, and SPIFFE across more than one trust domain.
- **Rules by part of a SPIFFE ID**, such as every workload in a namespace. Write an expression on `source.spiffeId` for that.
- **Token exchange**, where the gateway swaps a caller's token for another one before calling a server behind it.
- **Guardrail services**, such as OpenAI moderation, Bedrock Guardrails and Model Armor. `prompt-guard` covers patterns and built-in personal data kinds.
- **Providers that need more than a key**, such as Bedrock, Vertex AI and Azure.
- **A private certificate authority, or a client certificate, for a server behind the gateway.** `tls: true` trusts the public authorities only.
- **Tracing and metrics settings.** The proxy logs every request; `logLevel` is the only knob here.
- **Keeping agentgateway's CRDs when the addon is removed.**

## What was tested

Every definition has unit tests. The following were also run on a k3d cluster with KubeVela v1.12.0-alpha.3 and agentgateway 1.7.0, with Keycloak as the identity provider, Open Policy Agent as the policy service, and a stand-in for the LLM provider.

| Tested on a cluster | Result |
| --- | --- |
| `sign-in` with Keycloak, keys fetched from `jwksUrl` | No token, wrong issuer, wrong audience, expired and tampered tokens get `401`; a good token gets through |
| `sign-in` with inline `jwks`; `Strict`, `Optional` and `Permissive`; `keepToken` on and off; on a gateway and on one route | As described above |
| `sign-in` with `mcp` and `signInFlow` | The gateway answers `401` with the discovery address, and serves the discovery documents and client registration |
| `api-keys` from one Secret and by `secretLabels`; from `Authorization` and from a named `header` | Good keys get through, others get `401` |
| `sign-in` and `api-keys` together | Both `Strict` needs both; both `Optional` accepts either |
| `caller-access` by `groups`, `keyGroups` and `expressions`; on a route and on a gateway | Callers outside get `403`, on MCP and model endpoints |
| `tool-access` with a group in an expression | Each group saw its own tool list |
| `usage-limit` with `perCaller` by token claim and by key metadata; tokens and requests; on a route and on a gateway | Each caller hit its own cap and got `429`; other callers were not affected |
| `external-auth` with OPA over gRPC, and with an HTTP service; `failOpen` on and off; `path`, `forwardHeaders`, `sendBodyBytes`; on a gateway and on one route | Allowed and refused as the policy said; refused when OPA was down unless `failOpen` |
| `model`: `upstreamModel`, `baseURL`, `apiKeySecret`, `internal`, `requestName` with `*`, `allowIf` | As described above |
| `model-router`: `tiers` by header, by group and by `max_tokens`; `failover`; `split`; `decisionService` by `url` and by `service`, with `path`, `headers`, `set`, `fallback`, `rememberFor` | The right model received each request |
| `gateway` default `exposure` | The Service is `ClusterIP`; no outside address |
| `allowNamespaces` on a shared gateway | Endpoints from listed namespaces attach; one from another namespace is not accepted and gets `404` |
| Gateway `sign-in` and gateway-wide `usage-limit` against an endpoint in another namespace that brings its own | The gateway's won. With `enforce: false` the endpoint's won |
| Gateway `caller-access` plus a narrower one on an endpoint | A caller the gateway allows but the endpoint does not got `403` |
| A group name written to break out of its rule, and a claim named `https://acme.com/groups` | The first let nobody in; the second matched the right callers |
| Two teams with the same component name on one gateway; a path or model name outside the team's namespace | Both endpoints worked on their own paths; the Application asking for another team's path or name was refused |
| `vela-mcp` reached directly from another pod, and through the gateway | Direct connections failed; the gateway worked. With `networkPolicy: false` the direct connection worked |
| `sign-in` with `mcp` on an enforced gateway, `signInFlow` on an endpoint in another namespace | The discovery documents were served for that endpoint |
| `mcp-route` and `tool-access` on a server you run; `mcp-backend` in front of two servers with rules by server | Tools were filtered as set, and named `<server>_<tool>` behind the two-server endpoint |
| `mcp-backend` to a public server on port 443, with and without `tls`; `authSecret` | With `tls` its tools were listed; without it the server refused plain HTTP; the credential reached the server |
| `llm-backend` with `apiKeySecret`, `model`, `host` and `port` | The server got the key from the Secret and the forced model name |
| `prompt-guard`: `refuse`, `refusePersonalData`, `maskInReplies` | Matching prompts got `403`; an email address in a reply sent in one piece was masked |
| `usage-limit` on one endpoint, by requests | The request after the cap got `429` |
| A trait with no `gateway` or `route` on a gateway component and on an endpoint component | Each attached to its own component's gateway or route |
| An endpoint whose `apiKeySecret` does not exist | Reported unhealthy, with the missing Secret named |
| `gateway` with `replicas`, `resources` and `logLevel` | The proxy Deployment had them |
| Removing the addon and installing it again | agentgateway's resources were removed with its CRDs; Applications created theirs again within about five minutes. Gateways and routes were not touched |
| Agents signing in with client credentials (Keycloak), allowed with `clients`, capped with `perCaller: jwt.azp` | The named agent got in and another did not; an endpoint open only to a group refused both; each agent had its own cap; a token 90 seconds past its expiry got `401` and a new one worked |
| `spiffe` on a gateway, with SPIRE from the `spire` addon, enabled with `trustDomain` and `clusterName`; agents with `spiffe-helper` and `spiffe-id` | A pod with a certificate got through and the gateway's certificate checked out by name; a pod without one could not connect |
| `workloads` in `caller-access`, alone and with `groups`; `perCaller: source.spiffeId`; a model and an MCP endpoint on the SPIFFE listener | The named workload and the right group got in, others got `403`; each workload had its own cap |
| `listener: http` on `sign-in` beside a SPIFFE listener | Tokens were asked for on the main listener only |
| `spiffe: {}` with no SPIRE on the cluster | The Application failed and named the missing kind; with `dnsNames: false` it reported healthy while the proxy pod could not start |

Not tested:

- A real MCP client completing the browser login. Only the discovery endpoints were checked.
- Identity providers other than Keycloak, and `mcp.provider` values other than `Keycloak`. The Okta, Auth0 and Entra notes come from their documentation.
- An agent acting for a person by passing on the person's token, as a separate case. It is the same as the person calling.
- Real LLM providers. Models were pointed at a stand-in with `baseURL`, as provider `OpenAI`.
- A decision service built on Jev. A small stand-in service was used.
- `external-auth`: `returnHeaders`, and a `service` in another namespace.
- `sign-in`: an HTTPS issuer with a private certificate authority.
- How limits behave across more than one gateway replica.
- A SPIRE install other than the `spire` addon, and `listener` on `api-keys` and `external-auth`.
- The `spire` addon enabled from the registry. It was enabled from its source folder, and its `spiffe-workload-api` trait was not used.
- A SPIFFE-aware client that checks the gateway's SPIFFE ID rather than its name.
- A streamed reply through `prompt-guard`.
- Changing the addon's `version` to move between agentgateway releases.
- Installing on more than one cluster with `clusters`.
- `exposure: External` on a cloud cluster, and `tlsSecret`.
- `enforce` on `api-keys` and `external-auth` against a competing endpoint policy. They use the same setting as `sign-in` and `usage-limit`, which were tested.
- Which model answers when two namespaces register the same name with resources made outside these definitions. The definitions prevent it.

## Examples

Complete manifests are in [`examples/`](examples):

| File | Shows |
| --- | --- |
| `install.yaml` | Installing the addon |
| `mcp-server.yaml` | A gateway, and an MCP server on it with two tools allowed |
| `mcp-hub.yaml` | One endpoint in front of two MCP servers |
| `llm.yaml` | An LLM provider, with a token cap and a prompt guard |
| `vela-mcp.yaml` | KubeVela's MCP server, with a read-only account |
| `sign-in.yaml` | OIDC sign-in on a gateway, an MCP server open to one group, and a token cap per user |
| `spiffe.yaml` | In-cluster agents that connect with a certificate from SPIRE, beside people who sign in with a token |
| `agent-sign-in.yaml` | Agents that sign in as themselves, let in by client ID next to people let in by group, with a cap per agent |
| `api-keys.yaml` | API keys for agents, a model open to one key group, and a token cap per agent |
| `external-auth.yaml` | Open Policy Agent deciding every request on a gateway |
| `model-routing.yaml` | Models by name, with cost tiers, failover and a decision service |

## Tests

The definitions have unit tests beside them, and the addon has one at its root. They need no cluster:

```shell
vela def test experimental/addons/agentgateway
```

CI runs them on every pull request, with `hack/addon-def-test/run.sh`.
