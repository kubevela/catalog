## Upgrading from 0.1.0

The experimental argocd 0.1.0 applied Argo CD `2.3.3`'s manifests itself, with no chart. 1.0.0 takes that install over
and upgrades it in place to Argo CD `3.6.3`, so the CRDs, every Argo CD Application and AppProject, and what they
deployed stay where they are throughout:

```shell
vela addon enable argocd migration.enabled=true
```

In VelaUX, switch on **Run Migrations** under **Upgrade** and choose **Upgrade**. On every cluster 0.1.0 deployed to,
the upgrade checks the install is as 0.1.0 made it, hands what the chart renders under the same names (the CRDs, the
ConfigMaps and `argocd-secret`, Redis, and the application controller's RBAC) to the chart, and recreates the
application controller and repo server, whose selectors the chart changes and Kubernetes can't. After the chart it
deletes what 0.1.0 left that holds no state. [What an upgrade runs](#what-an-upgrade-runs) lists each step, in order.
The `argocd` namespace and the `default` AppProject are left in place, released from the addon.

KubeVela's addon upgrade deletes 0.1.0's definitions, since 1.0.0 doesn't ship them. 1.0.0 replaces them like this:

| 0.1.0 definition | In 1.0.0 |
| --- | --- |
| `argo-app` | `argocd/v1alpha1/application` |
| `helm` | `argocd/v1alpha1/application`, with `chart` and `repoURL`. 0.1.0's `helm` also clashed with the fluxcd addon's definition of the same name. |
| `argocd-cluster-credential` | `argocd/v1alpha1/cluster`, for a cluster Argo CD signs in to with a cloud identity (EKS, GKE or AKS). A cluster with a static token or client certificate takes a cluster Secret you write yourself: see [Clusters](/addons/catalog/argocd/guide#clusters). |
| `argocd-repository-credential` | `argocd/v1alpha1/repository`, which takes no credentials: they go in a `repo-creds` Secret you write yourself. See [Repositories and their credentials](/addons/catalog/argocd/guide#repositories-and-their-credentials). |
| `argocd-project` | `argocd/v1alpha1/app-project`. 0.1.0's never applied on KubeVela 1.12. |

A 0.1.0 definition an Application still uses is kept, marked deprecated, until the Application moves off it, so the
upgrade breaks nothing. It still belongs to the addon, so disabling argocd deletes it.

Where the fluxcd addon runs too, 0.1.0's `helm` replaced fluxcd's when 0.1.0 was enabled, so the upgrade leaves the
cluster with no `helm` definition. Put fluxcd's back afterwards:

```shell
vela addon upgrade fluxcd
```

Argo CD stops syncing between the recreate and the chart's new controller starting, usually under a minute. What it
deployed keeps running: nothing is deleted, only not reconciled until the new controller catches up.

The steps run as Jobs of `ghcr.io/kubevela/addon-migrate`. Where clusters can't pull from ghcr.io, point
`migration.image` at a mirror's copy.

### When the upgrade is refused

Without `migration.enabled=true` the upgrade is refused before anything changes:

```
upgrading from argocd 0.1.0, which applied Argo CD's manifests itself: the chart can't install over them. Set
migration.enabled=true for the addon to take them over in place, recreating the application controller and repo
server, or disable 0.1.0 first and enable this version fresh
```

When the install doesn't look as 0.1.0 made it, `installed-by-0x` stops the upgrade at `migrate-pre`, changing
nothing, and names what it found. `vela status addon-argocd -n vela-system` shows the step as not healthy; the reason is
in the Job's log:

```shell
kubectl -n vela-system logs -l app.oam.dev/name=addon-argocd,batch.kubernetes.io/job-name --tail=3 --prefix
```

```
installed-by-0x refused: argocd 0.1.0's install in argocd isn't as the addon made it, so the chart can't take it over
safely: ConfigMap argocd-gpg-keys-cm is missing. Re-enable 0.1.0 to put them back and upgrade again, or disable 0.1.0
and enable this version fresh
```

### If it fails part-way

A failure after the takeover started (the chart failing to install, say) leaves the CRDs, the Argo CD Applications and
what they deployed in place. Fix the cause and run the upgrade again: the takeover picks up where it stopped. Don't go
back: once the chart has started, re-enabling 0.1.0 leaves its application controller crash-looping, as Argo CD 2.3.3
refuses the settings the chart wrote into `argocd-cm`.
