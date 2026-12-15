package main

const: {
	// +usage=The const name of the resource
	name: "vela-workflow"
	// +usage=The namespace of the addon application
	namespace: "vela-system"
	// +usage=The label value (config.oam.dev/type) the controller reads its HTTP deny list ConfigMaps by
	httpDenyTemplate: "vela-workflow-http-deny"
}

parameter: {
	image:                *"oamdev/vela-workflow" | string
	version:              *"0.8.0" | string
	imagePullPolicy:      *"IfNotPresent" | "Never" | "Always"
	concurrentReconciles: *4 | int
	kubeQPS:              *50 | int
	kubeBurst:            *100 | int
	resources: {
		requests: {
			cpu:    *"50m" | string
			memory: *"20Mi" | string
		}
		limits: {
			cpu:    *"500m" | string
			memory: *"1Gi" | string
		}
	}
	maxWorkflowWaitBackoffTime:     *60 | int
	maxWorkflowFailedBackoffTime:   *300 | int
	maxWorkflowStepErrorRetryTimes: *10 | int
	// +usage=Inject the CUE_EXPERIMENT env var (evalv3=0,keepvalidators=0) into the controller to disable experimental CUE features during the v0.14.x migration window
	enableCueExpVariable: *true | bool
	// +usage=The max number of items a forEach step may iterate, greater than 0
	forEachMaxItems: *50 | int
	// +usage=Let a WorkflowRun annotated workflowrun.oam.dev/cel-expressions: "true" use $( ) expressions in step properties, forEach items and if conditions
	enableCelExpressions: *false | bool
	// +usage=The longest timeout a workflow HTTP request may set, as a Go duration with a unit greater than 0 (for example 60s)
	httpMaxTimeout: *"60s" | string
	// +usage=The largest response body a workflow HTTP request may read, in bytes, greater than 0
	httpMaxResponseBytes: *1048576 | int
}
