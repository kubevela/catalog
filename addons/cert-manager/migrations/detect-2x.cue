import "vela/kube"

parameter: {}

_hr: kube.#Read & {$params: value: {apiVersion: "helm.toolkit.fluxcd.io/v2beta1", kind: "HelmRelease", metadata: {name: "cert-manager", namespace: context.namespace}}}
// $returns is filled only once the read has run; before then, a missing err means nothing.
_found: [if _hr.$returns != _|_ if _hr.$returns.err == _|_ {true}, false][0]
_suspended: [if _found if _hr.$returns.value.spec.suspend != _|_ {_hr.$returns.value.spec.suspend}, false][0]
version: [if _found if !_suspended {_hr.$returns.value.spec.chart.spec.version}, ""][0]
