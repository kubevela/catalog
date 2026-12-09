import "vela/test"

_metrics: {
	definition: "../crates/vector/v1alpha1/definitions/log-metrics"
	context: {name: "web", appName: "storefront", namespace: "team-web"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "web", spec: template: spec: containers: [{name: "web", image: "nginx:1.29"}]}
}

// The metrics pipeline ConfigMap the agents' gate reads.
_metricsMap: {
	apiVersion: "v1"
	kind:       "ConfigMap"
	metadata: {
		name:      "vector-metrics-storefront-web"
		namespace: "team-web"
		labels: "vector.addons.oam.dev/kind": "pipeline"
	}
}

"counts a component's log lines": test.#TraitRender & _metrics & {
	parameter: metrics: [{name: "log_lines"}]
	expect: outputs: "vector-metrics": _metricsMap & {data: {app: "storefront", component: "web", vrl: "", metrics: "count log_lines -"}}
}

"writes one line per metric, with its field and labels": test.#TraitRender & _metrics & {
	parameter: {
		parse: format: "nginx"
		keepOnly: ".status >= 400"
		metrics: [
			{name: "http_errors", tags: {status: "status", method: "method"}},
			{name: "bytes_sent", type: "sum", field: "size"},
			{name: "queue_depth", type: "gauge", field: "queue.depth"},
			{name: "request_seconds", type: "histogram", field: "duration"},
		]
	}
	expect: outputs: "vector-metrics": data: {
		vrl: """
			. = merge(., object!(parse_nginx_log!(string!(.message), "combined")))
			if !(.status >= 400) { abort }
			"""
		metrics: """
			count http_errors - method=method status=status
			sum bytes_sent size
			gauge queue_depth queue.depth
			histogram request_seconds duration
			"""
	}
}

"refuses no metric": test.#TraitRender & _metrics & {
	parameter: metrics: []
	expect: error: =~"metrics names no metric"
}

"refuses a sum, gauge or histogram with no field": test.#TraitRender & _metrics & {
	parameter: metrics: [{name: "bytes_sent", type: "sum"}]
	expect: error: =~"metric bytes_sent: a sum needs a field"
}

"refuses the same metric twice": test.#TraitRender & _metrics & {
	parameter: metrics: [{name: "hits"}, {name: "hits", type: "sum", field: "n"}]
	expect: error: =~"metrics names hits more than once"
}

"refuses a label the gate sets itself": test.#TraitRender & _metrics & {
	parameter: metrics: [{name: "hits", tags: namespace: "ns"}]
	expect: error: =~"metric hits: the gate sets the label namespace"
}

"refuses a name Prometheus can't take": test.#TraitRender & _metrics & {
	parameter: metrics: [{name: "http-errors"}]
	expect: error: =~"name"
}

"refuses a field that isn't a path": test.#TraitRender & _metrics & {
	parameter: metrics: [{name: "x", type: "sum", field: "size }} {{ evil"}]
	expect: error: =~"field"
}

"says it is configured, and the names Prometheus sees": test.#TraitStatus & _metrics & {
	parameter: metrics: [{name: "http_errors"}, {name: "bytes_sent", type: "sum", field: "size"}]
	observed: outputs: "vector-metrics": _metricsMap
	expect: {healthy: true, message: "Configured: team_web_http_errors, team_web_bytes_sent, on the vector agents' port 9598. The vector agents' gate logs say whether it was accepted."}
}

"counts a stack trace once, joined from a line matching multilineStart": test.#TraitRender & _metrics & {
	parameter: {multilineStart: "^\\S", metrics: [{name: "errors"}]}
	expect: outputs: "vector-metrics": data: multiline: "^\\S"
}
