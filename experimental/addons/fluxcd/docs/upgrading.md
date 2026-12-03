## Upgrading from 3.x

This addon has the same name as the verified fluxcd addon, 3.x, and a higher version, 4.0.0. With the experimental
registry added, `vela addon upgrade fluxcd`, and any addon that depends on fluxcd, take 4.0.0.

3.x applied Flux 2.1's CRDs and controllers itself, with no chart, and stored most of Flux's objects at beta API
versions Flux 2.10 no longer serves. 4.0.0 takes that install over and upgrades it in place, so the CRDs, every
HelmRelease, Kustomization, source and image object, and what they deployed stay where they are throughout:

```shell
vela addon upgrade fluxcd migration.enabled=true
```

In VelaUX, switch on **Run Migrations** under **Upgrade** and choose **Upgrade**. On every cluster 3.x deployed to, the
upgrade checks the install is as 3.x made it, stops 3.x's controllers, and hands its CRDs to the chart before the chart
installs, then deletes what 3.x left that holds no state. [What an upgrade runs](#what-an-upgrade-runs) lists each step,
in order.

Before the chart, a Job, `fluxcd-crd-hops-<hash>` in `vela-system`, moves the objects to the versions today's CRDs
store. No one Flux release serves both 3.x's versions and today's, so it goes in two hops: it applies Flux 2.6's CRDs
and runs `flux migrate`, which stores every object again at the CRD's storage version, then does the same with Flux
2.7's. Only then does the chart install, with Flux 2.10's CRDs and controllers. Each hop applies a CRD only where the
cluster has it, so an install with `onlyHelmComponents` gets no image CRDs.

The Job downloads each controller's CRDs from its GitHub release, pinned to the versions in the flux2 charts 2.16.4
and 2.17.2. Where clusters can't reach GitHub, put a mirror behind `fluxReleasesURL`, laid out as
`<fluxReleasesURL>/<controller>/releases/download/<version>/<controller>.crds.yaml`. It takes `flux` from the
`ghcr.io/fluxcd/flux-cli` image, pinned by digest, which `imageRegistry` moves with Flux's other images. It may only
read CRDs, patch Flux's own, and read and rewrite Flux's objects.

The namespace and the CRDs are left in place. The new helm controller picks up each HelmRelease from its Helm release
history, and the new source controller serves each source's artifact again once it has reconciled it.

Nothing reconciles Flux's objects from when 3.x's controllers stop until the chart's controllers start, usually a few
minutes. What Flux deployed keeps running: nothing is deleted, only not reconciled until the new controllers catch up.

4.0.0's `helm`, `kustomize` and the other verified definitions write Flux 2.10's APIs. They are applied when the
upgrade starts, so an Application using them that reconciles before the first hop is done fails to apply and retries.

The steps run as Jobs of `ghcr.io/kubevela/addon-migrate`. Where clusters can't pull from ghcr.io, point
`migration.image` at a mirror's copy.

### When the upgrade is refused

Without `migration.enabled=true` the upgrade is refused before anything changes:

```
upgrading from fluxcd 3.x, which applied Flux's manifests itself: the chart can't install over them. Set
migration.enabled=true for the addon to take them over in place, moving Flux's objects to the API versions it serves
today, or disable 3.x first and enable this version fresh
```

With `installWith=argo` it is refused too, as the takeover runs through the Helm release the `vela` installer keeps.
Upgrade with `installWith=vela` first, then move to `argo`.

When the install doesn't look as 3.x made it, `installed-by-3x` stops the upgrade at `migrate-pre`, changing nothing,
and names what it found. `vela status addon-fluxcd -n vela-system` shows the step as not healthy; the reason is in the
Job's log:

```shell
kubectl -n vela-system logs -l app.oam.dev/name=addon-fluxcd,batch.kubernetes.io/job-name --tail=3 --prefix
```

```
installed-by-3x refused: fluxcd 3.x's install in flux-system isn't as the addon made it, so the chart can't take it
over safely: CustomResourceDefinition helmreleases.helm.toolkit.fluxcd.io is not the 3.x addon's. Re-enable 3.x to put
them back and upgrade again, or disable 3.x and enable this version fresh
```

### If it fails part-way

A failure after the takeover started (the chart failing to install, say) leaves the CRDs, every Flux object and what
they deployed in place, with no Flux controller running. Fix the cause and run the upgrade again: the takeover picks up
where it stopped, and the CRD hops, once done, aren't repeated. Don't go back: once the CRD hops have run,
re-enabling 3.x brings back controllers that crash-loop, since the CRDs no longer serve their APIs.

## Switching to the Flux Operator

A running install on the `flux2` chart moves to the Flux Operator in place, keeping the CRDs, every HelmRelease,
Kustomization and source, and what they deployed:

```shell
vela addon upgrade fluxcd operator=true migration.enabled=true
```

In VelaUX, switch on **Install with the Flux Operator** and **Run Migrations** under **Upgrade**, and choose
**Upgrade**. Before the operator's chart replaces the `flux2` release, the addon marks the release's objects
`helm.sh/resource-policy: keep` and releases them from the addon's Application, so neither Helm nor KubeVela deletes
them. The operator installs, then the FluxInstance, which takes Flux's controllers and CRDs over where they stand, as
the operator's own migration from a `flux bootstrap` install does. Once the FluxInstance lists them as its own, the
addon takes the keep off what it took over and deletes the chart's objects it replaced with its own, the cluster roles
and bindings named for the namespace. [What an upgrade runs](#what-an-upgrade-runs) lists each step.

Flux keeps reconciling throughout: the chart's controllers run until the FluxInstance rolls its own out in their place.

A 3.x install can't switch straight to the operator: the takeover of 3.x's objects runs on the chart route. Upgrade to
4.0.0 on the chart first, as [above](#upgrading-from-3x), then switch.

## Switching back to the chart

A running install on the Flux Operator moves to the `flux2` chart the same way:

```shell
vela addon upgrade fluxcd operator=false migration.enabled=true
```

Before the chart installs, the addon sets `fluxcd.controlplane.io/reconcile: disabled` on the FluxInstance and deletes
it, which then uninstalls nothing, and marks Flux's controllers and CRDs as the `flux2` release's, so the chart adopts
them in place. The operator's chart goes after, leaving its CRDs.

Nothing reconciles Flux's objects from when the FluxInstance is deleted until the chart's controllers roll out, usually
under a minute. What Flux deployed keeps running.

The operator's own cluster roles and bindings, named for the namespace, and its four CRDs stay behind: the chart has
its own roles. Delete them by hand if you want them gone. Flux's CRDs keep the operator's
`fluxcd.controlplane.io/prune: disabled` annotation, which nothing reads once the operator has gone.

### When a switch is refused

Without `migration.enabled=true` a switch is refused before anything changes, naming the direction:

```
switching a running Flux from the flux2 chart to the Flux Operator: moving the release to the operator's chart would
delete Flux's controllers, and with keepCRDs off its CRDs and every Flux object with them. Set migration.enabled=true
for the addon to hand them to the FluxInstance in place, or disable the addon and enable it again with operator=true
```

A switch with `installWith=argo` is refused the same way, as it hands Flux's objects over through the Helm releases
the `vela` installer keeps. Switch with `installWith=vela`, then move to `argo`.

When the install doesn't look as the addon made it on the route it is leaving, `installed-by-chart` or
`installed-by-operator` stops the switch at `migrate-pre`, changing nothing, and names what it found, read from the
Job's log as [above](#when-the-upgrade-is-refused).

Each switch runs once in each direction for an install: its steps are recorded as done. A second switch the same way
(chart to operator, back, and to the operator again) is refused by its check, which names the entry to remove from the
`migrations` key of the ConfigMap `vela-system/fluxcd-migrate` to run it again.

### If a switch fails part-way

To the operator: until the FluxInstance takes the objects over, the chart's controllers keep running, released from
the addon but marked keep. Fix the cause and run the same upgrade again; the switch picks up where it stopped.

Back to the chart: once the FluxInstance is deleted, nothing reconciles until the chart installs. Fix the cause and run
the same upgrade again. Don't switch back to the operator in between: its FluxInstance would find the objects marked
as the chart's.
