autoscaler: {
	type:        "trait"
	description: "Scales the component's workload with Datadog Kubernetes Autoscaling, through a DatadogPodAutoscaler: replicas, and with Datadog's recommendations, requests. Needs the addon's features.autoscaling; use it instead of the hpa trait, not beside it."
	attributes: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps"]
		podDisruptive: false
		status: {
			healthPolicy: #"""
				_conditions: *context.outputs.autoscaler.status.conditions | []
				_active: [for c in _conditions if c.type == "Active" && c.status == "True" {c}]
				_errors: [for c in _conditions if c.type == "Error" && c.status == "True" {c}]
				isHealth: len(_active) > 0 && len(_errors) == 0
				"""#
			customStatus: #"""
				_s: *context.outputs.autoscaler.status | {}
				_conditions: *_s.conditions | []
				_active: [for c in _conditions if c.type == "Active" && c.status == "True" {c}]
				_errors: [for c in _conditions if c.type == "Error" && c.status == "True" {c}]
				_current: *_s.currentReplicas | -1
				_desired: *_s.horizontal.target.desiredReplicas | -1
				message: [
					for c in _errors if c.message != _|_ {"Error: \(c.message)"},
					if len(_active) > 0 && _current >= 0 && _desired >= 0 {"Active: \(_current) replicas, \(_desired) recommended"},
					if len(_active) > 0 {"Active"},
					"Waiting for the Datadog Cluster Agent: workload autoscaling is on with the addon's features.autoscaling",
				][0]
				"""#
			details: #"""
				$s: *context.outputs.autoscaler.status | {}
				if $s.currentReplicas != _|_ {currentReplicas: "\($s.currentReplicas)"}
				if $s.horizontal.target.desiredReplicas != _|_ {desiredReplicas: "\($s.horizontal.target.desiredReplicas)"}
				if $s.vertical.target.podCPURequest != _|_ {cpuRequest: "\($s.vertical.target.podCPURequest)"}
				if $s.vertical.target.podMemoryRequest != _|_ {memoryRequest: "\($s.vertical.target.podMemoryRequest)"}
				"""#
		}
	}
}

template: {
	errs: [
		if parameter.maxReplicas < parameter.minReplicas {
			"maxReplicas \(parameter.maxReplicas) is below minReplicas \(parameter.minReplicas)"
		},
	]

	outputs: autoscaler: {
		apiVersion: "datadoghq.com/v1alpha2"
		kind:       "DatadogPodAutoscaler"
		metadata: name: context.name
		spec: {
			owner: "Local"
			targetRef: {apiVersion: context.output.apiVersion, kind: context.output.kind, name: context.name}
			constraints: {minReplicas: parameter.minReplicas, maxReplicas: parameter.maxReplicas}
			if parameter.objectives != _|_ {
				objectives: [for o in parameter.objectives {
					if o.container == _|_ {
						type: "PodResource"
						podResource: {name: o.resource, value: {type: "Utilization", utilization: o.utilization}}
					}
					if o.container != _|_ {
						type: "ContainerResource"
						containerResource: {name: o.resource, container: o.container, value: {type: "Utilization", utilization: o.utilization}}
					}
				}]
			}
			applyPolicy: {
				mode: parameter.mode
				if parameter.scaleUp != _|_ {scaleUp: parameter.scaleUp}
				if parameter.scaleDown != _|_ {scaleDown: parameter.scaleDown}
			}
		}
	}

	#Scaling: {
		// +usage=Which rule wins when several allow a change: Max (the largest), Min (the smallest) or Disabled (no scaling this way)
		// +ui:label=Strategy
		strategy?: "Max" | "Min" | "Disabled"
		// +usage=Seconds of past recommendations to look back over before acting, from 0 to 3600
		// +ui:label=Stabilization Window Seconds
		stabilizationWindowSeconds?: int & >=0 & <=3600
		// +usage=How fast replicas may change: by so many pods or percent in each period
		// +ui:label=Rules
		rules?: [...{
			// +usage=Pods or Percent
			// +ui:label=Type
			type: "Pods" | "Percent"
			// +usage=How many pods, or what percentage, in one period
			// +ui:label=Value
			value: int & >=0
			// +usage=The period, in seconds, from 1 to 3600
			// +ui:label=Period Seconds
			periodSeconds: int & >=1 & <=3600
		}]
	}

	parameter: {
		// +usage=Fewest replicas
		// +ui:label=Min Replicas
		minReplicas: *1 | int & >=1
		// +usage=Most replicas
		// +ui:label=Max Replicas
		maxReplicas: int & >=1
		// +usage=Resource utilisation to hold, for the pod or one container. Default: Datadog's, 80% of the pod's CPU requests
		// +ui:label=Objectives
		// +ui:itemLabel=resource
		objectives?: [...{
			// +usage=cpu or memory
			// +ui:label=Resource
			resource: "cpu" | "memory"
			// +usage=Percentage of the requests to hold usage at
			// +ui:label=Utilization
			utilization: int & >=1 & <=100
			// +usage=Container whose usage counts. Leave empty for the whole pod
			// +ui:label=Container
			container?: string
		}]
		// +usage=Apply changes Datadog recommends, or Preview them in Datadog only
		// +ui:label=Mode
		mode: *"Apply" | "Preview"
		// +usage=How scaling up is paced
		// +ui:advanced
		// +ui:label=Scale Up
		scaleUp?: #Scaling
		// +usage=How scaling down is paced
		// +ui:advanced
		// +ui:label=Scale Down
		scaleDown?: #Scaling
	}
}
