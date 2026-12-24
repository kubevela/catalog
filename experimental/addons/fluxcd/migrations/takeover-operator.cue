import "vela/kube"

parameter: {}

_release: [if context.releaseName != _|_ {context.releaseName}, "fluxcd"][0]

// The objects the flux2 chart installs, by name; the FluxInstance installs most of them under the same names.
_objects: [
	for n in ["helm-controller", "image-automation-controller", "image-reflector-controller", "kustomize-controller", "notification-controller", "source-controller", "source-watcher"] {
		{apiVersion: "apps/v1", kind: "Deployment", name: n, namespaced: true}
	},
	for n in ["helm-controller", "image-automation-controller", "image-reflector-controller", "kustomize-controller", "notification-controller", "source-controller", "source-watcher-controller"] {
		{apiVersion: "v1", kind: "ServiceAccount", name: n, namespaced: true}
	},
	for n in ["notification-controller", "source-controller", "source-watcher", "webhook-receiver"] {
		{apiVersion: "v1", kind: "Service", name: n, namespaced: true}
	},
	for n in ["allow-egress", "allow-scraping", "allow-webhooks"] {
		{apiVersion: "networking.k8s.io/v1", kind: "NetworkPolicy", name: n, namespaced: true}
	},
	for n in ["crd-controller", "flux-edit", "flux-view"] {
		{apiVersion: "rbac.authorization.k8s.io/v1", kind: "ClusterRole", name: n, namespaced: false}
	},
	for n in ["cluster-reconciler", "crd-controller"] {
		{apiVersion: "rbac.authorization.k8s.io/v1", kind: "ClusterRoleBinding", name: n, namespaced: false}
	},
	for n in [
		"alerts.notification.toolkit.fluxcd.io",
		"artifactgenerators.source.extensions.fluxcd.io",
		for n in ["buckets", "externalartifacts", "gitrepositories", "helmcharts"] {"\(n).source.toolkit.fluxcd.io"},
		"helmreleases.helm.toolkit.fluxcd.io",
		"helmrepositories.source.toolkit.fluxcd.io",
		for n in ["imagepolicies", "imagerepositories", "imageupdateautomations"] {"\(n).image.toolkit.fluxcd.io"},
		"kustomizations.kustomize.toolkit.fluxcd.io",
		"ocirepositories.source.toolkit.fluxcd.io",
		for n in ["providers", "receivers"] {"\(n).notification.toolkit.fluxcd.io"},
	] {
		{apiVersion: "apiextensions.k8s.io/v1", kind: "CustomResourceDefinition", name: n, namespaced: false}
	},
]

_reads: {
	for o in _objects {
		"\(o.kind) \(o.name)": kube.#Read & {$params: value: {
			apiVersion: o.apiVersion
			kind:       o.kind
			metadata: {
				name: o.name
				if o.namespaced {namespace: context.namespace}
			}
		}}
	}
}

// Those that exist: the chart creates the rest.
stamp: {
	for o in _objects {
		let R = _reads["\(o.kind) \(o.name)"]
		if R.$returns != _|_ if R.$returns.err == _|_ {
			let L = [if R.$returns.value.metadata.labels != _|_ {R.$returns.value.metadata.labels}, {}][0]
			"\(o.kind) \(o.name)": kube.#Patch & {$params: {
				value: {
					apiVersion: o.apiVersion
					kind:       o.kind
					metadata: {
						name: o.name
						if o.namespaced {namespace: context.namespace}
					}
				}
				patch: metadata: {
					// The operator labels what it installs as its own, and Helm adopts only what is labelled as Helm's.
					// +patchStrategy=retainKeys
					labels: {
						for k, v in L if k != "app.kubernetes.io/managed-by" {(k): v}
						"app.kubernetes.io/managed-by": "Helm"
					}
					annotations: {
						"meta.helm.sh/release-name":      _release
						"meta.helm.sh/release-namespace": context.namespace
					}
				}
			}}
		}
	}
}
