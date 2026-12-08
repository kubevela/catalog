import "vela/test"

_conf: {
	definition: "../crates/dapr/v1alpha1/definitions/configuration"
	context: {name: "tracing", namespace: "shop"}
}

"Dapr's defaults, with metrics on": test.#ComponentRender & _conf & {
	parameter: {}
	expect: output: {
		apiVersion: "dapr.io/v1alpha1"
		kind:       "Configuration"
		metadata: name: "tracing"
		spec: {metrics: enabled: true} @exact()
	}
}

"tracing to an OpenTelemetry collector": test.#ComponentRender & _conf & {
	parameter: tracing: {endpoint: "otel-collector.monitoring.svc:4317", samplingRate: "0.1"}
	expect: output: spec: {
		tracing: {
			samplingRate: "0.1"
			otel: {endpointAddress: "otel-collector.monitoring.svc:4317", isSecure: false, protocol: "grpc"} @exact()
		} @exact()
	}
}

"tracing to Zipkin": test.#ComponentRender & _conf & {
	parameter: tracing: {collector: "zipkin", endpoint: "http://zipkin.monitoring.svc:9411/api/v2/spans"}
	expect: output: spec: {
		tracing: {samplingRate: "1", zipkin: endpointAddress: "http://zipkin.monitoring.svc:9411/api/v2/spans"} @exact()
	}
}

"refuses an otel endpoint with a scheme": test.#ComponentRender & _conf & {
	parameter: tracing: endpoint: "http://otel:4317"
	expect: error: =~"no scheme"
}

"refuses a sampling rate above one": test.#ComponentRender & _conf & {
	parameter: tracing: {endpoint: "otel:4317", samplingRate: "2"}
	expect: error: =~"\"2\""
}

"features and access control, a policy's namespace the component's": test.#ComponentRender & _conf & {
	parameter: {
		features: SchedulerReminders: true
		accessControl: {
			defaultAction: "deny"
			policies: [{appId: "frontend", operations: [{name: "/orders/*", httpVerb: ["GET", "POST"], action: "allow"}]}]
		}
	}
	expect: output: spec: {
		features: [{name: "SchedulerReminders", enabled: true}]
		accessControl: {
			defaultAction: "deny"
			trustDomain:   "public"
			policies: [{
				appId:         "frontend"
				defaultAction: "allow"
				trustDomain:   "public"
				namespace:     "shop"
				operations: [{name: "/orders/*", httpVerb: ["GET", "POST"], action: "allow"}]
			}]
		}
	}
}

"the status says where traces go and the access default": test.#ComponentStatus & _conf & {
	parameter: {tracing: endpoint: "otel:4317", accessControl: defaultAction: "deny"}
	expect: {
		healthy: true
		message: "tracing to otel:4317 at 1; access deny by default, 0 app policies. Sidecars read it when they start"
		details: {samplingRate: "1", defaultAction: "deny"}
	}
}

"middleware in the sidecar's pipelines, by the Component's name and type": test.#ComponentRender & _conf & {
	parameter: {
		httpPipeline: [{name: "ratelimit", type: "middleware.http.ratelimit"}]
		appHttpPipeline: [{name: "bearer", type: "middleware.http.bearer"}]
	}
	expect: output: spec: {
		httpPipeline: handlers: [{name: "ratelimit", type: "middleware.http.ratelimit"}]
		appHttpPipeline: handlers: [{name: "bearer", type: "middleware.http.bearer"}]
	}
}

"refuses a pipeline handler that isn't HTTP middleware": test.#ComponentRender & _conf & {
	parameter: httpPipeline: [{name: "statestore", type: "state.redis"}]
	expect: error: =~"state\\.redis"
}
