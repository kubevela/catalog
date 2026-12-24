## Upgrading from 1.0.0

The experimental volcano 1.0.0 applied Volcano's manifests itself, with no chart, its images at `:latest`, so what a
1.0.0 cluster runs depends on when it last pulled them. As released, it no longer runs: today's `:latest` images need
access its manifests never grant (leases for leader election, among others), so Volcano's controllers and scheduler
never start, queues never open, and every Volcano Job is refused. Upgrading to 2.0.0 fixes those installs too. 2.0.0 takes that install over and upgrades it in place, so
Volcano's CRDs, and every Volcano Job, Queue and PodGroup in them, stay where they are, and Volcano `1.16.1` runs them:

```shell
vela addon enable volcano migration.enabled=true
```

In VelaUX, switch on **Run Migrations** under **Upgrade** and choose **Upgrade**. Without it, the upgrade is refused
before anything changes, as KubeVela would otherwise delete what 1.0.0 applied, its CRDs and every Volcano Job and Queue
with them.

The upgrade checks the install is as 1.0.0 made it, deletes 1.0.0's seven admission webhook configurations, and hands
what the chart renders under the same names, its CRDs, Deployments, Services, ConfigMaps and access, to the chart's
release, marking the CRDs to be kept. The chart then upgrades them in place and makes its own webhooks. After the chart
it deletes 1.0.0's admission Job and its empty `volcano-monitoring` namespace. [What an upgrade runs](#what-an-upgrade-runs)
lists each step, in order.

Volcano Jobs and Queues aren't checked by Volcano's webhooks between the first step and the chart's webhooks coming up,
usually under a minute, and nothing schedules new pods while the scheduler restarts. Jobs already running keep running.
Applications using 1.0.0's `volcano-job`, `volcano-queue` and `volcano-pod-group` keep working: the definitions ship as
they were.

The steps run as Jobs of `ghcr.io/kubevela/addon-migrate`. Where clusters can't pull from ghcr.io, point
`migration.image` at a mirror's copy. The steps run on each cluster 1.0.0 deployed to. 1.0.0 ran Volcano in
`volcano-system`, whatever its `namespace` said, so the upgrade keeps that namespace and refuses another, and keeps the
release name `volcano`, which the chart names Volcano's objects after.

### When the upgrade is refused

Without `migration.enabled=true`:

```
upgrading from volcano 1.0.0, which applied Volcano's manifests itself: the chart can't install over them. Set
migration.enabled=true for the addon to take them over in place, keeping every Volcano Job and Queue, or disable 1.0.0
first and enable this version fresh
```

When the install doesn't look as 1.0.0 made it, `installed-by-1x` stops the upgrade at `migrate-pre`, changing nothing,
and names what it found. `vela status addon-volcano -n vela-system` shows the step as not healthy; the reason is in the
Job's log:

```shell
kubectl -n vela-system logs -l app.oam.dev/name=addon-volcano,batch.kubernetes.io/job-name --tail=3 --prefix
```

### If it fails part-way

A failure after the takeover started (the chart failing to install, say) leaves the CRDs, every Volcano Job and Queue,
and `volcano-system` in place. Fix the cause and run the upgrade again: the takeover picks up where it stopped.
