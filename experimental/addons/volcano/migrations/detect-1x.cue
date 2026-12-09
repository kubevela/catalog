import "vela/kube"

parameter: {}

// The takeover stamps the ConfigMap and deletes nothing it reads, so a retried pre phase still finds it.
_cm: kube.#Read & {$params: value: {apiVersion: "v1", kind: "ConfigMap", metadata: {name: "volcano-scheduler-configmap", namespace: context.namespace}}}
// $returns is filled only once the read has run; before then, a missing err means nothing.
_labels: [if _cm.$returns != _|_ if _cm.$returns.err == _|_ if _cm.$returns.value.metadata.labels != _|_ {_cm.$returns.value.metadata.labels}, {}][0]
_old: [if _labels["app.oam.dev/name"] != _|_ if _labels["app.oam.dev/component"] != _|_ {
	_labels["app.oam.dev/name"] == "addon-volcano" && _labels["app.oam.dev/component"] == "volcano-resources"
}, false][0]
version: [if _old {"1.0.0"}, ""][0]
