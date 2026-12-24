import "vela/test"

_monitor: {
	definition: "datadog-operator/v1alpha1/monitor"
	context: {name: "shop-errors", namespace: "shop"}
}

_query: "sum(last_5m):sum:trace.http.request.errors{service:shop}.as_count() > 10"

"a monitor named after the component, with its query and message": test.#ComponentRender & _monitor & {
	parameter: {query: _query, message: "Shop is failing requests @slack-shop"}
	expect: output: {
		apiVersion: "datadoghq.com/v1alpha1"
		kind:       "DatadogMonitor"
		metadata: name: "shop-errors"
		spec: {
			name:    "shop-errors"
			type:    "metric alert"
			query:   _query
			message: "Shop is failing requests @slack-shop"
		} @exact()
	}
}

"a name, type, tags, priority and the common options, thresholds written as Datadog takes them": test.#ComponentRender & _monitor & {
	parameter: {
		name:    "Shop error rate"
		type:    "query alert"
		query:   _query
		message: "Shop is failing requests"
		tags: ["team:shop", "env:prod"]
		priority: 2
		options: {
			thresholds: {critical: 10, warning: 5.5, criticalRecovery: "8"}
			notifyNoData:     true
			noDataTimeframe:  20
			renotifyInterval: 60
			evaluationDelay:  300
			includeTags:      false
		}
	}
	expect: output: spec: {
		name: "Shop error rate"
		type: "query alert"
		tags: ["team:shop", "env:prod"]
		priority: 2
		options: {
			thresholds: {critical: "10", warning: "5.5", criticalRecovery: "8"} @exact()
			notifyNoData:     true
			noDataTimeframe:  20
			renotifyInterval: 60
			evaluationDelay:  300
			includeTags:      false
		} @exact()
	}
}

"extraOptions carry the options the parameters don't type": test.#ComponentRender & _monitor & {
	parameter: {
		query:   _query
		message: "m"
		options: notifyNoData: true
		extraOptions: {timeoutH: 24, renotifyStatuses: ["alert"]}
	}
	expect: output: spec: {
		options: {notifyNoData: true, timeoutH: 24, renotifyStatuses: ["alert"]} @exact()
	}
}

"refuses a monitor type Datadog doesn't have": test.#ComponentRender & _monitor & {
	parameter: {query: _query, message: "m", type: "metric"}
	expect: error: =~"metric"
}

"refuses a priority outside 1 to 5": test.#ComponentRender & _monitor & {
	parameter: {query: _query, message: "m", priority: 6}
	expect: error: =~"parameter.priority: invalid value 6"
}

"refuses a monitor without its query": test.#ComponentRender & _monitor & {
	parameter: message: "m"
	expect: error:      =~"query"
}

"healthy once synced, an alerting monitor included, its state in details": test.#ComponentStatus & _monitor & {
	parameter: {query: _query, message: "m"}
	observed: output: status: {
		id:           123456
		monitorState: "Alert"
		conditions: [{type: "Created", status: "True"}, {type: "Active", status: "True"}]
		triggeredState: [{monitorGroup: "service:shop", state: "Alert"}]
	}
	expect: {
		healthy: true
		message: "Synced to Datadog: Alert"
		details: {id: "123456", state: "Alert", triggered: "1"}
	}
}

"not healthy while the operator reports an error, saying it": test.#ComponentStatus & _monitor & {
	parameter: {query: _query, message: "m"}
	observed: output: status: conditions: [{type: "Error", status: "True", message: "error creating monitor: 403 Forbidden"}]
	expect: {healthy: false, message: "Error: error creating monitor: 403 Forbidden"}
}

"not healthy after an update fails, though it was created": test.#ComponentStatus & _monitor & {
	parameter: {query: _query, message: "m"}
	observed: output: status: {
		id: 123456
		conditions: [{type: "Created", status: "True"}, {type: "Error", status: "True", message: "error updating monitor: 400"}]
	}
	expect: {healthy: false, message: "Error: error updating monitor: 400", details: id: "123456"}
}

"waiting for the operator names the switch that turns its controller on": test.#ComponentStatus & _monitor & {
	parameter: {query: _query, message: "m"}
	observed: output: status: {}
	expect: {healthy: false, message: "Waiting for the Datadog Operator: its monitor controller is on with the addon's apiResources.monitors"}
}
