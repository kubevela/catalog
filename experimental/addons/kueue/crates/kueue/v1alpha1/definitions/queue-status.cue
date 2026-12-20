import "vela/kube"

"queue-status": {
	type:        "source"
	alias:       "Kueue Queue Status"
	description: "What a Kueue LocalQueue is doing: its ClusterQueue, whether it is active, how many workloads wait and run, and how much of each flavour's quota they use."
}

template: {
	schema: {
		name:         string
		namespace:    string
		clusterQueue: string
		active:       bool
		reason:       string
		pending:      int
		admitted:     int
		usage: [string]: string
		flavors: [...string]
	}

	// Queues move as workloads come and go: read again within the minute, and keep the last good answer through a
	// failed read.
	storage: {
		storageTTL:     "1m"
		onStaleFailure: "use-stale"
	}

	parameter: {
		// +usage=The LocalQueue, as the kueue/v1alpha1/queued trait names it
		// +ui:label=Queue
		name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=Its namespace. Default: the Application's
		// +ui:label=Namespace
		namespace?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	}

	_ns: *parameter.namespace | context.namespace
	_lq: kube.#Get & {
		// Sources read the hub: the controller's source reads don't route to other clusters.
		$params: resource: {
			apiVersion: "kueue.x-k8s.io/v1beta2"
			kind:       "LocalQueue"
			metadata: {name: parameter.name, namespace: _ns}
		}
	}
	_spec: *_lq.$returns.spec | {}
	_s: *_lq.$returns.status | {}
	_active: [for c in *_s.conditions | [] if c.type == "Active" {c}]
	_usage: *_s.flavorsUsage | []

	output: {
		name:         parameter.name
		namespace:    _ns
		clusterQueue: *_spec.clusterQueue | ""
		active:       len([for c in _active if c.status == "True" {c}]) > 0
		reason: [for c in _active if c.status != "True" {[if c.message != _|_ {c.message}, *c.reason | "inactive"][0]}, ""][0]
		pending:  *_s.pendingWorkloads | 0
		admitted: *_s.admittedWorkloads | 0
		usage: {for f in _usage for r in *f.resources | [] {"\(f.name)/\(r.name)": "\(*r.total | 0)"}}
		flavors: [for f in _usage {f.name}]
	}
}
