import "vela/test"

_wait: {
	definition: "kargo/v1alpha1/wait-for-freight"
	crds: ["crds/kargo.yaml"]
	context: namespace: "shop"
}

_warehouse: {
	apiVersion: "kargo.akuity.io/v1alpha1"
	kind:       "Warehouse"
	metadata: name: "shop"
	spec: subscriptions: [{image: repoURL: "ghcr.io/example/shop"}]
	status: lastFreightID: "f2"
}

// _stageWith is the prod Stage with Freight f, verified or not.
_stageWith: {
	_f:        string
	_verified: *"True" | string
	out: {
		apiVersion: "kargo.akuity.io/v1alpha1"
		kind:       "Stage"
		metadata: name: "prod"
		spec: requestedFreight: [{origin: {kind: "Warehouse", name: "shop"}, sources: direct: true}]
		status: {
			freightHistory: [{items: "Warehouse/shop": {name: _f, origin: {kind: "Warehouse", name: "shop"}}}]
			conditions: [{type: "Verified", status: _verified, reason: "Verified"}]
		}
	}
}

"succeeds once the Stage has the Warehouse's newest Freight, verified": test.#WorkflowStepExec & _wait & {
	parameter: stage: "prod"
	resources: [_warehouse, (_stageWith & {_f: "f2"}).out]
	expect: {
		phase: "succeeded"
		calls: "vela/kube": "#Read": [
			{$params: value: {kind: "Stage", metadata: {name: "prod", namespace: "shop"}}},
			{$params: value: {kind: "Warehouse", metadata: {name: "shop", namespace: "shop"}}},
		]
	}
}

"waits while the Stage has older Freight": test.#WorkflowStepExec & _wait & {
	parameter: stage: "prod"
	resources: [_warehouse, (_stageWith & {_f: "f1"}).out]
	expect: {phase: "running", message: =~"Waiting for Stage prod to have Freight f2 from Warehouse shop: it has f1"}
}

"waits while the newest Freight is not verified": test.#WorkflowStepExec & _wait & {
	parameter: stage: "prod"
	resources: [_warehouse, (_stageWith & {_f: "f2", _verified: "False"}).out]
	expect: {phase: "running", message: =~"Waiting for Stage prod to verify Freight f2"}
}

"verified false takes the Freight unverified": test.#WorkflowStepExec & _wait & {
	parameter: {stage: "prod", verified: false}
	resources: [_warehouse, (_stageWith & {_f: "f2", _verified: "False"}).out]
	expect: phase: "succeeded"
}

"waits for a named Freight, by alias, rather than the newest": test.#WorkflowStepExec & _wait & {
	parameter: {stage: "prod", freight: "wise-otter"}
	resources: [_warehouse, (_stageWith & {_f: "f1"}).out, {
		apiVersion: "kargo.akuity.io/v1alpha1"
		kind:       "Freight"
		metadata: {name: "f1", labels: "kargo.akuity.io/alias": "wise-otter"}
		origin: {kind: "Warehouse", name: "shop"}
	}]
	expect: phase: "succeeded"
}

"waits for a named Freight by its name too": test.#WorkflowStepExec & _wait & {
	parameter: {stage: "prod", freight: "f1"}
	resources: [_warehouse, (_stageWith & {_f: "f2"}).out]
	expect: {phase: "running", message: =~"Waiting for Stage prod to have Freight f1 from Warehouse shop: it has f2"}
}

"names the Warehouse when the Stage requests Freight from more than one": test.#WorkflowStepExec & _wait & {
	parameter: {stage: "prod", warehouse: "shop"}
	resources: [_warehouse, (_stageWith & {_f: "f2"}).out]
	expect: calls: "vela/kube": "#Read": [_, {$params: value: metadata: name: "shop"}]
}

"waits while the Stage has no Freight": test.#WorkflowStepExec & _wait & {
	parameter: stage: "prod"
	resources: [_warehouse, {
		apiVersion: "kargo.akuity.io/v1alpha1"
		kind:       "Stage"
		metadata: name: "prod"
		spec: requestedFreight: [{origin: {kind: "Warehouse", name: "shop"}, sources: direct: true}]
	}]
	expect: {phase: "running", message: =~"Waiting for Stage prod to have Freight f2 from Warehouse shop: it has none"}
}

"waits while the Stage does not exist yet": test.#WorkflowStepExec & _wait & {
	parameter: stage: "prod"
	resources: [_warehouse]
	expect: {phase: "running", message: =~"Waiting for Stage prod in shop"}
}

"reads a Stage of another Project": test.#WorkflowStepExec & _wait & {
	parameter: {stage: "prod", project: "shop-staging"}
	expect: calls: "vela/kube": "#Read": [{$params: value: metadata: namespace: "shop-staging"}, ...]
}
