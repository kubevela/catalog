import "vela/test"

_isvc: {
	definition: "../crates/kserve/v1alpha1/definitions/inference-service"
	context: {name: "sklearn-iris", namespace: "ml-demo"}
}

_iris: {modelFormat: "sklearn", storageUri: "gs://kfserving-examples/models/sklearn/1.0/model"}

"a model from its format and storage URI, one replica": test.#ComponentRender & _isvc & {
	parameter: _iris
	expect: output: {
		apiVersion: "serving.kserve.io/v1beta1"
		kind:       "InferenceService"
		metadata: {name: "sklearn-iris", annotations: {"serving.kserve.io/stop"?: _|_, "serving.kserve.io/deploymentMode"?: _|_}}
		spec: predictor: {
			minReplicas: 1
			maxReplicas: 1
			model: {
				modelFormat: {name: "sklearn", version?: _|_}
				storageUri: "gs://kfserving-examples/models/sklearn/1.0/model"
				runtime?:   _|_
				resources?: _|_
			}
			serviceAccountName?: _|_
			timeout?:            _|_
		}
	}
}

"every model setting reaches the predictor": test.#ComponentRender & _isvc & {
	parameter: _iris & {
		modelFormatVersion: "1"
		runtime:            "kserve-sklearnserver"
		protocolVersion:    "v2"
		args: ["--workers=2"]
		resources: {requests: {cpu: "100m", memory: "512Mi"}, limits: {cpu: "1", memory: "1Gi"}}
		replicas:           2
		serviceAccountName: "models-s3"
		timeout:            60
		nodeSelector: pool: "ml"
		tolerations: [{key: "ml", operator: "Exists", effect: "NoSchedule"}]
	}
	expect: output: spec: predictor: {
		minReplicas:        2
		maxReplicas:        2
		serviceAccountName: "models-s3"
		timeout:            60
		nodeSelector: pool: "ml"
		tolerations: [{key: "ml", operator: "Exists", effect: "NoSchedule"}]
		model: {
			modelFormat: {name: "sklearn", version: "1"}
			runtime:         "kserve-sklearnserver"
			protocolVersion: "v2"
			args: ["--workers=2"]
			resources: {requests: {cpu: "100m", memory: "512Mi"}, limits: {cpu: "1", memory: "1Gi"}}
		}
	}
}

"env takes a value, or a key of a Secret, never a secret value": test.#ComponentRender & _isvc & {
	parameter: {
		modelFormat: "huggingface"
		storageUri:  "hf://Qwen/Qwen2.5-0.5B-Instruct"
		env: [{name: "HF_HUB_OFFLINE", value: "0"}, {name: "HF_TOKEN", secretRef: {name: "hf-token", key: "token"}}]
	}
	expect: output: spec: predictor: model: env: [
		{name: "HF_HUB_OFFLINE", value: "0"},
		{name: "HF_TOKEN", valueFrom: secretKeyRef: {name: "hf-token", key: "token"}},
	]
}

"refuses an env entry with both a value and a secret": test.#ComponentRender & _isvc & {
	parameter: _iris & {env: [{name: "X", value: "1", secretRef: {name: "s", key: "k"}}]}
	expect: error: =~"env X takes a value or a secretRef, not both"
}

"refuses an env entry with neither": test.#ComponentRender & _isvc & {
	parameter: _iris & {env: [{name: "X"}]}
	expect: error: =~"env X needs a value or a secretRef"
}

"refuses a storage URI KServe cannot read": test.#ComponentRender & _isvc & {
	parameter: {modelFormat: "sklearn", storageUri: "ftp://models.example.com/iris"}
	expect: error: =~#"invalid value "ftp://models.example.com/iris""#
}

"takes each storage scheme KServe reads": test.#ComponentRender & _isvc & {
	parameter: {modelFormat: "sklearn", storageUri: "pvc://models/iris"}
	expect: output: spec: predictor: model: storageUri: "pvc://models/iris"
}

"refuses a protocol KServe does not have": test.#ComponentRender & _isvc & {
	parameter: _iris & {protocolVersion: "v3"}
	expect: error: =~"parameter.protocolVersion: .*empty disjunction"
}

"refuses no replicas: stop the model instead": test.#ComponentRender & _isvc & {
	parameter: _iris & {replicas: 0}
	expect: error: =~"parameter.replicas: invalid value 0"
}

"deploymentMode and stop are annotations": test.#ComponentRender & _isvc & {
	parameter: _iris & {deploymentMode: "Knative", stop: true}
	expect: output: metadata: annotations: {
		"serving.kserve.io/deploymentMode": "Knative"
		"serving.kserve.io/stop":           "true"
	}
}

// Status.

"healthy once ready, with its address and runtime in the details": test.#ComponentStatus & _isvc & {
	parameter: _iris
	observed: output: status: {
		conditions: [
			{type: "IngressReady", status: "True"},
			{type: "PredictorReady", status: "True"},
			{type: "Ready", status: "True"},
		]
		url: "http://sklearn-iris-ml-demo.example.com"
		address: url: "http://sklearn-iris-predictor.ml-demo.svc.cluster.local"
		deploymentMode:            "Standard"
		clusterServingRuntimeName: "kserve-sklearnserver"
		modelStatus: {
			states: {activeModelState: "Loaded", targetModelState: "Loaded"}
			transitionStatus: "UpToDate"
		}
	}
	expect: {
		healthy: true
		message: "Ready"
		details: {
			url:            "http://sklearn-iris-ml-demo.example.com"
			address:        "http://sklearn-iris-predictor.ml-demo.svc.cluster.local"
			deploymentMode: "Standard"
			runtime:        "kserve-sklearnserver"
			modelState:     "Loaded"
		}
	}
}

"a namespaced runtime is named in the details too": test.#ComponentStatus & _isvc & {
	parameter: _iris
	observed: output: status: {
		conditions: [{type: "Ready", status: "True"}]
		servingRuntimeName: "team-sklearn"
	}
	expect: details: runtime: "team-sklearn"
}

"a model that cannot load says why": test.#ComponentStatus & _isvc & {
	parameter: _iris
	observed: output: status: {
		conditions: [{type: "PredictorReady", status: "False", reason: "ModelLoadFailed"}, {type: "Ready", status: "False"}]
		modelStatus: {
			transitionStatus: "BlockedByFailedLoad"
			states: activeModelState: "FailedToLoad"
			lastFailureInfo: {reason: "ModelLoadFailed", message: "Failed to locate model at gs://bucket/missing"}
		}
	}
	expect: {
		healthy: false
		message: "Model failed to load: ModelLoadFailed: Failed to locate model at gs://bucket/missing"
		details: modelState: "FailedToLoad"
	}
}

"a model that cannot load gives the last line of the storage initializer's log, without its logging prefix": test.#ComponentStatus & _isvc & {
	parameter: _iris
	observed: output: status: {
		conditions: [{type: "PredictorReady", status: "False"}, {type: "Ready", status: "False"}]
		modelStatus: {
			transitionStatus: "BlockedByFailedLoad"
			lastFailureInfo: {
				reason:  "ModelLoadFailed"
				message: """
					2026-11-29 22:33:12.013 1 storage.initializer INFO [initializer-entrypoint:<module>():17] Initializing, args: (src_uri, dest_path): [('gs://bucket/missing', '/mnt/models')]
					2026-11-29 22:33:16.123 1 storage.initializer ERROR [storage_errors.py:raise_storage_error():42] GCS error for gs://bucket/missing: 404
					2026-11-29 22:33:16.123 1 storage.initializer ERROR [initializer-entrypoint:<module>():28] Storage initialization failed: GCS resource 'bucket' not found.

					"""
			}
		}
	}
	expect: message: "Model failed to load: ModelLoadFailed: Storage initialization failed: GCS resource 'bucket' not found."
}

"not ready names the first condition that is not, with its message": test.#ComponentStatus & _isvc & {
	parameter: _iris
	observed: output: status: conditions: [
		{type: "IngressReady", status: "False", message: "Ingress has not been created"},
		{type: "PredictorReady", status: "False", reason: "MinimumReplicasUnavailable", message: "Deployment does not have minimum availability."},
		{type: "Ready", status: "False"},
	]
	expect: {healthy: false, message: "PredictorReady: Deployment does not have minimum availability."}
}

"not ready with only a reason gives the reason": test.#ComponentStatus & _isvc & {
	parameter: _iris
	observed: output: status: conditions: [
		{type: "PredictorReady", status: "True"},
		{type: "IngressReady", status: "False", reason: "IngressNotConfigured"},
		{type: "Ready", status: "False"},
	]
	expect: {healthy: false, message: "IngressReady: IngressNotConfigured"}
}

"a stopped model is healthy, and says so": test.#ComponentStatus & _isvc & {
	parameter: _iris & {stop: true}
	observed: output: status: conditions: [
		{type: "Stopped", status: "True"},
		{type: "PredictorReady", status: "False", reason: "Stopped"},
		{type: "Ready", status: "False"},
	]
	expect: {healthy: true, message: "Stopped"}
}

"waiting before KServe reports anything": test.#ComponentStatus & _isvc & {
	parameter: _iris
	observed: output: {}
	expect: {healthy: false, message: "Waiting for KServe"}
}

"the details leave out what KServe has not reported": test.#ComponentStatus & _isvc & {
	parameter: _iris
	observed: output: status: conditions: [{type: "Ready", status: "False"}]
	expect: details: {url?: _|_, address?: _|_, runtime?: _|_, modelState?: _|_, latestReadyRevision?: _|_}
}

"a Knative model names its ready revision": test.#ComponentStatus & _isvc & {
	parameter: _iris
	observed: output: status: {
		conditions: [{type: "Ready", status: "True"}]
		components: predictor: latestReadyRevision: "sklearn-iris-predictor-00002"
	}
	expect: details: latestReadyRevision: "sklearn-iris-predictor-00002"
}
