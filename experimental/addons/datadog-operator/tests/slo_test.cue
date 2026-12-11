import "vela/test"

_slo: {
	definition: "datadog-operator/v1alpha1/slo"
	context: {name: "shop-availability", namespace: "shop"}
}

"a metric SLO from good and total events, thresholds written as Datadog takes them": test.#ComponentRender & _slo & {
	parameter: {
		query: {
			numerator:   "sum:trace.http.request.hits{service:shop}.as_count() - sum:trace.http.request.errors{service:shop}.as_count()"
			denominator: "sum:trace.http.request.hits{service:shop}.as_count()"
		}
		targetThreshold:  99.9
		warningThreshold: 99.95
		tags: ["team:shop"]
		description: "Requests that don't fail"
	}
	expect: output: {
		apiVersion: "datadoghq.com/v1alpha1"
		kind:       "DatadogSLO"
		metadata: name: "shop-availability"
		spec: {
			name:      "shop-availability"
			type:      "metric"
			timeframe: "30d"
			query: {
				numerator:   "sum:trace.http.request.hits{service:shop}.as_count() - sum:trace.http.request.errors{service:shop}.as_count()"
				denominator: "sum:trace.http.request.hits{service:shop}.as_count()"
			}
			targetThreshold:  "99.9"
			warningThreshold: "99.95"
			tags: ["team:shop"]
			description: "Requests that don't fail"
		} @exact()
	}
}

"a monitor SLO from monitor IDs and groups": test.#ComponentRender & _slo & {
	parameter: {
		name: "Shop uptime"
		type: "monitor"
		monitorIDs: [123, 456]
		groups: ["env:prod"]
		timeframe:       "7d"
		targetThreshold: 99
	}
	expect: output: {
		spec: {
			name:      "Shop uptime"
			type:      "monitor"
			timeframe: "7d"
			monitorIDs: [123, 456]
			groups: ["env:prod"]
			targetThreshold: "99"
		} @exact()
	}
}

"a time slice SLO compares a query with a threshold": test.#ComponentRender & _slo & {
	parameter: {
		type: "time_slice"
		timeSlice: {query: "avg:trace.http.request.duration{service:shop}", comparator: "<=", threshold: 0.5}
		targetThreshold: 99.5
		timeframe:       "90d"
	}
	expect: output: spec: {
		type:      "time_slice"
		timeframe: "90d"
		timeSlice: {query: "avg:trace.http.request.duration{service:shop}", comparator: "<=", threshold: "0.5"}
		targetThreshold: "99.5"
		query?:          _|_
		monitorIDs?:     _|_
	}
}

"refuses a metric SLO without its query": test.#ComponentRender & _slo & {
	parameter: targetThreshold: 99
	expect: error:              =~"query"
}

"refuses a monitor SLO without monitors": test.#ComponentRender & _slo & {
	parameter: {type: "monitor", targetThreshold: 99}
	expect: error: =~"monitorIDs"
}

"refuses a timeframe Datadog has no window for": test.#ComponentRender & _slo & {
	parameter: {query: {numerator: "a", denominator: "b"}, targetThreshold: 99, timeframe: "14d"}
	expect: error: =~"14d"
}

"refuses a target of 100 or more": test.#ComponentRender & _slo & {
	parameter: {query: {numerator: "a", denominator: "b"}, targetThreshold: 100}
	expect: error: =~"parameter.targetThreshold: invalid value 100"
}

"healthy once synced, its ID in details": test.#ComponentStatus & _slo & {
	parameter: {query: {numerator: "a", denominator: "b"}, targetThreshold: 99}
	observed: output: status: {id: "abc123", syncStatus: "OK", conditions: [{type: "Created", status: "True", reason: "x", message: "", lastTransitionTime: "2026-12-02T10:00:00Z"}]}
	expect: {healthy: true, message: "Synced to Datadog as abc123", details: id: "abc123"}
}

"not healthy when the sync fails, with the operator's error": test.#ComponentStatus & _slo & {
	parameter: {query: {numerator: "a", denominator: "b"}, targetThreshold: 99}
	observed: output: status: {syncStatus: "error creating SLO", conditions: [{type: "Error", status: "True", reason: "CreatingSLO", message: "400 Bad Request", lastTransitionTime: "2026-12-02T10:00:00Z"}]}
	expect: {healthy: false, message: "error creating SLO: 400 Bad Request"}
}

"waiting for the operator names the switch that turns its controller on": test.#ComponentStatus & _slo & {
	parameter: {query: {numerator: "a", denominator: "b"}, targetThreshold: 99}
	observed: output: status: {}
	expect: {healthy: false, message: "Waiting for the Datadog Operator: its SLO controller is on with the addon's apiResources.slos"}
}
