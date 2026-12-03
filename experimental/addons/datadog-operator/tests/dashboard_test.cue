import (
	"encoding/json"
	"vela/test"
)

_dashboard: {
	definition: "datadog-operator/v1alpha1/dashboard"
	context: {name: "shop-overview", namespace: "shop"}
}

// Parameters reach the template with their keys sorted, so the JSON holds them sorted.
_widgets: [{
	definition: {
		requests: [{display_type: "bars", q: "sum:trace.http.request.hits{service:shop}.as_count()"}]
		title: "Requests"
		type:  "timeseries"
	}
}]

"a dashboard of widgets, written as the JSON the CRD takes": test.#ComponentRender & _dashboard & {
	parameter: {
		title:   "Shop overview"
		widgets: _widgets
		templateVariables: [{name: "env", prefix: "env", defaults: ["prod"]}]
		tags: ["team:shop"]
		notifyList: ["ops@example.com"]
		description: "Shop at a glance"
	}
	expect: output: {
		apiVersion: "datadoghq.com/v1alpha1"
		kind:       "DatadogDashboard"
		metadata: name: "shop-overview"
		spec: {
			title:      "Shop overview"
			layoutType: "ordered"
			widgets:    json.Marshal(_widgets)
			templateVariables: [{name: "env", prefix: "env", defaults: ["prod"]}]
			tags: ["team:shop"]
			notifyList: ["ops@example.com"]
			description: "Shop at a glance"
		} @exact()
	}
}

"a free layout and no widgets yet": test.#ComponentRender & _dashboard & {
	parameter: {title: "Shop", layoutType: "free"}
	expect: output: {
		spec: {title: "Shop", layoutType: "free"} @exact()
	}
}

"an ordered layout can fix its reflow": test.#ComponentRender & _dashboard & {
	parameter: {title: "Shop", reflowType: "fixed"}
	expect: output: spec: reflowType: "fixed"
}

"refuses a layout Datadog doesn't have": test.#ComponentRender & _dashboard & {
	parameter: {title: "Shop", layoutType: "grid"}
	expect: error: =~"grid"
}

"refuses a dashboard without a title": test.#ComponentRender & _dashboard & {
	parameter: layoutType: "free"
	expect: error:         =~"title"
}

"healthy once synced, its ID in details": test.#ComponentStatus & _dashboard & {
	parameter: title: "Shop"
	observed: output: status: {id: "abc-def-ghi", syncStatus: "OK"}
	expect: {healthy: true, message: "Synced to Datadog as abc-def-ghi", details: id: "abc-def-ghi"}
}

"not healthy when the sync fails": test.#ComponentStatus & _dashboard & {
	parameter: title: "Shop"
	observed: output: status: {syncStatus: "error validating dashboard", conditions: [{type: "Error", status: "True", reason: "x", message: "widgets: invalid JSON", lastTransitionTime: "2026-12-02T10:00:00Z"}]}
	expect: {healthy: false, message: "error validating dashboard: widgets: invalid JSON"}
}

"waiting for the operator names the switch that turns its controller on": test.#ComponentStatus & _dashboard & {
	parameter: title: "Shop"
	expect: {healthy: false, message: "Waiting for the Datadog Operator: its dashboard controller is on with the addon's apiResources.dashboards"}
}
