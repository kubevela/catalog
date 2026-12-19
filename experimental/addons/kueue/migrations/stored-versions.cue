import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

// Each of Kueue's CRDs by name: a cluster without Kueue has none, and passes.
if context.minor == "21" {
	_reads: {
		for i, n in context.crds {
			"\(i)": kube.#Read & {$params: value: {apiVersion: "apiextensions.k8s.io/v1", kind: "CustomResourceDefinition", metadata: name: n}}
		}
	}
	if len([for _, r in _reads if r.$returns != _|_ {r}]) == len(context.crds) {
		let Stale = [for i, n in context.crds
			let R = _reads["\(i)"].$returns
			if R.err == _|_
			if R.value.status != _|_ if R.value.status.storedVersions != _|_
			if len([for v in R.value.status.storedVersions if v == "v1beta1" {v}]) > 0 {n}]
		if len(Stale) > 0 {
			stale: builtin.#Fail & {$params: message: "Kueue's CRDs on this cluster still list v1beta1 as stored (\(strings.Join(Stale, ", "))), which Kueue 0.21 refuses. Nothing was changed. Run Kueue's hack/migrate-to-v1beta2.sh and drop v1beta1 from each CRD's status.storedVersions, or enable with version=0.20.11 first"}
		}
	}
}
