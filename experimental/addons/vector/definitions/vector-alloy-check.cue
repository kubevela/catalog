import (
	"vela/builtin"
	"vela/kube"
)

"vector-alloy-check": {
	type: "workflow-step"
	labels: "custom.definition.oam.dev/ui-hidden": "true"
	description: "Refuses the vector addon's node agent while the alloy addon tails pod logs, so each cluster has one log tailer."
}
template: {
	// The alloy addon's Application, on the hub. Its vector-check step runs only with logs.collect at all or selected,
	// and succeeds only where Alloy goes on to tail pod logs, so a succeeded one in its workflow means Alloy tails them.
	read: kube.#Read & {$params: value: {
		apiVersion: "core.oam.dev/v1beta1"
		kind:       "Application"
		metadata: {name: "addon-alloy", namespace: "vela-system"}
	}}
	let R = read.$returns
	let Err = [if R != _|_ if R.err != _|_ {R.err}, ""][0]
	let Missing = Err =~ "not found"
	let Steps = [if R != _|_ if Err == "" if R.value.status != _|_ if R.value.status.workflow != _|_ if R.value.status.workflow.steps != _|_ {R.value.status.workflow.steps}, []][0]
	let Tails = len([for s in Steps if s.name == "vector-check" if s.phase != _|_ if s.phase == "succeeded" {s}]) > 0

	if R != _|_ && Err == "" && Tails {
		fail: builtin.#Fail & {$params: message: "the alloy addon is enabled and tails pod logs: one log tailer per cluster, so set the alloy addon's logs.collect=off first, which keeps its events, traces, profiles and metrics"}
	}
	if R != _|_ && Err != "" && !Missing {
		fail: builtin.#Fail & {$params: message: "can't read vela-system/addon-alloy, to check for the alloy addon: \(Err)"}
	}
	if R != _|_ && (Missing || (Err == "" && !Tails)) {
		message: builtin.#Message & {$params: message: "No alloy addon tailing pod logs: Vector collects them"}
	}
}
