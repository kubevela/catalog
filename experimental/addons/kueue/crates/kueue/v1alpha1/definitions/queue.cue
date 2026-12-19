import "strings"

queue: {
	type:        "component"
	description: "A Kueue ClusterQueue holding a team's quota, the LocalQueues its namespaces submit to, and the ResourceFlavors it creates. Cluster scoped, so only an Application in vela-system can use it."
	attributes: {
		workload: {
			definition: {
				apiVersion: "kueue.x-k8s.io/v1beta2"
				kind:       "ClusterQueue"
			}
			type: "clusterqueues.kueue.x-k8s.io"
		}
		status: {
			healthPolicy: #"""
				_active: [for c in *context.output.status.conditions | [] if c.type == "Active" && c.status == "True" {c}]
				_queues: [for o in context.outputs if o.kind == "LocalQueue" {
					active: len([for c in *o.status.conditions | [] if c.type == "Active" && c.status == "True" {c}]) > 0
				}]
				isHealth: len(_active) > 0 && len([for q in _queues if !q.active {q}]) == 0
				"""#
			customStatus: #"""
				_conditions: *context.output.status.conditions | []
				_why: {
					c: _
					text: [
						if c.reason != _|_ if c.message != _|_ {"\(c.reason): \(c.message)"},
						if c.reason != _|_ {c.reason},
						"inactive",
					][0]
				}
				message: [
					for c in _conditions if c.type == "Active" && c.status != "True" {(_why & {"c": c}).text},
					for o in context.outputs if o.kind == "LocalQueue" for c in *o.status.conditions | [] if c.type == "Active" && c.status != "True" {
						"LocalQueue \(o.metadata.namespace)/\(o.metadata.name): \((_why & {"c": c}).text)"
					},
					for c in _conditions if c.type == "Active" && c.status == "True" {
						"Active, \(*context.output.status.pendingWorkloads | 0) pending, \(*context.output.status.admittedWorkloads | 0) admitted"
					},
					"Waiting for Kueue",
				][0]
				"""#
			details: #"""
				if context.output.spec.cohortName != _|_ {cohort: context.output.spec.cohortName}
				pendingWorkloads:  "\(*context.output.status.pendingWorkloads | 0)"
				admittedWorkloads: "\(*context.output.status.admittedWorkloads | 0)"
				$nominal: {
					for g in context.output.spec.resourceGroups for f in g.flavors for r in f.resources {
						"\(f.name)/\(r.name)": "\(r.nominalQuota)"
					}
				}
				for f in *context.output.status.flavorsUsage | [] for r in f.resources {
					"usage.\(f.name).\(r.name)": "\(r.total)/\(*$nominal["\(f.name)/\(r.name)"] | "0")"
				}
				"""#
		}
	}
}

template: {
	_name: [if parameter.name != _|_ {parameter.name}, context.name][0]
	_groups: parameter.resourceGroups
	_flavors: [if parameter.flavors != _|_ {parameter.flavors}, []][0]
	_existing: [if parameter.existingFlavors != _|_ {parameter.existingFlavors}, []][0]
	_localQueues: [if parameter.localQueues != _|_ {parameter.localQueues}, []][0]
	_queues: [for q in _localQueues {
		namespace: q.namespace
		name: [if q.name != _|_ {q.name}, _name][0]
		defaultQueue: q.defaultQueue
	}]

	errs: [
		for f in [for x in _flavors {x.name}] if len([for y in _flavors if y.name == f {y}]) > 1 {
			"flavour \(f) is listed twice in flavors"
		},
		for f in [for x in _flavors {x.name}] if len([for y in _existing if y == f {y}]) > 0 {
			"flavour \(f) is in both flavors and existingFlavors: list it in one"
		},
		for i, g in _groups for j, f in g.flavors
		if len([for x in _flavors if x.name == f.name {x}]) == 0
		if len([for y in _existing if y == f.name {y}]) == 0
		if len([for k, h in _groups for l, e in h.flavors if (k < i || (k == i && l < j)) && e.name == f.name {e}]) == 0 {
			"flavour \(f.name) is in resourceGroups but not in flavors: add it to flavors, or to existingFlavors if another queue creates it"
		},
		for g in _groups for f in g.flavors
		let first = strings.Join([for r in g.flavors[0].resources {r.name}], ", ")
		let these = strings.Join([for r in f.resources {r.name}], ", ")
		if these != first {
			"flavour \(f.name) lists \(these): every flavour in a group lists the same resources in the same order, here \(first)"
		},
		for i, g in _groups for r in g.flavors[0].resources
		if len([for j, h in _groups if j < i for s in h.flavors[0].resources if s.name == r.name {s}]) > 0 {
			"\(r.name) is in more than one resource group: each resource is in one"
		},
		for q in _queues if q.name == "default" && !q.defaultQueue {
			"a LocalQueue named default queues every workload in \(q.namespace): set defaultQueue: true to mean it"
		},
		for q in _queues if q.name != "default" && q.defaultQueue {
			"defaultQueue applies to a LocalQueue named default, not \(q.name)"
		},
		for i, q in _queues if len([for j, p in _queues if j < i && p.namespace == q.namespace && p.name == q.name {p}]) > 0 {
			"LocalQueue \(q.namespace)/\(q.name) is listed twice"
		},
		if parameter.admissionChecks != _|_ for i, c in parameter.admissionChecks if len([for j, d in parameter.admissionChecks if j < i && d == c {d}]) > 0 {
			"admission check \(c) is listed twice"
		},
		if parameter.namespaces == "selector" && parameter.namespaceSelector == _|_ {
			"namespaces selector needs a namespaceSelector"
		},
	]

	output: {
		apiVersion: "kueue.x-k8s.io/v1beta2"
		kind:       "ClusterQueue"
		metadata: name: _name
		spec: {
			resourceGroups: [for g in _groups {
				coveredResources: [for r in g.flavors[0].resources {r.name}]
				flavors: [for f in g.flavors {
					name: f.name
					resources: [for r in f.resources {
						name:         r.name
						nominalQuota: r.nominal
						if r.borrowingLimit != _|_ {borrowingLimit: r.borrowingLimit}
						if r.lendingLimit != _|_ {lendingLimit: r.lendingLimit}
					}]
				}]
			}]
			if parameter.cohort != _|_ {cohortName: parameter.cohort}

			// Kueue's own default, no selector, admits no namespace at all.
			namespaceSelector: [
				if parameter.namespaces == "all" {{}},
				if parameter.namespaces == "selector" if parameter.namespaceSelector != _|_ {parameter.namespaceSelector},
				{matchExpressions: [{key: "kubernetes.io/metadata.name", operator: "In", values: [for q in _queues {q.namespace}]}]},
			][0]
			queueingStrategy: parameter.queueing
			preemption: {
				withinClusterQueue:  parameter.preemption.withinQueue
				reclaimWithinCohort: parameter.preemption.reclaimWithinCohort
			}
			stopPolicy: parameter.stop
			if parameter.admissionChecks != _|_ {
				admissionChecksStrategy: admissionChecks: [for c in parameter.admissionChecks {name: c}]
			}
		}
	}

	outputs: {
		for f in _flavors {
			"flavor-\(f.name)": {
				apiVersion: "kueue.x-k8s.io/v1beta2"
				kind:       "ResourceFlavor"
				metadata: name: f.name
				spec: {
					if f.nodeLabels != _|_ {nodeLabels: f.nodeLabels}
					if f.nodeTaints != _|_ {nodeTaints: f.nodeTaints}
					if f.tolerations != _|_ {tolerations: f.tolerations}
				}
			}
		}
		for q in _queues {
			"localqueue-\(q.namespace)-\(q.name)": {
				apiVersion: "kueue.x-k8s.io/v1beta2"
				kind:       "LocalQueue"
				metadata: {name: q.name, namespace: q.namespace}
				spec: clusterQueue: _name
			}
		}
	}

	#Quantity: string & =~"^[0-9]+(\\.[0-9]+)?(m|[KMGTPE]i|[kMGTPE])?$" | number & >=0

	parameter: {
		// +usage=Name of the ClusterQueue. ClusterQueues are cluster scoped, so it is unique across Applications. Default: the component's name
		// +ui:label=Name
		name?: string
		// +usage=ResourceFlavors this component creates and owns: kinds of capacity, as the node labels, taints and tolerations of the nodes that offer them. A flavour another queue already created goes in existingFlavors, never here
		// +ui:label=Flavors
		// +ui:rowKey=name
		// +ui:itemLabel=name
		flavors?: [...{
			// +usage=Name of the ResourceFlavor
			// +ui:label=Name
			name: string
			// +usage=Labels of the nodes this flavour stands for. Kueue adds them to an admitted workload's node selector
			// +ui:label=Node Labels
			nodeLabels?: [string]: string
			// +usage=Taints of the nodes this flavour stands for. Kueue admits only workloads that tolerate them
			// +ui:label=Node Taints
			nodeTaints?: [...{
				// +usage=Taint key
				key: string
				// +usage=Taint value
				value?: string
				// +usage=Taint effect
				effect: "NoSchedule" | "PreferNoSchedule" | "NoExecute"
			}]
			// +usage=Tolerations Kueue adds to an admitted workload's pods
			// +ui:label=Tolerations
			tolerations?: [...{
				// +usage=Taint key; leave empty with operator Exists to tolerate every taint
				key?: string
				// +usage=Equal matches the taint's value; Exists matches any value
				operator: *"Equal" | "Exists"
				// +usage=Taint value, with operator Equal
				value?: string
				// +usage=Taint effect to tolerate; leave empty for every effect
				effect?: "NoSchedule" | "PreferNoSchedule" | "NoExecute"
			}]
		}]
		// +usage=ResourceFlavors another queue creates, which resourceGroups names here without creating them. Every flavour resourceGroups names is in flavors or here
		// +ui:label=Existing Flavors
		// +ui:advanced
		existingFlavors?: [...string]
		// +usage=The quota: groups of resources, each with the flavours that offer them and how much of each this queue may use. Every flavour in a group lists the same resources in the same order, and a resource is in one group only
		// +ui:label=Resource Groups
		resourceGroups: [...{
			// +usage=Flavours offering this group's resources, tried in order
			// +ui:label=Flavors
			// +ui:rowKey=name
			// +ui:itemLabel=name
			flavors: [_, ...] & [...{
				// +usage=Name of a ResourceFlavor, created in flavors or named in existingFlavors
				// +ui:label=Name
				name: string
				// +usage=Resources this flavour gives the queue
				// +ui:label=Resources
				// +ui:rowKey=name
				// +ui:itemLabel=name
				resources: [...{
					// +usage=Resource name, such as cpu, memory or nvidia.com/gpu
					// +ui:label=Name
					// +ui:placeholder=cpu
					name: string
					// +usage=Quota of the resource, a quantity such as 16, 500m or 64Gi
					// +ui:label=Nominal
					// +ui:placeholder=16
					nominal: #Quantity
					// +usage=How much more the queue may borrow from its cohort. Default: no limit
					// +ui:label=Borrowing Limit
					borrowingLimit?: #Quantity
					// +usage=How much of its quota the queue lends to its cohort. Default: all of it
					// +ui:label=Lending Limit
					lendingLimit?: #Quantity
				}]
			}]
		}]
		// +usage=Cohort to share unused quota within: queues in one cohort borrow from each other
		// +ui:label=Cohort
		// +ui:advanced
		cohort?: string
		// +usage=LocalQueues, one per namespace, that the namespace's workloads name in the kueue/v1alpha1/queued trait
		// +ui:label=Local Queues
		// +ui:rowKey=namespace
		// +ui:itemLabel=namespace
		localQueues?: [...{
			// +usage=Namespace of the LocalQueue
			// +ui:label=Namespace
			namespace: string
			// +usage=Name of the LocalQueue. Default: the ClusterQueue's name. A LocalQueue named default queues every workload in its namespace that names no queue, so it needs defaultQueue
			// +ui:label=Name
			name?: string
			// +usage=Set true on a LocalQueue named default, to mean it: it queues every workload in its namespace that names no queue
			// +ui:label=Default Queue
			defaultQueue: *false | bool
		}]
		// +usage=Namespaces whose workloads the queue admits: localQueues (those of the LocalQueues above), all, or selector (namespaceSelector)
		// +ui:label=Namespaces
		// +ui:advanced
		namespaces: *"localQueues" | "all" | "selector"
		// +usage=With namespaces selector, the labels of the namespaces admitted
		// +ui:label=Namespace Selector
		// +ui:advanced
		namespaceSelector?: {
			// +usage=Labels the namespaces must have
			// +ui:label=Match Labels
			matchLabels?: [string]: string
			// +usage=Label rules the namespaces must meet
			// +ui:label=Match Expressions
			matchExpressions?: [...{
				// +usage=Label to match
				key: string
				// +usage=How the label is matched
				operator: "In" | "NotIn" | "Exists" | "DoesNotExist"
				// +usage=Values for In and NotIn
				values?: [...string]
			}]
		}
		// +usage=BestEffortFIFO admits a later workload that fits while an earlier one waits; StrictFIFO keeps the order
		// +ui:label=Queueing
		// +ui:advanced
		queueing: *"BestEffortFIFO" | "StrictFIFO"
		// +usage=When an incoming workload may evict admitted ones
		// +ui:label=Preemption
		// +ui:advanced
		preemption: {
			// +usage=Within this queue: Never, LowerPriority, or LowerOrNewerEqualPriority
			// +ui:label=Within Queue
			withinQueue: *"Never" | "LowerPriority" | "LowerOrNewerEqualPriority"
			// +usage=To take back quota lent to the cohort: Never, LowerPriority, or Any
			// +ui:label=Reclaim Within Cohort
			reclaimWithinCohort: *"Never" | "LowerPriority" | "Any"
		}
		// +usage=AdmissionChecks a workload must pass before it runs, such as the one a kueue/v1alpha1/multikueue component makes to send it to a worker cluster
		// +ui:label=Admission Checks
		// +ui:advanced
		admissionChecks?: [...string]
		// +usage=Pause the queue: Hold admits nothing new, HoldAndDrain also evicts what it admitted. Default: None
		// +ui:label=Stop
		// +ui:advanced
		stop: *"None" | "Hold" | "HoldAndDrain"
	}
}
