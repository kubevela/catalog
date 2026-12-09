import "vela/kube"

parameter: {}

_owned: {
	labels: "app.kubernetes.io/managed-by": "Helm"
	annotations: {
		"meta.helm.sh/release-name":      "volcano"
		"meta.helm.sh/release-namespace": context.namespace
	}
}

stamp: {
	for o in [
		for n in ["volcano-admission", "volcano-controllers", "volcano-scheduler"] {{apiVersion: "v1", kind: "ServiceAccount", name: n}},
		for n in ["volcano-admission", "volcano-controllers", "volcano-scheduler"] {{apiVersion: "apps/v1", kind: "Deployment", name: n}},
		for n in ["volcano-admission-configmap", "volcano-scheduler-configmap"] {{apiVersion: "v1", kind: "ConfigMap", name: n}},
		for n in ["volcano-admission-service", "volcano-scheduler-service"] {{apiVersion: "v1", kind: "Service", name: n}},
	] {
		"\(o.kind) \(o.name)": kube.#Patch & {$params: {
			value: {apiVersion: o.apiVersion, kind: o.kind, metadata: {name: o.name, namespace: context.namespace}}
			patch: metadata: _owned
		}}
	}
	for o in [
		for n in ["volcano-admission", "volcano-controllers", "volcano-scheduler"] {{kind: "ClusterRole", name: n}},
		for n in ["volcano-admission-role", "volcano-controllers-role", "volcano-scheduler-role"] {{kind: "ClusterRoleBinding", name: n}},
	] {
		"\(o.kind) \(o.name)": kube.#Patch & {$params: {
			value: {apiVersion: "rbac.authorization.k8s.io/v1", kind: o.kind, metadata: name: o.name}
			patch: metadata: _owned
		}}
	}
}

// Kept as well, so neither an uninstall of the release nor an installer switch deletes them.
crds: {
	for n in ["commands.bus.volcano.sh", "jobs.batch.volcano.sh", "numatopologies.nodeinfo.volcano.sh", "podgroups.scheduling.volcano.sh", "queues.scheduling.volcano.sh"] {
		(n): kube.#Patch & {$params: {
			value: {apiVersion: "apiextensions.k8s.io/v1", kind: "CustomResourceDefinition", metadata: name: n}
			patch: metadata: _owned & {annotations: "helm.sh/resource-policy": "keep"}
		}}
	}
}
