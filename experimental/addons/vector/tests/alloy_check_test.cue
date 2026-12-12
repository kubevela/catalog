import "vela/test"

// The step ahead of the deploy that keeps one log tailer per cluster.
_check: definition: "../definitions/vector-alloy-check"

_read: {
	_returns: {...}
	out: "vela/kube": "#Read": [{$params: value: {kind: "Application", metadata: {name: "addon-alloy", namespace: "vela-system"}}, $returns: _returns}]
}

// _alloy is the alloy addon's Application, its workflow having run steps.
_alloy: {
	steps: [...{...}]
	out: {
		apiVersion: "core.oam.dev/v1beta1"
		kind:       "Application"
		metadata: {name: "addon-alloy", namespace: "vela-system"}
		status: workflow: "steps": steps
	}
}

"no alloy addon: Vector tails the pod logs": test.#WorkflowStepExec & _check & {
	mocks: (_read & {_returns: err: "applications.core.oam.dev \"addon-alloy\" not found"}).out
	expect: {phase: "succeeded", message: "No alloy addon tailing pod logs: Vector collects them"}
}

"refuses beside an alloy addon that tails pod logs, naming logs.collect=off": test.#WorkflowStepExec & _check & {
	mocks: (_read & {_returns: value: (_alloy & {steps: [
		{name: "install-owners", type: "alloy-install-check", phase: "succeeded"},
		{name: "vector-check", type: "alloy-vector-check", phase: "succeeded"},
		{name: "deploy", type: "deploy", phase: "succeeded"},
	]}).out}).out
	expect: {
		phase:   "failed"
		message: =~"^the alloy addon is enabled and tails pod logs: one log tailer per cluster, so set the alloy addon's logs.collect=off first"
	}
}

"enables beside an alloy addon with logs.collect=off, whose workflow has no vector-check": test.#WorkflowStepExec & _check & {
	mocks: (_read & {_returns: value: (_alloy & {steps: [
		{name: "install-owners", type: "alloy-install-check", phase: "succeeded"},
		{name: "deploy", type: "deploy", phase: "succeeded"},
	]}).out}).out
	expect: {phase: "succeeded", message: "No alloy addon tailing pod logs: Vector collects them"}
}

"an alloy addon whose vector-check refused it tails nothing": test.#WorkflowStepExec & _check & {
	mocks: (_read & {_returns: value: (_alloy & {steps: [
		{name: "install-owners", type: "alloy-install-check", phase: "succeeded"},
		{name: "vector-check", type: "alloy-vector-check", phase: "failed"},
	]}).out}).out
	expect: phase: "succeeded"
}

"a read that fails for another reason fails, saying why": test.#WorkflowStepExec & _check & {
	mocks: (_read & {_returns: err: "applications.core.oam.dev is forbidden"}).out
	expect: {phase: "failed", message: "can't read vela-system/addon-alloy, to check for the alloy addon: applications.core.oam.dev is forbidden"}
}
