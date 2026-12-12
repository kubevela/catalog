import "vela/kube"

parameter: {}

_release: [if context.releaseName != _|_ {context.releaseName}, "envoy-gateway"][0]

stamp: {
	for o in [
		{apiVersion: "v1", kind: "ConfigMap", name: "envoy-gateway-config"},
		{apiVersion: "v1", kind: "Service", name: "envoy-gateway"},
		{apiVersion: "v1", kind: "ServiceAccount", name: "envoy-gateway"},
	] {
		"\(o.kind) \(o.name)": kube.#Patch & {$params: {
			value: {apiVersion: o.apiVersion, kind: o.kind, metadata: {name: o.name, namespace: context.namespace}}
			patch: metadata: {
				labels: "app.kubernetes.io/managed-by": "Helm"
				annotations: {
					"meta.helm.sh/release-name":      _release
					"meta.helm.sh/release-namespace": context.namespace
				}
			}
		}}
	}
}
