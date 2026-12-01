import "vela/kube"

parameter: {}

// The binding outlives the takeover's steps, which delete the controllers, until the chart adopts it.
_binding: kube.#Read & {$params: value: {apiVersion: "rbac.authorization.k8s.io/v1", kind: "ClusterRoleBinding", metadata: name: "cluster-reconciler"}}
// $returns is filled only once the read has run; before then, a missing err means nothing.
_labels: [if _binding.$returns != _|_ if _binding.$returns.err == _|_ if _binding.$returns.value.metadata.labels != _|_ {_binding.$returns.value.metadata.labels}, {}][0]
_old: [if _labels["app.oam.dev/name"] != _|_ if _labels["app.oam.dev/component"] != _|_ if _labels["addons.oam.dev/version"] != _|_ {
	_labels["app.oam.dev/name"] == "addon-fluxcd" && _labels["app.oam.dev/component"] == "fluxcd-rbac"
}, false][0]
version: [if _old {_labels["addons.oam.dev/version"]}, ""][0]
