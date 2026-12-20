## Upgrading from v0.1.0

The experimental envoy-gateway v0.1.0 applied Envoy Gateway's manifests itself, with no chart, and the Gateway API CRDs
of v0.6.0-rc2. Its controller image no longer starts, so nothing serves its Gateways today. 1.0.0 takes that install
over and upgrades it in place, so the Gateway API CRDs, and every Gateway and route in them, stay where they are, and
Envoy Gateway `1.10.0` starts serving them:

```shell
vela addon enable envoy-gateway migration.enabled=true
```

In VelaUX, switch on **Run Migrations** under **Upgrade** and choose **Upgrade**. The upgrade checks the install is as
v0.1.0 made it, removes v0.1.0's Gateway API admission webhook, hands its controller's ConfigMap, Service and
ServiceAccount to the chart, and recreates the controller, whose selector the chart changes and Kubernetes can't. After the chart it
deletes what v0.1.0 left that holds no state. [What an upgrade runs](#what-an-upgrade-runs) lists each step, in order.

The Gateway API CRDs are the gateway-api addon's, which the upgrade enables first. Its CRDs Job takes v0.1.0's
`v0.6.0-rc2` CRDs over in place: v0.1.0 stored GRPCRoutes and ReferenceGrants at `v1alpha2`, which today's CRDs no
longer serve, so it passes them through Gateway API `v0.8.0` and `v1.1.0`, which serve both, writes each object back at
the newer version, and only then applies its own release's. This addon's Job waits for that before the chart. See
[Upgrading](/addons/catalog/gateway-api/upgrading) on the gateway-api addon's pages, and its `crdsURL` where clusters
can't reach GitHub.

The clean-up removes the `gateway-system` namespace with the admission server. It leaves `envoy-gateway-system`, the
Secrets certgen made (the chart's certgen uses them), and v0.1.0's two Envoy CRDs,
`authenticationfilters.gateway.envoyproxy.io` and `envoyproxies.config.gateway.envoyproxy.io`, which Envoy Gateway 1.10
doesn't serve. Delete those two once nothing of yours is in them. v0.1.0 shipped no definitions, so there are none to
replace.

Gateways aren't reconciled between the recreate and the chart's controller starting, usually under a minute. With
v0.1.0's controller not running, nothing was serving them before either.

The steps run as Jobs of `ghcr.io/kubevela/addon-migrate`. Where clusters can't pull from ghcr.io, point
`migration.image` at a mirror's copy. The steps run on each cluster v0.1.0 deployed to. v0.1.0 installed into
`envoy-gateway-system`, so the upgrade keeps that namespace, and refuses another.

### When the upgrade is refused

Without `migration.enabled=true` the upgrade is refused before anything changes:

```
upgrading from envoy-gateway v0.1.0, which applied Envoy Gateway's manifests itself: the chart can't install over
them. Set migration.enabled=true for the addon to take them over in place, recreating the controller, or disable
v0.1.0 first and enable this version fresh
```

When the install doesn't look as v0.1.0 made it, `installed-by-0x` stops the upgrade at `migrate-pre`, changing
nothing, and names what it found. `vela status addon-envoy-gateway -n vela-system` shows the step as not healthy; the
reason is in the Job's log:

```shell
kubectl -n vela-system logs -l app.oam.dev/name=addon-envoy-gateway,batch.kubernetes.io/job-name --tail=3 --prefix
```

```
installed-by-0x refused: envoy-gateway v0.1.0's install in envoy-gateway-system isn't as the addon made it, so the
chart can't take it over safely: Service envoy-gateway is missing. Re-enable v0.1.0 to put them back and upgrade
again, or disable v0.1.0 and enable this version fresh
```

### If it fails part-way

A failure after the takeover started (the chart failing to install, say) leaves the CRDs, every Gateway and route, and
`envoy-gateway-system` in place. Fix the cause and run the upgrade again: the takeover picks up where it stopped. Don't
go back: once gateway-api's CRDs Job has run, re-enabling v0.1.0 is refused, as its Gateway API CRDs don't serve the versions the
objects are now stored at. The refusal changes nothing, so upgrading again still works.
