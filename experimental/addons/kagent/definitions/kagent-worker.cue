// Lets kagent run agents on a Substrate WorkerPool (agent-substrate's workerpool
// component). kagent's actor templates select workers by the labels
// kagent.dev/worker-pool-name and kagent.dev/worker-pool-namespace (workerSelectorForPool,
// kagent 1.0.1 go/core/internal/substrate/actor_template.go), and Substrate gives each
// worker the labels of its WorkerPool's metadata (workersync, substrate 1.0.0). A pool
// without them runs no kagent agent, and nothing reports why. The kagent chart sets them
// on kagent-default; this trait sets them on any other pool.
"kagent-worker": {
	type:        "trait"
	description: "Labels a Substrate WorkerPool so that kagent agents whose Harness names it run on its workers."
	attributes: {
		// Substrate relabels the registered workers; the pods are not restarted.
		podDisruptive:      false
		appliesToWorkloads: ["workerpools.ate.dev"]
	}
}

template: {
	patch: metadata: labels: {
		"kagent.dev/worker-pool-name":      context.name
		"kagent.dev/worker-pool-namespace": context.namespace
	}

	parameter: close({})
}
