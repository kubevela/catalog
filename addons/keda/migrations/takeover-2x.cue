import (
	"vela/builtin"
	"vela/kube"
)

parameter: {}

_hr: kube.#Read & {$params: value: {apiVersion: "helm.toolkit.fluxcd.io/v2beta1", kind: "HelmRelease", metadata: {name: "kedacore", namespace: context.namespace}}}
if _hr.$returns != _|_ if _hr.$returns.err == _|_ {
	_v: _hr.$returns.value
	// Flux names a release <targetNamespace>-<name> unless releaseName is set, and plain <name> without a
	// targetNamespace, which is how 2.x installed it.
	_release: [
		if _v.spec.releaseName != _|_ {_v.spec.releaseName},
		if _v.spec.targetNamespace != _|_ {"\(_v.spec.targetNamespace)-\(_v.metadata.name)"},
		_v.metadata.name,
	][0]
	// Only the vela installer reads the release from the record; Flux and Argo CD take releaseName.
	if context.installWith != "vela" if context.releaseName == _|_ {
		stop: builtin.#Fail & {$params: message: "taking over the 2.x release with installWith \(context.installWith) needs releaseName=\(_release)"}
	}
	if context.installWith == "vela" || context.releaseName != _|_ {
		suspend: kube.#Patch & {$params: {value: {apiVersion: _v.apiVersion, kind: _v.kind, metadata: {name: "kedacore", namespace: context.namespace}}, patch: spec: suspend: true}}
		record: kube.#Patch & {$params: {
			value: {apiVersion: "v1", kind: "ConfigMap", metadata: context.record}
			patch: data: release: _release
		}}
	}
}
