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

// The CRDs Job upgrades only Gateway API CRDs carrying this label, leaving a cluster provider's alone.
crds: {
	for n in ["gatewayclasses", "gateways", "grpcroutes", "httproutes", "referencegrants", "tcproutes", "tlsroutes", "udproutes"] {
		(n): kube.#Patch & {$params: {
			value: {apiVersion: "apiextensions.k8s.io/v1", kind: "CustomResourceDefinition", metadata: name: "\(n).gateway.networking.k8s.io"}
			patch: metadata: labels: "addons.oam.dev/gateway-api": "envoy-gateway"
		}}
	}
}
