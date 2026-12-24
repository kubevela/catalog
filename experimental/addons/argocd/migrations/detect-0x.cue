import "vela/kube"

parameter: {}

_cm: kube.#Read & {$params: value: {apiVersion: "v1", kind: "ConfigMap", metadata: {name: "argocd-cm", namespace: context.namespace}}}
// $returns is filled only once the read has run; before then, a missing err means nothing.
_labels: [if _cm.$returns != _|_ if _cm.$returns.err == _|_ if _cm.$returns.value.metadata.labels != _|_ {_cm.$returns.value.metadata.labels}, {}][0]
_old: [if _labels["app.oam.dev/name"] != _|_ if _labels["app.oam.dev/component"] != _|_ {
	_labels["app.oam.dev/name"] == "addon-argocd" && _labels["app.oam.dev/component"] == "argocd-resources"
}, false][0]
version: [if _old {"0.1.0"}, ""][0]
