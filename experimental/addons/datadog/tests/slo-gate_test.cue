import (
	"encoding/json"
	"vela/test"
)

_site: {
	_appKey: *"true" | string
	out: {
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: name: "datadog-site"
		data: {site: "datadoghq.com", hasAppKey: _appKey}
	}
}

// _slo is one search hit with its 7d and 30d status.
_slo: {
	_id:    string
	_state: string
	_budget: *50.5 | number
	out: data: {
		id:   _id
		type: "slo"
		attributes: {
			name:     "Shop \(_id)"
			slo_type: "metric"
			status: {sli: 99.95, error_budget_remaining: _budget, state: _state}
			overall_status: [
				{timeframe: "7d", state: "ok", error_budget_remaining: 90.0, status: 99.99},
				{timeframe: "30d", state: _state, error_budget_remaining: _budget, status: 99.95},
			]
		}
	}
}

_search: {
	_hits: [...]
	out: {$returns: {statusCode: 200, header: Date: ["Wed, 03 Dec 2026 10:20:00 GMT"], body: json.Marshal({data: {type: "search_slo", attributes: slos: _hits}})}}
}

_gate: {
	definition: "datadog/v1alpha1/slo-gate"
	context: {appName: "shop", namespace: "shop"}
}

"passes with every SLO ok over 30d, and reports each": test.#WorkflowStepExec & _gate & {
	parameter: query: "service:shop env:prod"
	resources: [_site.out]
	mocks: "vela/http": "#HTTPDo": (_search & {_hits: [(_slo & {_id: "a1", _state: "ok"}).out, (_slo & {_id: "b2", _state: "warning", _budget: 12.0}).out]}).out
	expect: {
		phase:   "succeeded"
		message: "SLOs over 30d: Shop a1 (a1): ok, 50.5% error budget left; Shop b2 (b2): warning, 12.0% error budget left"
		calls: "vela/http": "#HTTPDo": [{$params: {
			method: "GET"
			url:    "https://api.datadoghq.com/api/v1/slo/search?query=service:shop%20env:prod&page%5Bsize%5D=101"
			request: headersFromSecret: [{header: "DD-API-KEY"}, {header: "DD-APPLICATION-KEY", key: "app-key"}]
		}}]
	}
}

"a breached SLO fails, naming it": test.#WorkflowStepExec & _gate & {
	parameter: query: "service:shop"
	resources: [_site.out]
	mocks: "vela/http": "#HTTPDo": (_search & {_hits: [(_slo & {_id: "a1", _state: "breached", _budget: -3.5}).out]}).out
	expect: {phase: "failed", message: "SLOs failing over 30d: Shop a1 (a1): breached, -3.5% error budget left"}
}

"the timeframe picks which status is read": test.#WorkflowStepExec & _gate & {
	parameter: {query: "service:shop", timeframe: "7d"}
	resources: [_site.out]
	mocks: "vela/http": "#HTTPDo": (_search & {_hits: [(_slo & {_id: "a1", _state: "breached"}).out]}).out
	expect: {phase: "succeeded", message: "SLOs over 7d: Shop a1 (a1): ok, 90.0% error budget left"}
}

"less error budget than minErrorBudget fails": test.#WorkflowStepExec & _gate & {
	parameter: {query: "service:shop", minErrorBudget: 20}
	resources: [_site.out]
	mocks: "vela/http": "#HTTPDo": (_search & {_hits: [(_slo & {_id: "a1", _state: "warning", _budget: 12.0}).out]}).out
	expect: {phase: "failed", message: "SLOs failing over 30d: Shop a1 (a1): warning, 12.0% error budget left"}
}

"enough error budget passes minErrorBudget": test.#WorkflowStepExec & _gate & {
	parameter: {query: "service:shop", minErrorBudget: 20}
	resources: [_site.out]
	mocks: "vela/http": "#HTTPDo": (_search & {_hits: [(_slo & {_id: "a1", _state: "ok"}).out]}).out
	expect: phase: "succeeded"
}

"no data passes by default": test.#WorkflowStepExec & _gate & {
	parameter: query: "service:shop"
	resources: [_site.out]
	mocks: "vela/http": "#HTTPDo": (_search & {_hits: [(_slo & {_id: "a1", _state: "no_data"}).out]}).out
	expect: phase: "succeeded"
}

"noData fail fails on no data": test.#WorkflowStepExec & _gate & {
	parameter: {query: "service:shop", noData: "fail"}
	resources: [_site.out]
	mocks: "vela/http": "#HTTPDo": (_search & {_hits: [(_slo & {_id: "a1", _state: "no_data"}).out]}).out
	expect: {phase: "failed", message: =~"^SLOs failing over 30d: Shop a1 \\(a1\\): no_data"}
}

"a timeframe the SLO has no status for reads as no data": test.#WorkflowStepExec & _gate & {
	parameter: {query: "service:shop", timeframe: "90d", noData: "fail"}
	resources: [_site.out]
	mocks: "vela/http": "#HTTPDo": (_search & {_hits: [(_slo & {_id: "a1", _state: "ok"}).out]}).out
	expect: {phase: "failed", message: "SLOs failing over 90d: Shop a1 (a1): no_data"}
}

"no SLO matching fails": test.#WorkflowStepExec & _gate & {
	parameter: query: "service:shpo"
	resources: [_site.out]
	mocks: "vela/http": "#HTTPDo": (_search & {_hits: []}).out
	expect: {phase: "failed", message: "No SLOs match service:shpo"}
}

"a refused key fails naming the permission": test.#WorkflowStepExec & _gate & {
	parameter: query: "service:shop"
	resources: [_site.out]
	mocks: "vela/http": "#HTTPDo": {$returns: {statusCode: 403, body: #"{"errors":["Forbidden"]}"#}}
	expect: {phase: "failed", message: "Datadog refused the key (403): Forbidden. This call needs an application key with slos_read"}
}

"a server error waits": test.#WorkflowStepExec & _gate & {
	parameter: query: "service:shop"
	resources: [_site.out]
	mocks: "vela/http": "#HTTPDo": {$returns: {statusCode: 502, body: ""}}
	expect: {phase: "running", message: "Datadog answered 502, retrying"}
}

"a Config without an application key fails before calling Datadog": test.#WorkflowStepExec & _gate & {
	parameter: query: "service:shop"
	resources: [(_site & {_appKey: "false"}).out]
	expect: {phase: "failed", message: "The datadog Config has no application key, which slo-gate needs, with slos_read", calls: "vela/http"?: _|_}
}

"a query with characters a URL would need escaped is refused": test.#WorkflowStepExec & _gate & {
	parameter: query: "service:shop&x=1"
	resources: [_site.out]
	expect: {phase: "failed", calls: "vela/http"?: _|_}
}
