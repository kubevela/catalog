import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

// With multiKueue set, the ClusterProfile CRD, which Kueue looks for only when it starts.
if context.multiKueue {
	_crd: kube.#Read & {$params: value: {apiVersion: "apiextensions.k8s.io/v1", kind: "CustomResourceDefinition", metadata: name: "clusterprofiles.multicluster.x-k8s.io"}}
	if _crd.$returns != _|_ {
		let R = _crd.$returns
		let Served = [if R.err == _|_ for v in *R.value.spec.versions | [] if v.served {v.name}]
		let Found = [
			if R.err != _|_ {"it isn't installed"},
			if len([for v in Served if v == "v1alpha2" {v}]) == 0 {"it serves \(strings.Join(Served, ", ")) only"},
		]
		if len(Found) > 0 {
			missing: builtin.#Fail & {$params: message: "multiKueue needs the ClusterProfile CRD clusterprofiles.multicluster.x-k8s.io serving v1alpha2 (cluster-inventory-api v0.2.0 or later) before Kueue starts, as Kueue looks for it only then, and \(Found[0]). Nothing was changed. Install it from your cluster inventory, or kubectl apply cluster-inventory-api's config/crd/bases/multicluster.x-k8s.io_clusterprofiles.yaml, then enable again"}
		}
	}
}
