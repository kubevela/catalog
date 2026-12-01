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

// 0.1.0's definitions: argocd-project fails admission on 1.12, and helm clashes with the fluxcd addon's. Only those the
// 0.1.0 addon owns, and only once no Application names them.
_definitions: ["argo-app", "argocd-cluster-credential", "argocd-project", "argocd-repository-credential", "helm"]

_apps: kube.#List & {$params: resource: {apiVersion: "core.oam.dev/v1beta1", kind: "Application"}}
_used: {
	if _apps.$returns != _|_ if _apps.$returns.err == _|_ if _apps.$returns.values.items != _|_ {
		for a in _apps.$returns.values.items if a.spec.components != _|_ for c in a.spec.components {(c.type): true}
	}
}
_defs: {
	for n in _definitions {
		(n): kube.#Read & {$params: value: {apiVersion: "core.oam.dev/v1beta1", kind: "ComponentDefinition", metadata: {name: n, namespace: "vela-system"}}}
	}
}

definitions: {
	if _apps.$returns != _|_ if _apps.$returns.err == _|_ {
		for n in _definitions {
			let R = _defs[n]
			if _used[n] == _|_ if R.$returns != _|_ if R.$returns.err == _|_ if R.$returns.value.metadata.ownerReferences != _|_ {
				let Owned = [for o in R.$returns.value.metadata.ownerReferences if o.kind == "Application" if o.name == "addon-argocd" {o}]
				if len(Owned) > 0 {
					(n): kube.#Delete & {$params: value: {apiVersion: "core.oam.dev/v1beta1", kind: "ComponentDefinition", metadata: {name: n, namespace: "vela-system"}}}
				}
			}
		}
	}
}
