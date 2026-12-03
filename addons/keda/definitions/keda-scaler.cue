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
	description: "Configure auto scale rule for your workload."
	labels: {}
	type: "trait"
}
template: {
	parameter: {
		triggers: [...#Trigger]
		scaleTargetRef: {
			//+usage=Specify apiVersion for target workload
			apiVersion: *"apps/v1" | string
			//+usage=Specify kind for target workload
			kind: *"Deployment" | string
			//+usage=Specify containerName, default to find this path ".spec.template.spec.containers[0]"
			envSourceContainerName: *"" | string
			//+usage=Specify the instance name for target workload
			name: *context.name | string
		}
		//+usage=specify the polling interval of metrics,  Default: 30 seconds
		pollingInterval: *30 | int
		//+usage=Specify the cool down period that prevents the scaler from scaling down after each trigger activation. Default: 60 seconds
		cooldownPeriod: *60 | int
		//+usage=Specify the idle period that the scaler to scale to zero. Default: ignored, must be less than minReplicaCount.
		idleReplicaCount: *0 | int
		//+usage=Specify the minimal replica count. Default: 0.
		minReplicaCount: *1 | int
		//+usage=Specify the maximal replica count. Default: 100.
		maxReplicaCount: *100 | int
		//+usage=Specify the fallback value when the metrics server is not available.       
		fallback: {
			//+usage=Specify the failure threshold of the scaler. Default: 3.
			failureThreshold: *3 | int
			//+usage=Specify the replica when failed to get metrics. Default to minReplicaCount.
			replicas: *minReplicaCount | int
		}
	}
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
				fallback:         parameter.fallback
				triggers:         parameter.triggers
			}
		}
	}
	#Trigger: {
		//+usage= specify the type of trigger, the rest spec here aligns with KEDA spec
		type: string
		//+usage= specify the metadata of trigger, the spec aligns with the spec of KEDA https://keda.sh/docs/2.8/scalers/
		metadata: {
			...
		}
		...
	}
}
