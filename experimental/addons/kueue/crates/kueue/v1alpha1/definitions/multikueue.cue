multikueue: {
	type:        "component"
	description: "MultiKueue on the manager cluster: an AdmissionCheck that sends a queue's workloads to worker clusters, each reached through a ClusterProfile in Kueue's namespace. Name the check in a kueue/v1alpha1/queue component's admissionChecks. Cluster scoped, so only an Application in vela-system can use it."
	attributes: {
		workload: {
			definition: {
				apiVersion: "kueue.x-k8s.io/v1beta2"
				kind:       "AdmissionCheck"
			}
			type: "admissionchecks.kueue.x-k8s.io"
		}
		status: {
			healthPolicy: #"""
				_active: {
					o: _
					out: len([for c in *o.status.conditions | [] if c.type == "Active" && c.status == "True" {c}]) > 0
				}
				isHealth: (_active & {o: context.output}).out && len([for o in context.outputs if o.kind == "MultiKueueCluster" if !(_active & {"o": o}).out {o}]) == 0
				"""#
			customStatus: #"""
				_why: {
					o: _
					text: [for c in *o.status.conditions | [] if c.type == "Active" && c.status != "True" {
						[if c.reason != _|_ if c.message != _|_ {"\(c.reason): \(c.message)"}, if c.reason != _|_ {c.reason}, "inactive"][0]
					}, "waiting for Kueue"][0]
				}
				_clusters: [for o in context.outputs if o.kind == "MultiKueueCluster" {o}]
				_down: [for o in _clusters if len([for c in *o.status.conditions | [] if c.type == "Active" && c.status == "True" {c}]) == 0 {o}]
				message: [
					for o in _down {"worker \(o.metadata.name): \((_why & {"o": o}).text)"},
					if len([for c in *context.output.status.conditions | [] if c.type == "Active" && c.status == "True" {c}]) == 0 {"AdmissionCheck \(context.output.metadata.name): \((_why & {"o": context.output}).text)"},
					"Active, \(len(_clusters)) worker clusters connected",
				][0]
				"""#
			details: #"""
				admissionCheck: context.output.metadata.name
				workers: "\(len([for o in context.outputs if o.kind == "MultiKueueCluster" {o}]))"
				"""#
		}
	}
}

template: {
	_name: [if parameter.name != _|_ {parameter.name}, context.name][0]
	_clusters: [for c in parameter.clusters {
		name: c.name
		profile: [if c.clusterProfile != _|_ {c.clusterProfile}, c.name][0]
	}]

	errs: [
		for c in parameter.clusters if c.kubeConfig != _|_ {
			"worker \(c.name) has a kubeConfig, which keeps a long-lived worker credential on the manager: this definition reaches workers through ClusterProfiles only"
		},
		for i, c in _clusters if len([for j, d in _clusters if j < i && d.name == c.name {d}]) > 0 {
			"worker \(c.name) is listed twice"
		},
	]

	output: {
		apiVersion: "kueue.x-k8s.io/v1beta2"
		kind:       "AdmissionCheck"
		metadata: name: _name
		spec: {
			controllerName: "kueue.x-k8s.io/multikueue"
			parameters: {apiGroup: "kueue.x-k8s.io", kind: "MultiKueueConfig", name: _name}
		}
	}

	outputs: {
		config: {
			apiVersion: "kueue.x-k8s.io/v1beta2"
			kind:       "MultiKueueConfig"
			metadata: name: _name
			spec: clusters: [for c in _clusters {c.name}]
		}
		// Each worker through its ClusterProfile alone: no kubeconfig, so no worker credential is kept on the manager.
		for c in _clusters {
			"cluster-\(c.name)": {
				apiVersion: "kueue.x-k8s.io/v1beta2"
				kind:       "MultiKueueCluster"
				metadata: name: c.name
				spec: clusterSource: clusterProfileRef: name: c.profile
			}
		}
	}

	parameter: {
		// +usage=Name of the AdmissionCheck and its MultiKueueConfig, which a queue's admissionChecks names. Default: the component's name
		// +ui:label=Name
		name?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=Worker clusters to send workloads to, each a MultiKueueCluster reached through a ClusterProfile in Kueue's namespace. Each worker runs Kueue with a LocalQueue and ClusterQueue of the same names as the manager's
		// +ui:label=Workers
		// +ui:rowKey=name
		// +ui:itemLabel=name
		clusters: [_, ...] & [...{
			// +usage=Name of the MultiKueueCluster
			// +ui:label=Name
			// +ui:placeholder=worker-1
			name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			// +usage=ClusterProfile in Kueue's namespace that reaches the worker, as the cluster inventory (OCM, a cloud's fleet) publishes it. Default: the worker's name
			// +ui:label=Cluster Profile
			clusterProfile?: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
		}]
	}
}
