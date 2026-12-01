import "vela/kube"

parameter: {}

// 3.x's CRDs, the image and kustomize ones only where onlyHelmComponents was off.
_objects: [
	for n in ["buckets", "gitrepositories", "helmcharts", "helmrepositories", "ocirepositories"] {"\(n).source.toolkit.fluxcd.io"},
	"helmreleases.helm.toolkit.fluxcd.io",
	"kustomizations.kustomize.toolkit.fluxcd.io",
	for n in ["imagepolicies", "imagerepositories", "imageupdateautomations"] {"\(n).image.toolkit.fluxcd.io"},
]

_release: [if context.releaseName != _|_ {context.releaseName}, "fluxcd"][0]

_meta: {
	labels: "app.kubernetes.io/managed-by": "Helm"
	annotations: {
		"meta.helm.sh/release-name":      _release
		"meta.helm.sh/release-namespace": context.namespace
	}
}

_reads: {
	for n in _objects {
		(n): kube.#Read & {$params: value: {apiVersion: "apiextensions.k8s.io/v1", kind: "CustomResourceDefinition", metadata: name: n}}
	}
}

crds: {
	for n in _objects {
		let R = _reads[n]
		if R.$returns != _|_ if R.$returns.err == _|_ {
			(n): kube.#Patch & {$params: {
				value: {apiVersion: "apiextensions.k8s.io/v1", kind: "CustomResourceDefinition", metadata: name: n}
				patch: metadata: _meta
			}}
		}
	}
}

binding: kube.#Patch & {$params: {
	value: {apiVersion: "rbac.authorization.k8s.io/v1", kind: "ClusterRoleBinding", metadata: name: "cluster-reconciler"}
	patch: metadata: _meta
}}
