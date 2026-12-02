import (
	"list"
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

_release: [if context.releaseName != _|_ {context.releaseName}, "fluxcd"][0]

// The controllers every install runs, onlyHelmComponents or not.
_controllers: ["source-controller", "helm-controller"]

_reads: {
	for c in _controllers {
		"Deployment \(c)": kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: "Deployment", metadata: {name: c, namespace: context.namespace}}}
	}
}
_instance: kube.#Read & {$params: value: {apiVersion: "fluxcd.controlplane.io/v1", kind: "FluxInstance", metadata: {name: "flux", namespace: context.namespace}}}

// $returns is filled only once a read has run; before then, a missing err means nothing.
_read: [for k, r in _reads if r.$returns != _|_ {k}]
_found: {for k, r in _reads if r.$returns != _|_ if r.$returns.err == _|_ {(k): r.$returns.value.metadata}}
_missing: [for k, r in _reads if r.$returns != _|_ if r.$returns.err != _|_ {"\(k) is missing"}]
// A missing key fails a comparison rather than reading as false, so each is tested by unification.
_foreign: [
	for k, m in _found
	let L = [if m.labels != _|_ {m.labels}, {}][0]
	let A = [if m.annotations != _|_ {m.annotations}, {}][0]
	if (L["app.oam.dev/name"] & "addon-fluxcd") == _|_ || (A["meta.helm.sh/release-name"] & _release) == _|_ {
		"\(k) is not the addon's release \(_release)'s"
	},
]
_instanceLabels: [if _instance.$returns != _|_ if _instance.$returns.err == _|_ {[if _instance.$returns.value.metadata.labels != _|_ {_instance.$returns.value.metadata.labels}, {}][0]}, {"app.oam.dev/name": "addon-fluxcd"}][0]
_theirs: [if (_instanceLabels["app.oam.dev/name"] & "addon-fluxcd") == _|_ {"FluxInstance flux is not the addon's"}]
// The runner runs a migration once on a cluster, so a second switch the same way finds it recorded as run.
_unplanned: [if !list.Contains(context.planned, "keep-chart-objects") {"keep-chart-objects isn't in this upgrade's plan: it is disabled, or it ran on this cluster before, on an earlier switch to the operator. Remove it from the migrations key of ConfigMap vela-system/fluxcd-migrate, or enable it"}]

if len(_read) == len(_reads) if _instance.$returns != _|_ {
	_problems: [for p in _unplanned {p}, for p in _missing {p}, for p in _foreign {p}, for p in _theirs {p}]
	if len(_problems) > 0 {
		stop: builtin.#Fail & {$params: message: "switching to the Flux Operator: the install in \(context.namespace) isn't as the addon's flux2 chart made it, so the FluxInstance can't take it over safely: \(strings.Join(_problems, "; "))"}
	}
}
