import "vela/test"

_instr: {
	definition: "datadog-operator/v1alpha1/instrumentation"
	context: {name: "shop", namespace: "shop"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "shop"}
}

"APM for the component's workload, with tracer versions and settings": test.#TraitRender & _instr & {
	parameter: apm: {
		tracers: {java: "1", python: "3.12.0"}
		env: [{name: "DD_TRACE_SAMPLE_RATE", value: "0.5"}]
	}
	expect: outputs: instrumentation: {
		apiVersion: "datadoghq.com/v1alpha1"
		kind:       "DatadogInstrumentation"
		metadata: name: "shop"
		spec: {
			targetRef: {apiVersion: "apps/v1", kind: "Deployment", name: "shop"}
			config: {
				apm: {
					enabled: true
					ddTraceVersions: {java: "1", python: "3.12.0"}
					ddTraceConfigs: [{name: "DD_TRACE_SAMPLE_RATE", value: "0.5"}]
				} @exact()
			} @exact()
		} @exact()
	}
}

"an integration check on a container, its instances as written": test.#TraitRender & _instr & {
	parameter: checks: [{integration: "redisdb", container: "cache", instances: [{host: "%%host%%", port: 6379}]}]
	expect: outputs: instrumentation: spec: config: {
		checks: [{integration: "redisdb", containerName: "cache", instances: [{host: "%%host%%", port: 6379}]}]
		apm?: _|_
	}
}

"a check on the component's own container when none is named": test.#TraitRender & _instr & {
	parameter: checks: [{integration: "nginx", instances: [{nginx_status_url: "http://%%host%%:81/nginx_status/"}]}]
	expect: outputs: instrumentation: spec: config: checks: [{integration: "nginx", containerName: "shop"}]
}

"log collection per container, with its source and service": test.#TraitRender & _instr & {
	parameter: logs: [{source: "java", service: "shop"}, {container: "proxy", source: "nginx", tags: ["role:proxy"]}]
	expect: outputs: instrumentation: spec: config: logs: [
		{containerName: "shop", source: "java", service: "shop"},
		{containerName: "proxy", source: "nginx", tags: ["role:proxy"]},
	]
}

"APM can be switched off for the workload": test.#TraitRender & _instr & {
	parameter: apm: enabled: false
	expect: outputs: instrumentation: spec: config: {
		apm: {enabled: false} @exact()
	}
}

"refuses a tracer for a language Datadog doesn't inject": test.#TraitRender & _instr & {
	parameter: apm: tracers: golang: "1"
	expect: error: =~"golang"
}

"refuses a check without its integration": test.#TraitRender & _instr & {
	parameter: checks: [{instances: [{}]}]
	expect: error: =~"integration"
}

"healthy once the agent has its checks": test.#TraitStatus & _instr & {
	parameter: checks: [{integration: "redisdb", instances: [{}]}]
	observed: outputs: instrumentation: status: conditions: [{type: "ChecksReady", status: "True", reason: "Ready", message: "", lastTransitionTime: "2026-12-02T10:00:00Z"}]
	expect: {healthy: true, message: "Checks ready", details: checks: "1"}
}

"not healthy while its checks aren't ready, saying why": test.#TraitStatus & _instr & {
	parameter: checks: [{integration: "redisdb", instances: [{}]}]
	observed: outputs: instrumentation: status: conditions: [{type: "ChecksReady", status: "False", reason: "Invalid", message: "unknown integration redisdbx", lastTransitionTime: "2026-12-02T10:00:00Z"}]
	expect: {healthy: false, message: "ChecksReady: unknown integration redisdbx"}
}

"healthy with no checks to wait for": test.#TraitStatus & _instr & {
	parameter: apm: tracers: java: "1"
	observed: outputs: instrumentation: status: {}
	expect: {healthy: true, message: "Applied", details: checks: "0"}
}
