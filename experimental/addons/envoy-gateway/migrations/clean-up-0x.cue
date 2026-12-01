import "vela/kube"

parameter: {}

// v0.1.0's objects the chart doesn't render, none holding state. Only while they are still v0.1.0's: some names are
// generic enough to be another install's.
_objects: [
	for n in ["envoy-gateway-role", "gateway-api-admission", "metrics-reader", "proxy-role"] {
		{apiVersion: "rbac.authorization.k8s.io/v1", kind: "ClusterRole", name: n}
	},
	for n in ["envoy-gateway-rolebinding", "gateway-api-admission", "proxy-rolebinding"] {
		{apiVersion: "rbac.authorization.k8s.io/v1", kind: "ClusterRoleBinding", name: n}
	},
	for n in ["certgen", "infra-manager", "leader-election-role"] {
		{apiVersion: "rbac.authorization.k8s.io/v1", kind: "Role", name: n, namespace: context.namespace}
	},
	for n in ["certgen", "infra-manager", "leader-election-rolebinding"] {
		{apiVersion: "rbac.authorization.k8s.io/v1", kind: "RoleBinding", name: n, namespace: context.namespace}
	},
	{apiVersion: "v1", kind: "ServiceAccount", name: "certgen", namespace: context.namespace},
	{apiVersion: "v1", kind: "Service", name: "envoy-gateway-metrics-service", namespace: context.namespace},
	{apiVersion: "rbac.authorization.k8s.io/v1", kind: "Role", name: "gateway-api-admission", namespace: "gateway-system"},
	{apiVersion: "rbac.authorization.k8s.io/v1", kind: "RoleBinding", name: "gateway-api-admission", namespace: "gateway-system"},
	{apiVersion: "v1", kind: "ServiceAccount", name: "gateway-api-admission", namespace: "gateway-system"},
	{apiVersion: "v1", kind: "Service", name: "gateway-api-admission-server", namespace: "gateway-system"},
	{apiVersion: "apps/v1", kind: "Deployment", name: "gateway-api-admission-server", namespace: "gateway-system"},
	for n in ["gateway-api-admission", "gateway-api-admission-patch"] {
		{apiVersion: "batch/v1", kind: "Job", name: n, namespace: "gateway-system"}
	},
	// Only the admission server and its certificate lived here.
	{apiVersion: "v1", kind: "Namespace", name: "gateway-system"},
]

_key: {
	for o in _objects {
		(o.kind + " " + [if o.namespace != _|_ {o.namespace + "/"}, ""][0] + o.name): o
	}
}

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

objects: {
	for k, o in _key {
		let R = _reads[k]
		if R.$returns != _|_ if R.$returns.err == _|_ if R.$returns.value.metadata.labels != _|_ {
			let L = R.$returns.value.metadata.labels
			if L["app.oam.dev/name"] != _|_ if L["app.oam.dev/component"] != _|_ if L["app.oam.dev/name"] == "addon-envoy-gateway" if L["app.oam.dev/component"] == "envoy-gateway-resources" {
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
