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

"log rules in order, with Datadog's rule types": test.#TraitRender & _instr & {
	parameter: logs: [{source: "java", rules: [
		{type: "exclude", name: "health", pattern: "GET /healthz"},
		{type: "mask", name: "cards", pattern: #"\d{16}"#, replacement: "[card]"},
		{type: "multiLine", name: "stack", pattern: #"\d{4}-\d{2}-\d{2}"#},
		{type: "include", name: "errors", pattern: "ERROR"},
		{type: "excludeTruncated", name: "truncated"},
	]}]
	expect: outputs: instrumentation: spec: config: logs: [{
		containerName: "shop"
		source:        "java"
		log_processing_rules: [
			{type: "exclude_at_match", name: "health", pattern: "GET /healthz", replace_placeholder?: _|_},
			{type: "mask_sequences", name: "cards", pattern: #"\d{16}"#, replace_placeholder: "[card]"},
			{type: "multi_line", name: "stack", pattern: #"\d{4}-\d{2}-\d{2}"#},
			{type: "include_at_match", name: "errors", pattern: "ERROR"},
			{type: "exclude_truncated", name: "truncated", pattern?: _|_},
		]
	}]
}

"multi-line detection, excluded paths and a file's encoding": test.#TraitRender & _instr & {
	parameter: logs: [{type: "file", path: "/var/log/shop/*.log", source: "java", service: "shop", autoMultiLine: true, excludePaths: ["/var/log/shop/debug.log"], encoding: "utf-16-le"}]
	expect: outputs: instrumentation: spec: config: logs: [{
		containerName: "shop"
		type:          "file"
		path:          "/var/log/shop/*.log"
		source:        "java"
		service:       "shop"
		auto_multi_line_detection: true
		exclude_paths: ["/var/log/shop/debug.log"]
		encoding: "utf-16-le"
	}]
}

"refuses a replacement on a rule that isn't mask": test.#TraitRender & _instr & {
	parameter: logs: [{rules: [{type: "exclude", name: "health", pattern: "healthz", replacement: "x"}]}]
	expect: error: =~"replacement is for mask rules"
}

"refuses a mask rule without its replacement": test.#TraitRender & _instr & {
	parameter: logs: [{rules: [{type: "mask", name: "cards", pattern: #"\d{16}"#}]}]
	expect: error: =~"mask rule cards needs a replacement"
}

"refuses a rule without a pattern": test.#TraitRender & _instr & {
	parameter: logs: [{rules: [{type: "include", name: "errors"}]}]
	expect: error: =~"include rule errors needs a pattern"
}

"refuses a pattern on excludeTruncated, which takes none": test.#TraitRender & _instr & {
	parameter: logs: [{rules: [{type: "excludeTruncated", name: "truncated", pattern: "x"}]}]
	expect: error: =~"excludeTruncated takes no pattern"
}

"refuses two rules of one container with the same name": test.#TraitRender & _instr & {
	parameter: logs: [{rules: [{type: "include", name: "a", pattern: "x"}, {type: "exclude", name: "a", pattern: "y"}]}]
	expect: error: =~"rule a is named twice"
}

"refuses an encoding on logs that aren't a file": test.#TraitRender & _instr & {
	parameter: logs: [{source: "java", encoding: "shift-jis"}]
	expect: error: =~"encoding is for type file"
}

"a check's tag cardinality and autodiscovery tags": test.#TraitRender & _instr & {
	parameter: checks: [{integration: "redisdb", instances: [{}], tagCardinality: "orchestrator", ignoreAutodiscoveryTags: true}]
	expect: outputs: instrumentation: spec: config: checks: [{
		integration:             "redisdb"
		containerName:           "shop"
		instances: [{}]
		checkTagCardinality:     "orchestrator"
		ignoreAutodiscoveryTags: true
	}]
}

"an OpenMetrics endpoint by port name, as an openmetrics check after the others": test.#TraitRender & _instr & {
	parameter: {
		checks: [{integration: "redisdb", instances: [{}]}]
		openmetrics: [{port: "metrics", namespace: "shop", metrics: ["http_requests_total", {go_goroutines: "goroutines"}, "process_.*"], excludeMetrics: ["process_virtual_memory_max_bytes"]}]
	}
	expect: outputs: instrumentation: spec: config: checks: [
		{integration: "redisdb"},
		{
			integration:   "openmetrics"
			containerName: "shop"
			instances: [{
				openmetrics_endpoint: "http://%%host%%:%%port_metrics%%/metrics"
				namespace:            "shop"
				metrics: ["http_requests_total", {go_goroutines: "goroutines"}, "process_.*"]
				exclude_metrics: ["process_virtual_memory_max_bytes"]
			}]
		},
	]
}

"an OpenMetrics endpoint by port number and path, on a named container": test.#TraitRender & _instr & {
	parameter: openmetrics: [{container: "exporter", port: 9187, path: "/probe", namespace: "postgres", metrics: ["pg_.*"]}]
	expect: outputs: instrumentation: spec: config: checks: [{
		integration:   "openmetrics"
		containerName: "exporter"
		instances: [{openmetrics_endpoint: "http://%%host%%:9187/probe"}]
	}]
}

"refuses an OpenMetrics endpoint that names no metrics": test.#TraitRender & _instr & {
	parameter: openmetrics: [{port: "metrics", namespace: "shop", metrics: []}]
	expect: error: =~"metrics"
}

"refuses an OpenMetrics endpoint without a namespace": test.#TraitRender & _instr & {
	parameter: openmetrics: [{port: "metrics", metrics: ["up"]}]
	expect: error: =~"namespace"
}

"counts OpenMetrics endpoints among its checks": test.#TraitStatus & _instr & {
	parameter: openmetrics: [{port: "metrics", namespace: "shop", metrics: ["up"]}]
	observed: outputs: instrumentation: status: conditions: [{type: "ChecksReady", status: "True", reason: "Ready", message: "", lastTransitionTime: "2026-12-11T10:00:00Z"}]
	expect: {healthy: true, details: checks: "1"}
}
