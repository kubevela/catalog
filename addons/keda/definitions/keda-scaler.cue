"keda-auto-scaler": {
	annotations: {}
	attributes: {
		appliesToWorkloads: [
			"deployments.apps",
			"statefulsets.apps",
		]
		// Each of these makes or drives the HPA KEDA would make, or sets replicas KEDA would change back.
		conflictsWith: ["hpa", "cpuscaler", "scaler", "keda-v1alpha1-autoscaler", "keda-v1alpha1-http-autoscaler", "datadog-operator-v1alpha1-autoscaler"]
		podDisruptive:   false
		workloadRefPath: ""
		status: customStatus: #"""
			_conditions: *context.outputs.scaler.status.conditions | []
			_is: {for c in _conditions {(c.type): c}}
			message: [
				if _is.Ready == _|_ {"Waiting for KEDA"},
				if _is.Ready != _|_ if _is.Ready.status != "True" if _is.Ready.message != _|_ {"Not ready: \(_is.Ready.message)"},
				if _is.Ready != _|_ if _is.Ready.status != "True" {"Not ready"},
				if _is.Paused != _|_ if _is.Paused.status == "True" {"Paused"},
				if _is.Fallback != _|_ if _is.Fallback.status == "True" {"Fallback: KEDA can't read the triggers, so it holds the fallback replicas"},
				if _is.Active != _|_ if _is.Active.status == "True" {"Active"},
				"Idle",
			][0]
			"""#
	}
	description: "Superseded by keda/v1alpha1/autoscaler, and hidden from VelaUX's pickers: scales the workload with a KEDA ScaledObject from triggers written as KEDA writes them. Kept for Applications that use it."
	labels: "ui-hidden": "true"
	type: "trait"
}
template: {
	parameter: {
		// +usage=KEDA triggers, each as KEDA writes it: a type and its metadata, as on KEDA's scaler pages
		// +ui:label=Triggers
		// +ui:itemLabel=type
		triggers: [...#Trigger]
		// +usage=The workload to scale. Default: the component's
		// +ui:label=Scale Target
		scaleTargetRef: {
			// +usage=The workload's API version
			// +ui:label=API Version
			apiVersion: *"apps/v1" | string
			// +usage=The workload's kind
			// +ui:label=Kind
			kind: *"Deployment" | string
			// +usage=The container whose environment triggers read. Default: the first
			// +ui:label=Env Source Container
			envSourceContainerName: *"" | string
			// +usage=The workload's name. Default: the component's
			// +ui:label=Name
			name: *context.name | string
		}
		// +usage=Seconds between KEDA's checks of each trigger. Default: 30
		// +ui:label=Polling Interval
		pollingInterval: *30 | int
		// +usage=Seconds after the last active trigger before scaling to idleReplicaCount. Default: 60
		// +ui:label=Cooldown Period
		cooldownPeriod: *60 | int
		// +usage=Replicas while no trigger is active, below minReplicaCount. Default: 0, so the workload scales to zero when idle
		// +ui:label=Idle Replica Count
		idleReplicaCount: *0 | int
		// +usage=Fewest replicas while a trigger is active. Default: 1
		// +ui:label=Min Replica Count
		minReplicaCount: *1 | int
		// +usage=Most replicas. Default: 100
		// +ui:label=Max Replica Count
		maxReplicaCount: *100 | int
		// +usage=Replicas to hold when a trigger keeps failing. Default: minReplicaCount after 3 failures
		// +ui:label=Fallback
		fallback?: {
			// +usage=Failed reads in a row before falling back. Default: 3
			// +ui:label=Failure Threshold
			failureThreshold: *3 | int
			// +usage=Replicas to hold. Default: minReplicaCount
			// +ui:label=Replicas
			replicas: *minReplicaCount | int
		}
	}
	_fallback: {
		failureThreshold: *3 | int
		replicas:         *parameter.minReplicaCount | int
	} & (*parameter.fallback | {})
	outputs: {
		scaler: {
			apiVersion: "keda.sh/v1alpha1"
			kind:       "ScaledObject"
			metadata: {
				name: context.name
			}
			spec: {
				scaleTargetRef:   parameter.scaleTargetRef
				pollingInterval:  parameter.pollingInterval
				cooldownPeriod:   parameter.cooldownPeriod
				idleReplicaCount: parameter.idleReplicaCount
				minReplicaCount:  parameter.minReplicaCount
				maxReplicaCount:  parameter.maxReplicaCount
				fallback:         _fallback
				triggers:         parameter.triggers
			}
		}
	}
	#Trigger: {
		// +usage=The scaler, such as cron, cpu or prometheus. Other trigger fields are as KEDA writes them
		// +ui:label=Type
		type: string
		// +usage=The scaler's settings, as its page on keda.sh names them
		// +ui:label=Metadata
		metadata: {
			...
		}
		...
	}
}
