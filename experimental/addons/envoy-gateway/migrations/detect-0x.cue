import "vela/kube"

parameter: {}

// The ConfigMap outlives the takeover's steps, which recreate the controller, until the chart adopts it.
_cm: kube.#Read & {$params: value: {apiVersion: "v1", kind: "ConfigMap", metadata: {name: "envoy-gateway-config", namespace: context.namespace}}}
// $returns is filled only once the read has run; before then, a missing err means nothing.
_labels: [if _cm.$returns != _|_ if _cm.$returns.err == _|_ if _cm.$returns.value.metadata.labels != _|_ {_cm.$returns.value.metadata.labels}, {}][0]
_old: [if _labels["app.oam.dev/name"] != _|_ if _labels["app.oam.dev/component"] != _|_ {
	_labels["app.oam.dev/name"] == "addon-envoy-gateway" && _labels["app.oam.dev/component"] == "envoy-gateway-resources"
}, false][0]
version: [if _old {"0.1.0"}, ""][0]
