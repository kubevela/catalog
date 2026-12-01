import "vela/kube"

parameter: {}

// Fails closed, and its server goes with v0.1.0: it would refuse the storage hop and every write after it.
_webhook: kube.#Read & {$params: value: {apiVersion: "admissionregistration.k8s.io/v1", kind: "ValidatingWebhookConfiguration", metadata: name: "gateway-api-admission"}}

_labels: [if _webhook.$returns != _|_ if _webhook.$returns.err == _|_ if _webhook.$returns.value.metadata.labels != _|_ {_webhook.$returns.value.metadata.labels}, {}][0]

if _labels["app.oam.dev/name"] != _|_ if _labels["app.oam.dev/name"] == "addon-envoy-gateway" {
	delete: kube.#Delete & {$params: value: {apiVersion: "admissionregistration.k8s.io/v1", kind: "ValidatingWebhookConfiguration", metadata: name: "gateway-api-admission"}}
}
