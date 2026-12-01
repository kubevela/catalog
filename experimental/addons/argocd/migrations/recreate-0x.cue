import "vela/kube"

parameter: {}

// Selectors can't change, and the chart adds app.kubernetes.io/instance to both. Only 0.1.0's, so a retry after the
// chart made its own deletes nothing.
_workloads: [
	{kind: "StatefulSet", name: "argocd-application-controller"},
	{kind: "Deployment", name: "argocd-repo-server"},
]

_reads: {
	for w in _workloads {
		(w.name): kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: w.kind, metadata: {name: w.name, namespace: context.namespace}}}
	}
}

delete: {
	for w in _workloads {
		let R = _reads[w.name]
		if R.$returns != _|_ if R.$returns.err == _|_ if R.$returns.value.metadata.labels != _|_ if R.$returns.value.metadata.labels["app.oam.dev/component"] != _|_ if R.$returns.value.metadata.labels["app.oam.dev/component"] == "argocd-resources" {
			(w.name): kube.#Delete & {$params: value: {apiVersion: "apps/v1", kind: w.kind, metadata: {name: w.name, namespace: context.namespace}}}
		}
	}
}
