import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

_read: kube.#Read & {$params: value: {apiVersion: "fluxcd.controlplane.io/v1", kind: "FluxInstance", metadata: {name: "flux", namespace: context.namespace}}}

// $returns is filled only once the read has run. Each attempt reads afresh, so the patch and the delete land on
// separate attempts, in that order.
if _read.$returns != _|_ {
	let Err = [if _read.$returns.err != _|_ {_read.$returns.err}, ""][0]
	if Err == "" {
		let M = _read.$returns.value.metadata
		let A = [if M.annotations != _|_ {M.annotations}, {}][0]
		// The operator deletes nothing of a FluxInstance it doesn't reconcile.
		if (A["fluxcd.controlplane.io/reconcile"] & "disabled") == _|_ {
			disable: kube.#Patch & {$params: {
				value: {apiVersion: "fluxcd.controlplane.io/v1", kind: "FluxInstance", metadata: {name: "flux", namespace: context.namespace}}
				patch: metadata: annotations: "fluxcd.controlplane.io/reconcile": "disabled"
			}}
		}
		if (A["fluxcd.controlplane.io/reconcile"] & "disabled") != _|_ if M.deletionTimestamp == _|_ {
			delete: kube.#Delete & {$params: value: {apiVersion: "fluxcd.controlplane.io/v1", kind: "FluxInstance", metadata: {name: "flux", namespace: context.namespace}}}
		}
	}
	// Its finalizer runs in the operator, which the chart's install removes.
	wait: builtin.#ConditionalWait & {$params: {
		continue: strings.Contains(Err, "not found")
		message:  "waiting for the Flux Operator to remove FluxInstance flux in \(context.namespace)"
	}}
}
