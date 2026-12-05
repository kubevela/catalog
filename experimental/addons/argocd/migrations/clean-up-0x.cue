import "vela/kube"

parameter: {}

// 0.1.0's objects the chart doesn't render, none holding state. Only while they are still 0.1.0's.
_objects: [
	for n in ["argocd-application-controller-network-policy", "argocd-redis-network-policy", "argocd-repo-server-network-policy"] {
		{apiVersion: "networking.k8s.io/v1", kind: "NetworkPolicy", name: n}
	},
	{apiVersion: "v1", kind: "Service", name: "argocd-metrics"},
	{apiVersion: "v1", kind: "ServiceAccount", name: "argocd-redis"},
	{apiVersion: "rbac.authorization.k8s.io/v1", kind: "RoleBinding", name: "argocd-redis"},
]

_reads: {
	for o in _objects {
		"\(o.kind) \(o.name)": kube.#Read & {$params: value: {apiVersion: o.apiVersion, kind: o.kind, metadata: {name: o.name, namespace: context.namespace}}}
	}
}

objects: {
	for o in _objects {
		let R = _reads["\(o.kind) \(o.name)"]
		if R.$returns != _|_ if R.$returns.err == _|_ if R.$returns.value.metadata.labels != _|_ if R.$returns.value.metadata.labels["app.oam.dev/component"] != _|_ if R.$returns.value.metadata.labels["app.oam.dev/component"] == "argocd-resources" {
			"\(o.kind) \(o.name)": kube.#Delete & {$params: value: {apiVersion: o.apiVersion, kind: o.kind, metadata: {name: o.name, namespace: context.namespace}}}
		}
	}
}
