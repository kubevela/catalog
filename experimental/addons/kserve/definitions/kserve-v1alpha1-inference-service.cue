"kserve-v1alpha1-inference-service": {
	type:        "component"
	description: "A model served by KServe from a storage URI: an InferenceService whose predictor loads the model with a serving runtime for its format."
	annotations: "definition.oam.dev/crate-full-name": "kserve-v1alpha1-inference-service"
	labels: {
		"definition.oam.dev/crate":             "kserve"
		"definition.oam.dev/crate-api-version": "v1alpha1"
		"definition.oam.dev/name":              "inference-service"
	}
	attributes: {
		crate:      "kserve"
		apiVersion: "v1alpha1"
		// Not inferenceservices.serving.kserve.io: the CLI applies an addon's definitions before its charts install
		// KServe's CRDs, and the definition webhook refuses a workload type it can't resolve.
		workload: type: "autodetects.core.oam.dev"
		status: {
			// A stopped model is in the state asked for.
			healthPolicy: #"""
				_conditions: *context.output.status.conditions | []
				isHealth: len([for c in _conditions if (c.type == "Ready" || c.type == "Stopped") && c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				import (
					"regexp"
					"strings"
				)

				_conditions: *context.output.status.conditions | []
				_failure: *context.output.status.modelStatus.lastFailureInfo | {}
				// The storage initializer's failure is its whole log: the last line says why, after a Python logging prefix.
				_message: *_failure.message | ""
				_lines: [if _message =~ "[^[:space:]]" for l in regexp.FindAll("[^[:cntrl:]]+", _message, -1) if strings.TrimSpace(l) != "" {l}]
				_why: [
					if len(_lines) > 0 {regexp.ReplaceAll("^[0-9-]+ [0-9:.]+ [0-9]+ [^ ]+ [A-Z]+ [[][^]]*[]] ", _lines[len(_lines)-1], "")},
					"see the predictor's pod log",
				][0]
				_transition: *context.output.status.modelStatus.transitionStatus | ""
				_down: [for t in ["PredictorReady", "IngressReady"] for c in _conditions if c.type == t && c.status == "False" {c}]
				message: [
					for c in _conditions if c.type == "Stopped" && c.status == "True" {"Stopped"},
					if _transition == "BlockedByFailedLoad" {"Model failed to load: \(*_failure.reason | "unknown reason"): \(_why)"},
					for c in _down if c.message != _|_ if c.message != "" {"\(c.type): \(c.message)"},
					for c in _down if c.reason != _|_ {"\(c.type): \(c.reason)"},
					for c in _conditions if c.type == "Ready" && c.status == "True" {"Ready"},
					"Waiting for KServe",
				][0]
				"""#
			details: #"""
				if context.output.status.url != _|_ {url: context.output.status.url}
				if context.output.status.address.url != _|_ {address: context.output.status.address.url}
				if context.output.status.deploymentMode != _|_ {deploymentMode: context.output.status.deploymentMode}
				if context.output.status.servingRuntimeName != _|_ {runtime: context.output.status.servingRuntimeName}
				if context.output.status.clusterServingRuntimeName != _|_ {runtime: context.output.status.clusterServingRuntimeName}
				if context.output.status.modelStatus.states.activeModelState != _|_ if context.output.status.modelStatus.states.activeModelState != "" {
					modelState: context.output.status.modelStatus.states.activeModelState
				}
				if context.output.status.components.predictor.latestReadyRevision != _|_ {
					latestReadyRevision: context.output.status.components.predictor.latestReadyRevision
				}
				"""#
		}
	}
}

template: {
	errs: [
		if parameter.env != _|_ for e in parameter.env if e.value != _|_ && e.secretRef != _|_ {
			"env \(e.name) takes a value or a secretRef, not both"
		},
		if parameter.env != _|_ for e in parameter.env if e.value == _|_ && e.secretRef == _|_ {
			"env \(e.name) needs a value or a secretRef"
		},
	]

	output: {
		apiVersion: "serving.kserve.io/v1beta1"
		kind:       "InferenceService"
		metadata: {
			name: context.name
			annotations: {
				if parameter.deploymentMode != _|_ {"serving.kserve.io/deploymentMode": parameter.deploymentMode}
				if parameter.stop {"serving.kserve.io/stop": "true"}
			}
		}
		spec: predictor: {
			// The kserve/v1alpha1/autoscaling trait sets its own bounds over these.
			minReplicas: parameter.replicas
			maxReplicas: parameter.replicas
			if parameter.serviceAccountName != _|_ {serviceAccountName: parameter.serviceAccountName}
			if parameter.timeout != _|_ {timeout: parameter.timeout}
			if parameter.nodeSelector != _|_ {nodeSelector: parameter.nodeSelector}
			if parameter.tolerations != _|_ {tolerations: parameter.tolerations}
			model: {
				modelFormat: {
					name: parameter.modelFormat
					if parameter.modelFormatVersion != _|_ {version: parameter.modelFormatVersion}
				}
				storageUri: parameter.storageUri
				if parameter.runtime != _|_ {runtime: parameter.runtime}
				if parameter.protocolVersion != _|_ {protocolVersion: parameter.protocolVersion}
				if parameter.args != _|_ {args: parameter.args}
				if parameter.env != _|_ {
					env: [for e in parameter.env {
						name: e.name
						if e.value != _|_ {value: e.value}
						if e.secretRef != _|_ {valueFrom: secretKeyRef: {name: e.secretRef.name, key: e.secretRef.key}}
					}]
				}
				if parameter.resources != _|_ {resources: parameter.resources}
			}
		}
	}

	#Quantities: {
		// +usage=CPU, in cores (0.5) or millicores (500m)
		// +ui:label=CPU
		cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
		// +usage=Memory, in bytes or with a suffix such as Mi or Gi
		// +ui:label=Memory
		memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
	}

	parameter: {
		// +usage=Format of the model, which picks the serving runtime: sklearn, xgboost, lightgbm, tensorflow, pytorch, onnx, triton, huggingface, pmml, paddle, mlflow, or one a runtime of your own declares
		// +ui:label=Model Format
		// +ui:placeholder=sklearn
		modelFormat: string
		// +usage=Version of the model format, where the runtime cares, such as 1 for scikit-learn 1.x
		// +ui:label=Model Format Version
		modelFormatVersion?: string
		// +usage=Where the model is: gs://, s3://, hf:// (a Hugging Face model), pvc:// (a claim, then the path in it), oci:// (a model image), http(s)://, hdfs:// or webhdfs://
		// +ui:label=Storage URI
		// +ui:placeholder=gs://kfserving-examples/models/sklearn/1.0/model
		storageUri: =~"^(gs|s3|hf|pvc|oci|https?|hdfs|webhdfs)://"
		// +usage=ServingRuntime or ClusterServingRuntime to serve it with. Leave empty for the one KServe picks for the format
		// +ui:label=Runtime
		// +ui:placeholder=kserve-sklearnserver
		runtime?: string
		// +usage=Inference protocol the model is served over: v1, v2 (Open Inference Protocol), grpc-v1 or grpc-v2. Leave empty for the runtime's own
		// +ui:label=Protocol Version
		protocolVersion?: "v1" | "v2" | "grpc-v1" | "grpc-v2"
		// +usage=Extra arguments for the model server, such as --model_name=qwen
		// +ui:label=Args
		args?: [...string]
		// +usage=Environment variables for the model server. A secret is given by reference, never by value
		// +ui:label=Env
		// +ui:rowKey=name
		// +ui:itemLabel=name
		env?: [...{
			// +usage=Variable name
			// +ui:label=Name
			name: string
			// +usage=Value, for a variable that is not a secret
			// +ui:label=Value
			value?: string
			// +usage=Key of a Secret in the Application's namespace to read the value from
			// +ui:label=Secret Ref
			secretRef?: {
				// +usage=Name of the Secret
				// +ui:label=Name
				name: string
				// +usage=Key in the Secret that holds the value
				// +ui:label=Key
				key: string
			}
		}]
		// +usage=CPU and memory for the model server. Leave empty for the addon's defaultResources
		// +ui:label=Resources
		resources?: {
			// +usage=What the model server is guaranteed
			// +ui:label=Requests
			requests?: #Quantities
			// +usage=The most the model server may use
			// +ui:label=Limits
			limits?: #Quantities
		}
		// +usage=Replicas of the model. The kserve/v1alpha1/autoscaling trait sets a range instead. Default: 1
		// +ui:label=Replicas
		replicas: *1 | int & >=1
		// +usage=Service account the model runs as, which carries its storage credentials (an S3 Secret, a GCS key)
		// +ui:label=Service Account
		serviceAccountName?: string
		// +usage=Stop the model: KServe removes its pods and keeps the InferenceService. A stopped model counts as healthy
		// +ui:label=Stop
		stop: *false | bool
		// +usage=Deployment mode of this model, Standard or Knative, in place of the addon's deploymentMode
		// +ui:advanced
		// +ui:label=Deployment Mode
		deploymentMode?: "Standard" | "Knative"
		// +usage=Seconds a request may take before it is cut off
		// +ui:advanced
		// +ui:label=Timeout
		timeout?: int & >=1
		// +usage=Run the model only on nodes with these labels
		// +ui:advanced
		// +ui:label=Node Selector
		nodeSelector?: [string]: string
		// +usage=Taints the model's pods tolerate, such as a GPU node pool's
		// +ui:advanced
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
			// +usage=With effect NoExecute, how long the pod stays on a node after the taint appears
			// +ui:label=Toleration Seconds
			tolerationSeconds?: int
		}]
	}
}
