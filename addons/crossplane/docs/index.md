---
title: Crossplane
---

The Crossplane addon installs [Crossplane](https://crossplane.io), which turns the cluster into a control plane for
infrastructure: providers' managed resources, and composite APIs your platform defines on top of them. It installs either
major version of Crossplane, with the definitions to match: [providers and functions](#providers-and-functions),
[composite APIs](#composite-apis), and on Crossplane 2, [activating managed resources](#activating-managed-resources).
Each definition has its own reference page, linked from the [addon's overview](/addons/catalog/crossplane/).

The definitions are two API lines of the `crossplane` crate, and the chart `version` picks one:

| Line | Installed for | Definitions |
| --- | --- | --- |
| `crossplane/v1alpha1` | Crossplane 1 | `provider`, `function`, `runtime-config`, `xrd`, `composition` |
| `crossplane/v2alpha1` | Crossplane 2 or later | the same five, in their Crossplane 2 shape, and `activation-policy` |

An Application names each one in full, as `crossplane/v2alpha1/provider`, which stays on that line when a later one ships
beside it. A bare `provider` is refused, naming the full type to use; the installed definition is
`crossplane-v2alpha1-provider`. See [Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's
definitions are named.

A line versions the contract of the addon's definitions, not Crossplane: `v2alpha1` is the line that broke
`v1alpha1`'s, and it follows Crossplane 2 only because Crossplane 2 is what broke it. A later breaking change to the
definitions is a new line whatever Crossplane's version, and a later Crossplane keeps `v2alpha1` for as long as its
definitions hold. The `crossplane-1` and `crossplane-2` scenarios in the addon's `metadata.cue` pick the line from
`version`.

## Install

```shell
vela addon enable crossplane
```

This installs Crossplane `2.5.0` from `https://charts.crossplane.io/stable` into `crossplane-system`, on the hub cluster.
Crossplane 2's chart needs Kubernetes 1.31 or later, which the addon checks before it installs it. For Crossplane 1:

```shell
vela addon enable crossplane version=1.20.15
```

which installs `1.20.15` and the `crossplane/v1alpha1` line. Check it is running:

```shell
vela status addon-crossplane -n vela-system
```

The addon supports KubeVela 1.12 or later. On KubeVela 1.11, enable the previous version instead:

```shell
vela addon enable crossplane --version 0.0.1
```

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/crossplane/parameters) page.

A parameter left unset sends nothing to the chart, so the chart's own default applies. For a chart setting with no
parameter, the hidden `values` parameter passes [chart values](https://artifacthub.io/packages/helm/crossplane/crossplane?modal=values)
as they are, and overrides what the parameters set. Nothing checks them, so use it at your own risk.

### Chart version

`version` takes an exact chart version, which is what the addon pins, or a range:

```shell
vela addon enable crossplane 'version=^2'
```

A range takes the newest chart in it each time the addon's Application reconciles, so Crossplane upgrades in place when
a new chart is published, without an addon upgrade. That is why the default is an exact version. The range must stay
within one major, since each major has its own line of definitions: `^2`, `~2.5.0`, `2.x` and `>=2.3 <3` are taken, and
`>=1.20 <3` is refused. Every installer reads a range from a chart repository; from an `oci://` one the `vela` installer
takes the version exactly, so a range is refused there. With `vela`, a range starting with a digit, such as `2.x`, is
cached for a day, and one starting with `^` or `~` for five minutes, so a new chart can take that long to arrive.

If you already ran `helm install crossplane` into `crossplane-system`, the defaults adopt that release in place, with no
restart. For Crossplane installed any other way, such as by your own Argo CD Application or Flux HelmRelease, see
[Already running crossplane?](/addons/catalog/crossplane/already-running).

## Providers and functions

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: crossplane-packages
  namespace: vela-system
spec:
  components:
    - name: provider-aws-s3
      type: crossplane/v2alpha1/provider
      properties:
        repository: crossplane-contrib/provider-aws-s3
        version: v2.10.0
    - name: function-patch-and-transform
      type: crossplane/v2alpha1/function
      properties:
        repository: crossplane-contrib/function-patch-and-transform
        version: v0.8.2
```

A package is named by `repository` and `version`, on `xpkg.crossplane.io` unless `registry` names another, such as a
mirror. Or give the whole reference as `package` instead, which is how to pin one by digest:
`package: xpkg.crossplane.io/crossplane-contrib/provider-aws-s3@sha256:...`.

Each is healthy once Crossplane reports it Installed and Healthy; until then its status names the condition that is not.
Its details name the package actually running and its current revision.
`runtimeConfig` names a DeploymentRuntimeConfig that already exists, such as one the platform team shares.

### Running a package's pods

The `crossplane/v2alpha1/runtime-config` trait gives one provider or function its own DeploymentRuntimeConfig, named after the
component, and points the package at it. Most packages run fine without it; reach for it when a provider needs a cloud
role, more resources, or extra flags:

```yaml
    - name: provider-aws-s3
      type: crossplane/v2alpha1/provider
      properties:
        repository: crossplane-contrib/provider-aws-s3
        version: v2.10.0
      traits:
        - type: crossplane/v2alpha1/runtime-config
          properties:
            serviceAccount:
              annotations:
                eks.amazonaws.com/role-arn: arn:aws:iam::123456789012:role/crossplane-s3
            resources:
              requests: {cpu: 100m, memory: 256Mi}
            args: [--debug]
```

| Parameter | Default | Description |
| --- | --- | --- |
| `serviceAccount.name` | Crossplane's | Service account the package's pods run as. |
| `serviceAccount.annotations` | none | Annotations on it, such as the cloud role for IRSA. |
| `replicas` | `1` | Replicas of the package's Deployment. |
| `resources` | none | CPU and memory `requests` and `limits` for the package's container. |
| `args` | none | Extra flags, e.g. `--debug` or `--poll=10m`. |
| `nodeSelector` | none | Node labels the package's pods must run on. |

A service account with a cloud role grants whatever that role can do, so keep the trait to the teams that manage
providers. It refuses a package that already sets `runtimeConfig`: use one or the other. Changing it restarts the
package's pods.

## Composite APIs

`crossplane/v2alpha1/xrd` defines the API, and `crossplane/v2alpha1/composition` says how to build it. The XRD's
`scope` is required, since it cannot change once the XRD exists. A `Namespaced` composite is created directly in a
team's own namespace:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: config-api
  namespace: vela-system
spec:
  components:
    - name: xconfigs
      type: crossplane/v2alpha1/xrd
      properties:
        scope: Namespaced
        group: platform.example.com
        names: {kind: XConfig, plural: xconfigs}
        versions:
          - name: v1alpha1
            schema:
              type: object
              properties:
                spec: {type: object, properties: {colour: {type: string}}}
    - name: xconfigs-configmap
      type: crossplane/v2alpha1/composition
      dependsOn: [xconfigs]
      properties:
        compositeTypeRef: {apiVersion: platform.example.com/v1alpha1, kind: XConfig}
        pipeline:
          - step: render
            function: function-patch-and-transform
            input:
              apiVersion: pt.fn.crossplane.io/v1beta1
              kind: Resources
              resources:
                - name: cm
                  base: {apiVersion: v1, kind: ConfigMap, data: {colour: unset}}
                  readinessChecks: [{type: None}]
                  patches:
                    - {type: FromCompositeFieldPath, fromFieldPath: spec.colour, toFieldPath: data.colour}
```

On Crossplane 1 the same Application uses `crossplane/v1alpha1/xrd` and `crossplane/v1alpha1/composition`, with the XRD in its 1.x
shape (see [The XRD on each line](#the-xrd-on-each-line)).

The XRD is healthy once Crossplane has established its API, and offered its claim if it has one; its details give the
`apiVersion` and `kind` to write a Composition and composites against. Compositions run in `Pipeline` mode on both
majors: Crossplane 2 removed the native patch-and-transform mode, so the addon only writes the mode that works on both.

A Composition has no health of its own: Crossplane checks each version of it on a CompositionRevision, which the addon
does not create, so the component only says what it builds and with which functions. To see Crossplane's verdict, read
the revisions:

```shell
kubectl get compositionrevisions -l crossplane.io/composition-name=xconfigs-configmap \
  -o 'custom-columns=NAME:.metadata.name,REVISION:.spec.revision,SYNCED:.status.conditions[0].status,MESSAGE:.status.conditions[0].message'
```

The composites built from it are where Crossplane reports how they are doing: `Synced` once the pipeline has run, and
`Ready` once every composed resource is ready, as each resource's `readinessChecks` or a function such as
function-auto-ready decide. A Composition can copy fields back from its resources onto the composite's status with
`ToCompositeFieldPath` patches.

### Offering the API to teams

Offer the API to teams as a component definition of its own: parameters named and checked for that API, with their
own descriptions and form, a description that says what it is for, and details drawn from the status the Composition
writes. The status block is the same for every composite: healthy once Crossplane reports it `Synced` and `Ready`,
with Crossplane's message until then, such as `Unready resources: bucket`:

```cue
"config": {
	type:        "component"
	description: "A ConfigMap of the team's colour, from the platform's XConfig API."
	attributes: {
		workload: type: "autodetects.core.oam.dev"
		status: {
			healthPolicy: #"""
				_conditions: *context.output.status.conditions | []
				isHealth: len([for c in _conditions if (c.type == "Synced" || c.type == "Ready") && c.status == "True" {c}]) == 2
				"""#
			customStatus: #"""
				_conditions: *context.output.status.conditions | []
				_down: [for t in ["Synced", "Ready"] for c in _conditions if c.type == t && c.status != "True" {c}]
				message: [
					for c in _down if c.message != _|_ if c.message != "" {c.message},
					for c in _down if c.reason != _|_ {"\(c.type): \(c.reason)"},
					if len([for c in _conditions if (c.type == "Synced" || c.type == "Ready") && c.status == "True" {c}]) == 2 {"Ready"},
					"Waiting for Crossplane",
				][0]
				"""#
			// Fields the Composition copies onto the composite's status, with ToCompositeFieldPath.
			details: #"""
				if context.output.status.configMapName != _|_ {configMap: context.output.status.configMapName}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "platform.example.com/v1alpha1"
		kind:       "XConfig"
		metadata: name: context.name
		spec: colour: parameter.colour
	}

	parameter: {
		// +usage=Colour to write to the ConfigMap
		colour: *"blue" | "green" | "red"
	}
}
```

Apply it with `vela def apply config.cue`, and teams write `type: config` with `colour: green`. Ship it in an addon
of your own beside the XRD and Composition, so the API and its definition are versioned together.

### The XRD on each line

The two lines' XRDs differ, as Crossplane's do:

| | `crossplane/v1alpha1/xrd` | `crossplane/v2alpha1/xrd` |
| --- | --- | --- |
| Writes | `apiextensions.crossplane.io/v1` | `apiextensions.crossplane.io/v2`; `v1` for `LegacyCluster` |
| Composite | `scope`: `LegacyCluster` only, the default, and not written | `scope`, required: `Namespaced`, `Cluster`, or `LegacyCluster` |
| Claims | `claimNames` | `claimNames` with `scope: LegacyCluster` only |

`LegacyCluster` is Crossplane 2's name for how every Crossplane 1 XRD behaves: cluster-scoped composites, with an
optional namespaced claim. Crossplane 1 has no `scope` field, so `crossplane/v1alpha1/xrd` takes `scope: LegacyCluster` and
writes nothing, which lets an Application set it before moving to Crossplane 2. Each refuses what the other cannot do:
`Namespaced` or `Cluster` on `crossplane/v1alpha1/xrd`, and `claimNames` without `LegacyCluster` on `crossplane/v2alpha1/xrd`.

## Activating managed resources

Crossplane 2 installs a provider's managed resource types only once a ManagedResourceActivationPolicy activates them:

```yaml
    - name: s3
      type: crossplane/v2alpha1/activation-policy
      properties:
        activate: ["*.s3.aws.m.upbound.io"]
```

The definition is only in the `crossplane/v2alpha1` line.

## Moving from Crossplane 1 to 2

Crossplane supports upgrading 1.20 to 2.x in place. Before you do, follow
[Crossplane's upgrade guide](https://docs.crossplane.io/latest/guides/upgrade-to-crossplane-v2/): Crossplane 2 refuses
Compositions in the native patch-and-transform mode, ControllerConfigs and external secret stores, none of which the
addon's definitions write. Add `scope: LegacyCluster` to every `crossplane/v1alpha1/xrd` component, with claims or without.
On Crossplane 1 it renders the same XRD, so nothing changes:

```yaml
    - name: xconfigs
      type: crossplane/v1alpha1/xrd
      properties:
        scope: LegacyCluster
        claimNames: {kind: Config, plural: configs}
        # ...as before
```

Then upgrade:

```shell
vela addon upgrade crossplane version=2.5.0
```

The release is upgraded in place, and the addon swaps the `crossplane/v1alpha1` line for `crossplane/v2alpha1`, adding
`activation-policy`. Your claims and composites keep working. Then move each Application to the new line, changing
`crossplane/v1alpha1/<name>` to `crossplane/v2alpha1/<name>` and nothing else:

```yaml
    - name: xconfigs
      type: crossplane/v2alpha1/xrd
      properties:
        scope: LegacyCluster
        claimNames: {kind: Config, plural: configs}
        # ...as before
```

Until it moves, an Application keeps working: a `crossplane/v1alpha1` definition still in use stays installed, marked
deprecated, and an update to the Application is admitted with a warning. A new Application is refused one unless it
opts in with the `app.oam.dev/allow-deprecated` annotation, naming the definition. Once nothing uses the `v1alpha1`
line, the next `vela addon upgrade` removes it; until then `vela addon status crossplane` lists who still uses it.
`crossplane/v2alpha1/xrd` requires `scope`, since an
XRD's scope cannot be changed, so a component moved without `scope: LegacyCluster` fails the same way, naming
`parameter.scope`, and its XRD is left as it is until you add it.

Moving to a namespaced API is a new XRD, migrated by Crossplane's own guide. Crossplane cannot be downgraded, so the
addon does not support a Crossplane 1 `version` on a cluster that has run Crossplane 2.

### From the 0.0.1 experimental addon

The 0.0.1 addon installed Crossplane 1.8.1 through Flux, as the Helm release `crossplane` in `vela-system`.
Crossplane upgrades one minor version at a time, so it cannot move straight to either pinned version: upgrade it to
1.20 by its own path first, raising the `HelmRelease`'s `spec.chart.spec.version` a minor at a time. Then upgrade the
addon, in the namespace 0.0.1 installed into:

```shell
vela addon upgrade crossplane version=1.20.15 namespace=vela-system migration.enabled=true
```

Before the chart, `takeover-001` suspends the 0.0.1 `HelmRelease`, so Flux leaves the release alone when the upgrade
removes it, and records the release for the chart to upgrade in place. Without `migration.enabled=true`, or the
`releaseName` below, the upgrade is refused before anything changes, since the 0.0.1 `HelmRelease` still manages the
release and the chart would clash with it. `release-managed-by-001` refuses the upgrade while `namespace` isn't
`vela-system`. The addon's upgrade rules have no version of 0.0.1's to compare with, so nothing
refuses a Crossplane older than 1.20 here: raise it first, as above. To take it over
yourself instead, suspend the `HelmRelease` and name the release:

```shell
kubectl -n vela-system patch helmrelease crossplane --type=merge -p '{"spec":{"suspend":true}}'
vela addon upgrade crossplane version=1.20.15 namespace=vela-system releaseName=crossplane
```

## Checks and migrations

`vela addon upgrade` refuses a downgrade, a skip of more than one minor version, and Crossplane 2 from anything but
1.20, before anything runs. Those rules are `upgrades:` in the addon's `metadata.cue`, and compare `version` with the
one the addon last installed.

The addon runs its checks and migrations only when they have something to do: on an upgrade from 0.0.1, and whenever
you attach [your own](#your-own-migrations). They run on every cluster the addon deploys to, before the chart (the
`migrate-pre` step) and after it (`migrate-post`), each a Job in `vela-system`. A fresh install and an upgrade from 1.0.0
on run no Job and pull no image. What ran is recorded in the `crossplane-migrate` ConfigMap there, with the release the
chart upgrades, which stays after the upgrade from 0.0.1 so later upgrades keep finding the release it took over.

| Kind | Runs | Does |
| --- | --- | --- |
| Check | always | Refuses an upgrade Crossplane doesn't support, before anything changes |
| Migration | with `migration.enabled=true` | Changes what an earlier version of the addon left, once |

| Name | Kind | What it does |
| --- | --- | --- |
| `release-managed-by-001` | Check | Refuses while the 0.0.1 addon's HelmRelease still manages the release and nothing takes it over |
| `takeover-001` | Migration | Suspends the 0.0.1 HelmRelease and records its release, so the chart upgrades it in place |

A refusal stops the upgrade at that step, and nothing has changed. `vela status addon-crossplane -n vela-system` shows the
step waiting, and the Job's log says why:

```shell
kubectl -n vela-system logs -l app.oam.dev/name=addon-crossplane,batch.kubernetes.io/job-name --tail=3 --prefix
```

The Job keeps retrying, so the upgrade carries on by itself once what it named is fixed, or once you set a `version` it
allows. To do one migration's part yourself instead, switch it off with `migration.<name>=false`.

The Jobs run `ghcr.io/kubevela/addon-migrate:latest`, as the `crossplane-migrate` ServiceAccount, allowed only the
objects the checks and migrations read and write. `migration.image` takes a mirror's copy.

### Your own migrations

A check or migration of your own is a ConfigMap in `vela-system`, labelled for the addon and in the `v1` format, with
one key per entry:

```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: crossplane-team-checks
  namespace: vela-system
  labels:
    addons.oam.dev/migrations-for: crossplane
  annotations:
    addons.oam.dev/migrations-format: v1
data:
  change-window: |
    kind: guard
    description: Refuses an upgrade outside the change window
    template: |
      import "vela/builtin"
      parameter: {}
      if context.to != context.from {
        stop: builtin.#Fail & {$params: message: "upgrades wait for the change window"}
      }
```

Attach it with `migration.attach={crossplane-team-checks}`. An entry's `kind` is `guard` (a check, which always runs) or
`migration`; `phase` is `pre` (the default) or `post`; `from` and `to` limit it to a move between versions, as
`{major, minor, patch}` CUE constraints such as `{major: 1, minor: ">=20"}`. Its `template` is a workflow step, which
sees `context.from`, `context.to`, `context.namespace`, `context.installWith` and `context.planned` (the entries that
will run); `builtin.#Fail` refuses. Checks run before migrations, the addon's before yours; `after: <name>` places a
migration after another, and `replaces: <name>` runs yours in place of one of the addon's. Yours run as the same
ServiceAccount: anything they touch beyond what the addon's do needs a Role of yours bound to it.

## Known limitations

- **VelaUX cannot add these definitions to an application yet.** It lists them by their installed names, such as
  `crossplane-v2alpha1-provider`, and writes that name as the type, which KubeVela refuses for a crate's definition. Write the
  Application in YAML, with the full `crossplane/v2alpha1/provider` type, until VelaUX knows crates.

## Uninstall

```shell
vela addon disable crossplane
```

Crossplane creates its own CRDs rather than shipping them in the chart, so they stay, with every composite and managed
resource. Remove providers' managed resources before disabling, or their cloud resources are left without a controller.
