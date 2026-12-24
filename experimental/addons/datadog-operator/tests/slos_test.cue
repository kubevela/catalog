import "vela/test"

_slos: {
	definition: "datadog-operator/v1alpha1/slos"
	context: {name: "shop", namespace: "shop"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "shop"}
}

"availability is a metric SLO of the service's requests without an error": test.#TraitRender & _slos & {
	parameter: {env: "prod", availability: target: 99.9}
	expect: outputs: {
		"slo-availability": {
			apiVersion: "datadoghq.com/v1alpha1"
			kind:       "DatadogSLO"
			metadata: name: "shop-availability"
			spec: {
				name:      "shop-availability"
				type:      "metric"
				timeframe: "30d"
				query: {
					numerator:   "sum:trace.http.request.hits{service:shop,env:prod}.as_count() - sum:trace.http.request.errors{service:shop,env:prod}.as_count()"
					denominator: "sum:trace.http.request.hits{service:shop,env:prod}.as_count()"
				} @exact()
				targetThreshold: "99.9"
				tags: ["service:shop", "env:prod"]
				description: "Requests to shop in prod that succeed, from APM's http.request spans"
			} @exact()
		}
		"slo-latency"?: _|_
	}
}

"latency is a time-slice SLO of the p99 under the threshold, in seconds": test.#TraitRender & _slos & {
	parameter: {env: "prod", latency: {threshold: 0.5, target: 99}}
	expect: outputs: {
		"slo-latency": {
			metadata: name: "shop-latency"
			spec: {
				name:      "shop-latency"
				type:      "time_slice"
				timeframe: "30d"
				timeSlice: {query: "p99:trace.http.request{service:shop,env:prod}", comparator: "<", threshold: "0.5"} @exact()
				targetThreshold: "99"
				tags: ["service:shop", "env:prod"]
				description: "Minutes in which p99 latency of shop's http.request in prod is under 0.5s"
			} @exact()
		}
		"slo-availability"?: _|_
	}
}

"both, with warnings, timeframes, a p95, the service, operation and tags": test.#TraitRender & _slos & {
	parameter: {
		env:       "staging"
		service:   "storefront"
		operation: "servlet.request"
		tags: ["team:shop"]
		availability: {target: 99.5, warning: 99.8, timeframe: "7d"}
		latency: {percentile: "p95", threshold: 1, target: 95, warning: 97.5, timeframe: "90d"}
	}
	expect: outputs: {
		"slo-availability": spec: {
			timeframe:        "7d"
			targetThreshold:  "99.5"
			warningThreshold: "99.8"
			query: denominator: "sum:trace.servlet.request.hits{service:storefront,env:staging}.as_count()"
			tags: ["service:storefront", "env:staging", "team:shop"]
		}
		"slo-latency": spec: {
			timeframe:        "90d"
			targetThreshold:  "95"
			warningThreshold: "97.5"
			timeSlice: query: "p95:trace.servlet.request{service:storefront,env:staging}"
		}
	}
}

"refuses a trait with neither SLO": test.#TraitRender & _slos & {
	parameter: env: "prod"
	expect: error:  =~"no SLOs: set availability, latency or both"
}

"refuses a warning at or below the target": test.#TraitRender & _slos & {
	parameter: {env: "prod", availability: {target: 99.9, warning: 99.5}}
	expect: error: =~"availability.warning 99.5 must be above its target 99.9"
}

"refuses a target of 100": test.#TraitRender & _slos & {
	parameter: {env: "prod", availability: target: 100}
	expect: error: =~"invalid value 100"
}

"refuses a timeframe Datadog doesn't have": test.#TraitRender & _slos & {
	parameter: {env: "prod", latency: {threshold: 1, target: 99, timeframe: "14d"}}
	expect: error: =~"14d"
}

"applies to Deployments, StatefulSets and DaemonSets": test.#CrateRender & {
	crate: "../crates/datadog-operator"
	expect: definitions: TraitDefinition: "datadog-operator-v1alpha1-slos": spec: appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "daemonsets.apps"]
}

"healthy once each SLO is synced, its id in details": test.#TraitStatus & _slos & {
	parameter: {env: "prod", availability: target: 99.9, latency: {threshold: 0.5, target: 99}}
	observed: outputs: {
		"slo-availability": status: {id: "abc123", syncStatus: "OK"}
		"slo-latency": status: {id: "def456", syncStatus: "OK"}
	}
	expect: {
		healthy: true
		message: "2 SLOs synced to Datadog"
		details: {"shop-availability": "abc123", "shop-latency": "def456"} @exact()
	}
}

"not healthy while an SLO reports an error, naming it": test.#TraitStatus & _slos & {
	parameter: {env: "prod", availability: target: 99.9}
	observed: outputs: "slo-availability": status: {syncStatus: "Error", conditions: [{type: "Error", status: "True", message: "403 Forbidden"}]}
	expect: {healthy: false, message: "shop-availability: 403 Forbidden", details: "shop-availability": "Error"}
}

"waiting for the operator names the switch that turns its controller on": test.#TraitStatus & _slos & {
	parameter: {env: "prod", availability: target: 99.9}
	observed: outputs: "slo-availability": status: {}
	expect: {
		healthy: false
		message: "Waiting for the Datadog Operator: 0 of 1 SLO synced; its SLO controller is on with the addon's apiResources.slos"
		details: "shop-availability": "Pending"
	}
}
