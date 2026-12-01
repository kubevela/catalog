import "vela/kube"

parameter: {}

_controllers: ["helm", "image-automation", "image-reflector", "kustomize", "source"]

// Each controller's objects, which 3.x applied as its component fluxcd-<controller>-controller.
_objects: [
	for c in _controllers for o in [
		{apiVersion: "apps/v1", kind: "Deployment", name: "fluxcd-\(c)-controller", namespace: context.namespace},
		{apiVersion: "v1", kind: "ServiceAccount", name: "sa-\(c)-controller", namespace: context.namespace},
		{apiVersion: "rbac.authorization.k8s.io/v1", kind: "ClusterRole", name: "\(context.namespace):sa-\(c)-controller"},
		{apiVersion: "rbac.authorization.k8s.io/v1", kind: "ClusterRoleBinding", name: "\(context.namespace):sa-\(c)-controller"},
	] {o & {component: "fluxcd-\(c)-controller"}},
	{apiVersion: "v1", kind: "Service", name: "fluxcd-source-controller", namespace: context.namespace, component: "fluxcd-source-controller"},
]

_key: {for o in _objects {"\(o.kind) \(o.name)": o}}

_reads: {
	for k, o in _key {
		(k): kube.#Read & {$params: value: {
			apiVersion: o.apiVersion
			kind:       o.kind
			metadata: {
				name: o.name
				if o.namespace != _|_ {namespace: o.namespace}
			}
		}}
	}
}

// Only while they are still 3.x's.
objects: {
	for k, o in _key {
		let R = _reads[k]
		if R.$returns != _|_ if R.$returns.err == _|_ if R.$returns.value.metadata.labels != _|_ {
			let L = R.$returns.value.metadata.labels
			if L["app.oam.dev/name"] != _|_ if L["app.oam.dev/component"] != _|_ if L["app.oam.dev/name"] == "addon-fluxcd" if L["app.oam.dev/component"] == o.component {
				(k): kube.#Delete & {$params: value: {
					apiVersion: o.apiVersion
					kind:       o.kind
					metadata: {
						name: o.name
						if o.namespace != _|_ {namespace: o.namespace}
					}
				}}
			}
		}
	}
}
