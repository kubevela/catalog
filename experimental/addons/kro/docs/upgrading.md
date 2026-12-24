This is the addon's first version, so there is no earlier kro addon to upgrade from. kro is pre-1.0 and any minor can
change its API, so each later kro minor comes with a version of the addon that lists its CRDs: `version` refuses a kro
newer than the addon knows.

## Moving from a kro you installed yourself

Uninstall your own kro first, so two controllers don't reconcile the same RGDs. Helm never deletes a chart's `crds/`,
so `helm uninstall` leaves kro's CRDs, and every RGD, instance and resource in place while no controller runs; then
enable the addon, whose CRDs Job applies the CRDs again and whose kro takes them up.

```shell
helm uninstall kro -n kro-system
vela addon enable kro
```
