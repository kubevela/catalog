## Already running envoy-gateway?

If envoy-gateway is already on the cluster, how the addon takes it on depends on what put it there. The addon installs a
Helm release for each of its charts, named after the chart (or `releaseName`), in its namespace, so the question is
whether something else already holds one of those releases.

| It's running from | `installWith=vela` or `flux` | `installWith=argo` |
| --- | --- | --- |
| A plain `helm install`, under the addon's release name and namespace | Taken over in place: Helm upgrades the release, keeping the same objects | Taken over in place; the addon then clears the Helm release record, as [Argo CD keeps none](#on-argo-helm-records-are-cleared) |
| Your own Argo CD Application | Refused: [let the Application go](#your-own-argo-cd-application) first | Refused: [let the Application go](#your-own-argo-cd-application) first |
| Your own Flux HelmRelease | Refused: [let the HelmRelease go](#your-own-flux-helmrelease) first | Refused: [let the HelmRelease go](#your-own-flux-helmrelease) first |
| Something else (an operator, your cloud provider) | Enable with `chartInstall=false`, which installs the definitions alone and leaves the install where it is | The same |

Once the addon has taken a release over it owns it: disabling the addon uninstalls envoy-gateway, the same as one the
addon installed itself. The CRDs stay, as they do for every install.

CRDs the addon's own Argo CD Application created stay when the addon is disabled, with none of Helm's marks, and Helm
won't take a CRD into a release without them. So when the addon is enabled again with `installWith=vela`, it gives those
CRDs Helm's marks first, through a short Job in `vela-system` that may read and mark those CRDs, by name, and nothing
else; that access goes once the Job has finished. Where Argo CD left nothing on a CRD to say whose it is, the Job
renders the addon's charts with its values to find out, so the Job needs to reach the chart repository, as the install
itself does. Flux takes them over as they are.

### What the addon refuses

Two installers on one release fight over it for good. Argo CD's self-heal puts its own values back after every Helm
upgrade, and two HelmReleases upgrade the release in turn on every reconcile, while both report healthy. So before it
installs anything, on a fresh enable, when `chartInstall` goes from `false` to `true`, and on any change of
`installWith`, the addon checks for another owner and refuses with the commands to let it go:

- an Argo CD Application, other than the addon's own, deploying to this cluster into the addon's namespace, from the
  addon's chart or naming its release (Argo CD names a release after its Application when `helm.releaseName` isn't
  set);
- a Flux HelmRelease, other than the addon's own, on this cluster, whose release is the addon's: its `releaseName`,
  else `<targetNamespace>-<name>`, else its name, kept in its `storageNamespace`, else its `targetNamespace`, else its
  own namespace.

The check reads the hub cluster only. Where the addon installs on other clusters too (`clusters`), an Argo CD or Flux
on one of those isn't seen: let it go there before enabling.

The check reads HelmRelease v2, which Flux serves from 2.3 on. On an older Flux, check for a HelmRelease yourself.

### Your own Argo CD Application

Let the Application go without deleting what it installed, then enable the addon. Do it in this order: an Application
deleted with its finalizer has Argo CD delete everything it applied, envoy-gateway included. And do it with no sync
running, since Argo CD runs a chart's Helm hooks as sync hooks: one still running when the Application goes keeps
Argo CD's hook finalizer for good, and the addon's install of the same hook waits on it until it times out.

```shell
app=my-app   # your Application
kubectl -n argocd get applications.argoproj.io "$app" -o jsonpath='{.status.operationState.phase}'   # not Running
kubectl -n argocd patch applications.argoproj.io "$app" --type=json \
  -p '[{"op":"remove","path":"/metadata/finalizers"}]'
kubectl -n argocd delete applications.argoproj.io "$app"   # envoy-gateway keeps running
```

If it went mid-sync anyway, clear the hook finalizer from what Argo CD left in the addon's namespace:

```shell
namespace=envoy-gateway-system   # the addon's namespace by default: use yours
kubectl -n "$namespace" get jobs,pods,serviceaccounts,roles,rolebindings -o json |
  jq -r '.items[] | select(.metadata.finalizers // [] | index("argocd.argoproj.io/hook-finalizer")) | "\(.kind)/\(.metadata.name)"' |
  while read -r ref; do
    kubectl -n "$namespace" patch "$ref" --type=json -p '[{"op":"remove","path":"/metadata/finalizers"}]'
  done
```

With `installWith=flux` or `argo`, enable the addon now. With `installWith=vela`, Helm won't take over objects that
carry no Helm ownership, and Argo CD applies a chart without it, so mark what the Application applied as the Helm
release's before you delete the Application. Read the list from the Application while it still exists, and use the
addon's release name and namespace:

```shell
release=envoy-gateway namespace=envoy-gateway-system   # the addon's release and namespace by default: use yours
kubectl -n argocd get applications.argoproj.io "$app" -o json |
  jq -r '.status.resources[] | "\(.kind)\(if (.group // "") != "" then "." + .group else "" end)/\(.name) \(.namespace // "")"' |
  while read -r ref ns; do
    kubectl ${ns:+-n "$ns"} label "$ref" app.kubernetes.io/managed-by=Helm --overwrite
    kubectl ${ns:+-n "$ns"} annotate "$ref" meta.helm.sh/release-name="$release" \
      meta.helm.sh/release-namespace="$namespace" --overwrite
  done
```

### Your own Flux HelmRelease

Suspend the HelmRelease, then delete it and its source, then enable the addon. Do it in this order: a HelmRelease
deleted while it isn't suspended has Flux uninstall the release, envoy-gateway with it.

```shell
ns=my-namespace hr=my-release repo=my-repository   # your HelmRelease and its HelmRepository
kubectl -n "$ns" patch helmreleases.helm.toolkit.fluxcd.io "$hr" --type=merge -p '{"spec":{"suspend":true}}'
kubectl -n "$ns" delete helmreleases.helm.toolkit.fluxcd.io "$hr"     # suspended: no uninstall
kubectl -n "$ns" delete helmrepositories.source.toolkit.fluxcd.io "$repo"
```

With `installWith=argo`, the release record the HelmRelease leaves is cleared once Argo CD has the charts up, as
below.

### On argo, Helm records are cleared

Argo CD applies a chart without Helm's records, so a release a plain `helm install`, a HelmRelease or the addon itself
with `installWith=vela` made would stay `deployed` in `helm list` after Argo CD takes its objects over, with nothing
behind it. So once Argo CD has every chart up, the addon deletes each release's Helm records, the Secrets labelled
`owner=helm` and `name=<release>` in its namespace, and nothing else. Never `helm uninstall` such a release yourself:
that deletes what Argo CD now runs.
