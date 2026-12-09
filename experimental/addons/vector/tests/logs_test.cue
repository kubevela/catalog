import "vela/test"

_logs: {
	definition: "../crates/vector/v1alpha1/definitions/logs"
	context: {name: "web", appName: "storefront", namespace: "team-web"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "web", spec: template: spec: containers: [{name: "web", image: "nginx:1.29"}]}
}

// The pipeline ConfigMap the agents' gate reads.
_pipeline: {
	apiVersion: "v1"
	kind:       "ConfigMap"
	metadata: {
		name:      "vector-logs-storefront-web"
		namespace: "team-web"
		labels: "vector.addons.oam.dev/kind": "pipeline"
	}
}

"sends a component's logs to a platform sink, as they are": test.#TraitRender & _logs & {
	parameter: sinks: ["platform-loki"]
	expect: {
		outputs: "vector-logs": _pipeline & {data: {app: "storefront", component: "web", sinks: "platform-loki", vrl: ""}}
	}
}

"parses, keeps only what matches, and transforms, in that order": test.#TraitRender & _logs & {
	parameter: {
		parse: format: "json"
		keepOnly:  ".status >= 400"
		transform: "del(.card_number)"
		sinks: ["platform-loki", "archive"]
	}
	expect: outputs: "vector-logs": data: {
		sinks: "platform-loki\narchive"
		vrl: """
			. = merge(., object!(parse_json!(string!(.message))))
			if !(.status >= 400) { abort }
			del(.card_number)
			"""
	}
}

"parses each format Vector knows by name": test.#TraitRender & _logs & {
	parameter: {parse: format: "nginx", sinks: ["platform-loki"]}
	expect: outputs: "vector-logs": data: vrl: ". = merge(., object!(parse_nginx_log!(string!(.message), \"combined\")))"
}

"refuses no sink": test.#TraitRender & _logs & {
	parameter: sinks: []
	expect: error: =~"sinks names no platform sink"
}

"refuses a sink name that is not a name": test.#TraitRender & _logs & {
	parameter: sinks: ["Platform Loki"]
	expect: error: =~"sinks"
}

"says it is configured, and where to look when nothing arrives": test.#TraitStatus & _logs & {
	parameter: sinks: ["platform-loki"]
	observed: outputs: "vector-logs": _pipeline
	expect: {healthy: true, message: "Configured: to platform-loki. The vector agents' gate logs say whether it was accepted."}
}

"joins a stack trace into one event, from a line matching multilineStart": test.#TraitRender & _logs & {
	parameter: {multilineStart: "^\\d{4}-\\d{2}-\\d{2}", sinks: ["platform-loki"]}
	expect: outputs: "vector-logs": data: multiline: "^\\d{4}-\\d{2}-\\d{2}"
}

"writes no multiline key when lines stand alone": test.#TraitRender & _logs & {
	parameter: sinks: ["platform-loki"]
	expect: outputs: "vector-logs": data: multiline?: _|_
}

"refuses a multilineStart with a quote, which would end the gate's regex": test.#TraitRender & _logs & {
	parameter: {multilineStart: "^a'b", sinks: ["platform-loki"]}
	expect: error: =~"multilineStart"
}

"samples a noisy component's events, keeping errors whole": test.#TraitRender & _logs & {
	parameter: {
		parse: format: "json"
		sample: {rate: 10, keep: ".level == \"error\""}
		sinks: ["platform-loki"]
	}
	expect: outputs: "vector-logs": _pipeline & {data: {sample: "10", samplekeep: ".level == \"error\""}}
}

"samples with nothing kept whole": test.#TraitRender & _logs & {
	parameter: {sample: rate: 5, sinks: ["platform-loki"]}
	expect: outputs: "vector-logs": data: {sample: "5", samplekeep?: _|_}
}

"writes no sample keys unless asked": test.#TraitRender & _logs & {
	parameter: sinks: ["platform-loki"]
	expect: outputs: "vector-logs": data: {sample?: _|_, samplekeep?: _|_}
}

"refuses a sample rate below 2, which keeps everything": test.#TraitRender & _logs & {
	parameter: {sample: rate: 1, sinks: ["platform-loki"]}
	expect: error: =~"sample.rate"
}
