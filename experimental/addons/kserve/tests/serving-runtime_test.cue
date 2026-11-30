import "vela/test"

_runtime: {
	definition: "../crates/kserve/v1alpha1/definitions/serving-runtime"
	context: {name: "team-sklearn", namespace: "ml-demo"}
}

_sklearn: {
	image: "registry.example.com/kserve/sklearnserver:v0.21.0"
	formats: [{name: "sklearn", version: "1"}]
}

"a ServingRuntime in the Application's namespace by default": test.#ComponentRender & _runtime & {
	parameter: _sklearn & {args: ["--model_name={{.Name}}", "--model_dir=/mnt/models", "--http_port=8080"]}
	expect: output: {
		apiVersion: "serving.kserve.io/v1alpha1"
		kind:       "ServingRuntime"
		metadata: name: "team-sklearn"
		spec: {
			supportedModelFormats: [{name: "sklearn", version: "1", autoSelect: true, priority?: _|_}]
			multiModel:        false
			disabled:          false
			protocolVersions?: _|_
			containers: [{
				name:  "kserve-container"
				image: "registry.example.com/kserve/sklearnserver:v0.21.0"
				args: ["--model_name={{.Name}}", "--model_dir=/mnt/models", "--http_port=8080"]
				ports: [{containerPort: 8080, protocol: "TCP"}]
				resources?: _|_
			}]
		}
	}
}

"scope cluster makes a ClusterServingRuntime": test.#ComponentRender & _runtime & {
	parameter: _sklearn & {scope: "cluster"}
	expect: output: kind: "ClusterServingRuntime"
}

"refuses a scope other than namespace or cluster": test.#ComponentRender & _runtime & {
	parameter: _sklearn & {scope: "global"}
	expect: error: =~"parameter.scope: .*empty disjunction"
}

"formats, protocols, resources and placement pass through": test.#ComponentRender & _runtime & {
	parameter: {
		image: "registry.example.com/team/server:1.0"
		formats: [{name: "sklearn", priority: 2}, {name: "xgboost", version: "2", autoSelect: false}]
		protocols: ["v1", "v2"]
		command: ["python", "-m", "server"]
		env: [{name: "WORKERS", value: "2"}, {name: "TOKEN", secretRef: {name: "server", key: "token"}}]
		port: 9000
		resources: {requests: {cpu: "500m", memory: "1Gi"}, limits: memory: "2Gi"}
		multiModel: true
		nodeSelector: pool: "ml"
		tolerations: [{key: "ml", operator: "Exists"}]
	}
	expect: output: spec: {
		supportedModelFormats: [
			{name: "sklearn", autoSelect: true, priority: 2, version?: _|_},
			{name: "xgboost", version: "2", autoSelect: false},
		]
		protocolVersions: ["v1", "v2"]
		multiModel: true
		nodeSelector: pool: "ml"
		tolerations: [{key: "ml", operator: "Exists"}]
		containers: [{
			command: ["python", "-m", "server"]
			env: [{name: "WORKERS", value: "2"}, {name: "TOKEN", valueFrom: secretKeyRef: {name: "server", key: "token"}}]
			ports: [{containerPort: 9000}]
			resources: {requests: {cpu: "500m", memory: "1Gi"}, limits: memory: "2Gi"}
		}]
	}
}

"refuses a runtime that serves no format": test.#ComponentRender & _runtime & {
	parameter: {image: "x:1", formats: []}
	expect: error: =~"formats"
}

"refuses a protocol KServe does not have": test.#ComponentRender & _runtime & {
	parameter: _sklearn & {protocols: ["v3"]}
	expect: error: =~"parameter.protocols.0: .*empty disjunction"
}

"says what it serves, with no health of its own": test.#ComponentStatus & _runtime & {
	parameter: {image: _sklearn.image, formats: [{name: "sklearn", version: "1"}, {name: "xgboost"}], protocols: ["v1", "v2"]}
	observed: output: {}
	expect: {
		healthy: true
		message: "Serves sklearn 1, xgboost over v1, v2"
		details: {kind: "ServingRuntime", formats: "sklearn 1, xgboost", protocols: "v1, v2"}
	}
}

"without protocols the message names the formats alone": test.#ComponentStatus & _runtime & {
	parameter: _sklearn
	observed: output: {}
	expect: {message: "Serves sklearn 1", details: protocols?: _|_}
}

"a disabled runtime says so": test.#ComponentStatus & _runtime & {
	parameter: _sklearn & {disabled: true, scope: "cluster"}
	observed: output: {}
	expect: {healthy: true, message: "Disabled", details: kind: "ClusterServingRuntime"}
}
