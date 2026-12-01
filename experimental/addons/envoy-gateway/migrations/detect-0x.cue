import "vela/kube"

parameter: {}

_deploy: kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: "Deployment", metadata: {name: "envoy-gateway", namespace: context.namespace}}}
// $returns is filled only once the read has run; before then, a missing err means nothing.
_labels: [if _deploy.$returns != _|_ if _deploy.$returns.err == _|_ if _deploy.$returns.value.metadata.labels != _|_ {_deploy.$returns.value.metadata.labels}, {}][0]
_old: [if _labels["app.oam.dev/name"] != _|_ if _labels["app.oam.dev/component"] != _|_ {
	_labels["app.oam.dev/name"] == "addon-envoy-gateway" && _labels["app.oam.dev/component"] == "envoy-gateway-resources"
}, false][0]
version: [if _old {"0.1.0"}, ""][0]
