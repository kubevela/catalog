import (
	"list"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

_hr: kube.#Read & {$params: value: {apiVersion: "helm.toolkit.fluxcd.io/v2beta1", kind: "HelmRelease", metadata: {name: "crossplane", namespace: "vela-system"}}}
// $returns is filled only once the read has run; before then, a missing err means nothing.
_found: [if _hr.$returns != _|_ if _hr.$returns.err == _|_ {true}, false][0]
_suspended: [if _found if _hr.$returns.value.spec.suspend != _|_ {_hr.$returns.value.spec.suspend}, false][0]
if _found if !_suspended {
	_ns: [if _hr.$returns.value.spec.targetNamespace != _|_ {_hr.$returns.value.spec.targetNamespace}, "vela-system"][0]
	_problem: [
		if _ns != context.namespace {"it runs in \(_ns): set namespace=\(_ns)"},
		if !list.Contains(context.planned, "takeover-001") {"set migration.enabled=true for the addon to take it over, or take it over yourself first"},
	]
	if len(_problem) > 0 {
		stop: builtin.#Fail & {$params: message: "the 0.0.1 addon's HelmRelease vela-system/crossplane still manages this release: \(_problem[0])"}
	}
}
