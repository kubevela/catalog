import "vela/kube"

parameter: {}

// A selector can't change, and the chart adds app.kubernetes.io/name and instance. Only v0.1.0's, so a retry after the
// chart made its own deletes nothing.
_deploy: kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: "Deployment", metadata: {name: "envoy-gateway", namespace: context.namespace}}}

_labels: [if _deploy.$returns != _|_ if _deploy.$returns.err == _|_ if _deploy.$returns.value.metadata.labels != _|_ {_deploy.$returns.value.metadata.labels}, {}][0]

if _labels["app.oam.dev/component"] != _|_ if _labels["app.oam.dev/component"] == "envoy-gateway-resources" {
	delete: kube.#Delete & {$params: value: {apiVersion: "apps/v1", kind: "Deployment", metadata: {name: "envoy-gateway", namespace: context.namespace}}}
}
