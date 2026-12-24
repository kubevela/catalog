import "vela/test"

_sidecar: {
	definition: "../crates/dapr/v1alpha1/definitions/sidecar"
	context: {name: "orders", namespace: "shop"}
}

_deployment: workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "orders"}

"a sidecar under the component's name, calling out only": test.#TraitRender & _sidecar & _deployment & {
	parameter: {}
	expect: output: spec: template: metadata: {
		annotations: {
			"dapr.io/enabled":        "true"
			"dapr.io/app-id":         "orders"
			"dapr.io/app-protocol":   "http"
			"dapr.io/log-level":      "info"
			"dapr.io/enable-metrics": "true"
		} @exact()
	}
}

"an app reached on its port over gRPC, with a Configuration": test.#TraitRender & _sidecar & _deployment & {
	parameter: {appId: "orders-api", appPort: 50051, appProtocol: "grpc", config: "tracing"}
	expect: output: spec: template: metadata: annotations: {
		"dapr.io/app-id":       "orders-api"
		"dapr.io/app-port":     "50051"
		"dapr.io/app-protocol": "grpc"
		"dapr.io/config":       "tracing"
	}
}

"the sidecar's settings, each as its annotation": test.#TraitRender & _sidecar & _deployment & {
	parameter: {
		appPort:                 8080
		logLevel:                "debug"
		jsonLogs:                true
		apiLogging:              true
		enableMetrics:           false
		maxBodySize:             "16Mi"
		appMaxConcurrency:       10
		gracefulShutdownSeconds: 30
		appHealthCheckPath:      "/healthz"
		apiTokenSecret:          "dapr-api-token"
		resources: {requests: {cpu: "100m", memory: "64Mi"}, limits: {cpu: 0.5, memory: "256Mi"}}
	}
	expect: output: spec: template: metadata: {
		annotations: {
			"dapr.io/enabled":                   "true"
			"dapr.io/app-id":                    "orders"
			"dapr.io/app-port":                  "8080"
			"dapr.io/app-protocol":              "http"
			"dapr.io/log-level":                 "debug"
			"dapr.io/log-as-json":               "true"
			"dapr.io/enable-api-logging":        "true"
			"dapr.io/enable-metrics":            "false"
			"dapr.io/max-body-size":             "16Mi"
			"dapr.io/app-max-concurrency":       "10"
			"dapr.io/graceful-shutdown-seconds": "30"
			"dapr.io/enable-app-health-check":   "true"
			"dapr.io/app-health-check-path":     "/healthz"
			"dapr.io/api-token-secret":          "dapr-api-token"
			"dapr.io/sidecar-cpu-request":       "100m"
			"dapr.io/sidecar-memory-request":    "64Mi"
			"dapr.io/sidecar-cpu-limit":         "0.5"
			"dapr.io/sidecar-memory-limit":      "256Mi"
		} @exact()
	}
}

"a StatefulSet takes a sidecar too": test.#TraitRender & _sidecar & {
	workload: {apiVersion: "apps/v1", kind: "StatefulSet", metadata: name: "orders"}
	parameter: appPort: 3000
	expect: output: spec: template: metadata: annotations: "dapr.io/app-port": "3000"
}

"refuses an app protocol other than http without the port it is spoken on": test.#TraitRender & _sidecar & _deployment & {
	parameter: appProtocol: "grpc"
	expect: error:          =~"appProtocol grpc says how Dapr reaches the app, so it needs appPort"
}

"refuses a health check path without the port it is checked on": test.#TraitRender & _sidecar & _deployment & {
	parameter: appHealthCheckPath: "/healthz"
	expect: error:                 =~"appHealthCheckPath is checked on the app's port, so it needs appPort"
}

"refuses a port out of range": test.#TraitRender & _sidecar & _deployment & {
	parameter: appPort: 70000
	expect: error:      =~"70000"
}

"refuses an app protocol Dapr doesn't speak": test.#TraitRender & _sidecar & _deployment & {
	parameter: {appPort: 80, appProtocol: "tcp"}
	expect: error: =~"tcp"
}

// #TraitStatus needs a trait that renders outputs, so the status goes through a component carrying the trait.
_carrying: {
	definition: "fixtures/deployment"
	context: {name: "orders", namespace: "shop"}
}

"the status names the app and how it's reached": test.#ComponentStatus & _carrying & {
	traits: [{definition: "../crates/dapr/v1alpha1/definitions/sidecar", parameter: {appPort: 8080, config: "tracing"}}]
	expect: traits: sidecar: {
		healthy: true
		message: "Dapr app orders, reached on port 8080 over http"
		details: {appId: "orders", appPort: "8080", appProtocol: "http", config: "tracing"}
	}
}

"the status of an app that only calls out": test.#ComponentStatus & _carrying & {
	traits: [{definition: "../crates/dapr/v1alpha1/definitions/sidecar", parameter: appId: "worker"}]
	expect: traits: sidecar: {healthy: true, message: "Dapr app worker, calling out only"}
}
