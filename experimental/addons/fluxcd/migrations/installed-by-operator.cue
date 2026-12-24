import (
	"list"
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

_release: [if context.releaseName != _|_ {context.releaseName}, "fluxcd"][0]

_instance: kube.#Read & {$params: value: {apiVersion: "fluxcd.controlplane.io/v1", kind: "FluxInstance", metadata: {name: "flux", namespace: context.namespace}}}
// The controller every install runs. It outlives the FluxInstance, which stop-operator deletes.
_source: kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: "Deployment", metadata: {name: "source-controller", namespace: context.namespace}}}

// $returns is filled only once a read has run; before then, a missing err means nothing.
if _instance.$returns != _|_ if _source.$returns != _|_ {
	let Found = _instance.$returns.err == _|_
	let L = [if Found if _instance.$returns.value.metadata.labels != _|_ {_instance.$returns.value.metadata.labels}, {}][0]
	let S = [if _source.$returns.err == _|_ if _source.$returns.value.metadata.annotations != _|_ {_source.$returns.value.metadata.annotations}, {}][0]
	// A switch under way stamped the controllers for the release once the FluxInstance had gone, so a retry checks
	// nothing more about it.
	let Started = (S["meta.helm.sh/release-name"] & _release) != _|_
	_problems: [
		for n in ["stop-operator", "takeover-operator"] if !list.Contains(context.planned, n) {
			"\(n) isn't in this upgrade's plan: it is disabled, or it ran on this cluster before, on an earlier switch back to the chart. Remove it from the migrations key of ConfigMap vela-system/fluxcd-migrate, or enable it"
		},
		if Found if (L["app.oam.dev/name"] & "addon-fluxcd") == _|_ {"FluxInstance flux is not the addon's"},
		if !Found if !Started {"FluxInstance flux is missing"},
		if _source.$returns.err != _|_ {"Deployment source-controller is missing"},
	]
	if len(_problems) > 0 {
		stop: builtin.#Fail & {$params: message: "switching back to the flux2 chart: the install in \(context.namespace) isn't as the addon's Flux Operator route made it, so the chart can't take it over safely: \(strings.Join(_problems, "; "))"}
	}
}
