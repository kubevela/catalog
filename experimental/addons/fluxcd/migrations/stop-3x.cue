import "vela/kube"

parameter: {}

_controllers: ["helm", "image-automation", "image-reflector", "kustomize", "source"]

_reads: {
	for c in _controllers {
		(c): kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: "Deployment", metadata: {name: "fluxcd-\(c)-controller", namespace: context.namespace}}}
	}
}

// Only 3.x's, and only those onlyHelmComponents left running.
delete: {
	for c in _controllers {
		let R = _reads[c]
		if R.$returns != _|_ if R.$returns.err == _|_ if R.$returns.value.metadata.labels != _|_ if R.$returns.value.metadata.labels["app.oam.dev/name"] != _|_ if R.$returns.value.metadata.labels["app.oam.dev/name"] == "addon-fluxcd" {
			(c): kube.#Delete & {$params: value: {apiVersion: "apps/v1", kind: "Deployment", metadata: {name: "fluxcd-\(c)-controller", namespace: context.namespace}}}
		}
	}
}
