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

// _app is the Application, with this step first run at _first when given.
_app: {
	_first: *"" | string
	out: {
		apiVersion: "core.oam.dev/v1beta1"
		kind:       "Application"
		metadata: name: "shop"
		spec: components: []
		status: workflow: {
			startTime: "2026-12-03T10:00:00Z"
			mode:      "StepByStep-DAG"
			suspend:   false
			terminated: false
			finished:   false
			if _first != "" {
				steps: [{id: "gate1", name: "gate", type: "datadog/v1alpha1/monitor-gate", phase: "running", firstExecuteTime: _first}]
			}
		}
	}
}

// Datadog's clock in every answer: 10:20:00, twenty minutes after the run started.
_date: Date: ["Wed, 03 Dec 2026 10:20:00 GMT"]

_monitor: {
	_id:    int
	_state: string
	_triggered: *0 | int
	out: {
		id:            _id
		name:          "Shop \(_id)"
		overall_state: _state
		state: groups: "*": {status: _state, last_triggered_ts: _triggered}
	}
}

// _list answers a tag search with the monitors given.
_list: {
	_ms: [...]
	out: {$params: method: "GET", $returns: {statusCode: 200, header: _date, body: json.Marshal(_ms)}}
}

_gate: {
	definition: "datadog/v1alpha1/monitor-gate"
	crds: ["crds/applications.yaml"]
	context: {appName: "shop", namespace: "shop", stepName: "gate"}
}

"wait passes once every tagged monitor is OK, reading by tag with both keys": test.#WorkflowStepExec & _gate & {
	parameter: monitors: tags: ["service:shop", "env:prod"]
	resources: [_site.out, _app.out]
	mocks: "vela/http": "#HTTPDo": (_list & {_ms: [(_monitor & {_id: 1, _state: "OK"}).out, (_monitor & {_id: 2, _state: "OK"}).out]}).out
	expect: {
		phase:   "succeeded"
		message: "2 monitors passing"
		calls: "vela/http": "#HTTPDo": [{$params: {
			method: "GET"
			url:    "https://api.datadoghq.com/api/v1/monitor?monitor_tags=service:shop,env:prod&group_states=all&page=0&page_size=101"
			request: headersFromSecret: [
				{header: "DD-API-KEY", secret: "datadog", key: "api-key"},
				{header: "DD-APPLICATION-KEY", secret: "datadog", key: "app-key"},
			]
		}}]
	}
}

"monitors.ids reads each monitor by id": test.#WorkflowStepExec & _gate & {
	parameter: monitors: ids: [11, 12]
	resources: [_site.out, _app.out]
	mocks: "vela/http": "#HTTPDo": [
		{$params: url: =~"/monitor/11\\?", $returns: {statusCode: 200, header: _date, body: json.Marshal((_monitor & {_id: 11, _state: "OK"}).out)}},
		{$params: url: =~"/monitor/12\\?", $returns: {statusCode: 200, header: _date, body: json.Marshal((_monitor & {_id: 12, _state: "OK"}).out)}},
	]
	expect: {
		phase: "succeeded"
		calls: "vela/http": "#HTTPDo": [
			{$params: url: "https://api.datadoghq.com/api/v1/monitor/11?group_states=all"},
			{$params: url: "https://api.datadoghq.com/api/v1/monitor/12?group_states=all"},
		] @contains()
	}
}

"a monitor id Datadog doesn't know fails, naming it": test.#WorkflowStepExec & _gate & {
	parameter: monitors: ids: [404]
	resources: [_site.out, _app.out]
	mocks: "vela/http": "#HTTPDo": {$returns: {statusCode: 404, header: _date, body: #"{"errors":["Monitor not found"]}"#}}
	expect: {phase: "failed", message: "Monitor 404 not found"}
}

"wait waits while a monitor alerts, naming it": test.#WorkflowStepExec & _gate & {
	parameter: monitors: tags: ["service:shop"]
	resources: [_site.out, (_app & {_first: "2026-12-03T10:15:00Z"}).out]
	mocks: "vela/http": "#HTTPDo": (_list & {_ms: [(_monitor & {_id: 1, _state: "Alert"}).out, (_monitor & {_id: 2, _state: "OK"}).out]}).out
	expect: {phase: "running", message: "Waiting for monitors: Shop 1 (1): Alert"}
}

"wait fails at timeout, counted from when the step first ran": test.#WorkflowStepExec & _gate & {
	parameter: {monitors: tags: ["service:shop"], timeout: "15m"}
	resources: [_site.out, (_app & {_first: "2026-12-03T10:04:59Z"}).out]
	mocks: "vela/http": "#HTTPDo": (_list & {_ms: [(_monitor & {_id: 1, _state: "Alert"}).out]}).out
	expect: {phase: "failed", message: "Timed out after 15m waiting for monitors: Shop 1 (1): Alert"}
}

"check fails at once on a monitor not passing": test.#WorkflowStepExec & _gate & {
	parameter: {monitors: tags: ["service:shop"], mode: "check"}
	resources: [_site.out, _app.out]
	mocks: "vela/http": "#HTTPDo": (_list & {_ms: [(_monitor & {_id: 1, _state: "Warn"}).out]}).out
	expect: {phase: "failed", message: "Monitors not passing: Shop 1 (1): Warn"}
}

"allowWarn lets Warn pass": test.#WorkflowStepExec & _gate & {
	parameter: {monitors: tags: ["service:shop"], mode: "check", allowWarn: true}
	resources: [_site.out, _app.out]
	mocks: "vela/http": "#HTTPDo": (_list & {_ms: [(_monitor & {_id: 1, _state: "Warn"}).out]}).out
	expect: phase: "succeeded"
}

"no data passes by default": test.#WorkflowStepExec & _gate & {
	parameter: {monitors: tags: ["service:shop"], mode: "check"}
	resources: [_site.out, _app.out]
	mocks: "vela/http": "#HTTPDo": (_list & {_ms: [(_monitor & {_id: 1, _state: "No Data"}).out]}).out
	expect: phase: "succeeded"
}

"noData fail fails on no data": test.#WorkflowStepExec & _gate & {
	parameter: {monitors: tags: ["service:shop"], mode: "check", noData: "fail"}
	resources: [_site.out, _app.out]
	mocks: "vela/http": "#HTTPDo": (_list & {_ms: [(_monitor & {_id: 1, _state: "No Data"}).out]}).out
	expect: {phase: "failed", message: "Monitors not passing: Shop 1 (1): No Data"}
}

"noData wait waits for data, even in check mode": test.#WorkflowStepExec & _gate & {
	parameter: {monitors: tags: ["service:shop"], mode: "check", noData: "wait"}
	resources: [_site.out, _app.out]
	mocks: "vela/http": "#HTTPDo": (_list & {_ms: [(_monitor & {_id: 1, _state: "No Data"}).out]}).out
	expect: {phase: "running", message: "Waiting for monitors: Shop 1 (1): No Data"}
}

"Unknown waits": test.#WorkflowStepExec & _gate & {
	parameter: {monitors: tags: ["service:shop"], mode: "check"}
	resources: [_site.out, _app.out]
	mocks: "vela/http": "#HTTPDo": (_list & {_ms: [(_monitor & {_id: 1, _state: "Unknown"}).out]}).out
	expect: {phase: "running", message: "Waiting for monitors: Shop 1 (1): Unknown"}
}

"soak waits until duration has passed since the step first ran": test.#WorkflowStepExec & _gate & {
	parameter: {monitors: tags: ["service:shop"], mode: "soak", duration: "10m"}
	resources: [_site.out, (_app & {_first: "2026-12-03T10:15:00Z"}).out]
	mocks: "vela/http": "#HTTPDo": (_list & {_ms: [(_monitor & {_id: 1, _state: "OK", _triggered: 1796292000}).out]}).out
	expect: {phase: "running", message: "Soaking for 10m: 1 monitors passing so far"}
}

"soak's first run starts the clock": test.#WorkflowStepExec & _gate & {
	parameter: {monitors: tags: ["service:shop"], mode: "soak"}
	resources: [_site.out, _app.out]
	mocks: "vela/http": "#HTTPDo": (_list & {_ms: [(_monitor & {_id: 1, _state: "OK"}).out]}).out
	expect: {phase: "running", message: "Soaking for 10m: 1 monitors passing so far"}
}

"soak passes once duration has passed with every monitor OK": test.#WorkflowStepExec & _gate & {
	parameter: {monitors: tags: ["service:shop"], mode: "soak", duration: "10m"}
	resources: [_site.out, (_app & {_first: "2026-12-03T10:10:00Z"}).out]
	mocks: "vela/http": "#HTTPDo": (_list & {_ms: [(_monitor & {_id: 1, _state: "OK"}).out]}).out
	expect: {phase: "succeeded", message: "1 monitors passing"}
}

"soak fails on a monitor that triggered after the step first ran, though OK again": test.#WorkflowStepExec & _gate & {
	parameter: {monitors: tags: ["service:shop"], mode: "soak"}
	resources: [_site.out, (_app & {_first: "2026-12-03T10:15:00Z"}).out]
	// 10:16:40, after the soak began.
	mocks: "vela/http": "#HTTPDo": (_list & {_ms: [(_monitor & {_id: 1, _state: "OK", _triggered: 1796293000}).out]}).out
	expect: {phase: "failed", message: "Failed the soak: Shop 1 (1) triggered"}
}

"no monitor matching the tags fails, so a typo never passes the gate": test.#WorkflowStepExec & _gate & {
	parameter: monitors: tags: ["service:shpo"]
	resources: [_site.out, _app.out]
	mocks: "vela/http": "#HTTPDo": (_list & {_ms: []}).out
	expect: {phase: "failed", message: "No monitors tagged service:shpo"}
}

"over 100 matching monitors fails": test.#WorkflowStepExec & _gate & {
	parameter: monitors: tags: ["env:prod"]
	resources: [_site.out, _app.out]
	mocks: "vela/http": "#HTTPDo": (_list & {_ms: [for i in [for x in [0, 1, 2, 3, 4, 5, 6, 7, 8, 9] for y in [0, 1, 2, 3, 4, 5, 6, 7, 8, 9] {x*10 + y}, 100] {(_monitor & {_id: i + 1, _state: "OK"}).out}]}).out
	expect: {phase: "failed", message: "Over 100 monitors tagged env:prod: narrow the tags"}
}

"rate limited waits": test.#WorkflowStepExec & _gate & {
	parameter: monitors: tags: ["service:shop"]
	resources: [_site.out, _app.out]
	mocks: "vela/http": "#HTTPDo": {$returns: {statusCode: 429, header: _date & {"X-Ratelimit-Name": ["monitor_list"]}, body: ""}}
	expect: {phase: "running", message: "Rate limited by Datadog (monitor_list), retrying"}
}

"a refused key fails naming the permission": test.#WorkflowStepExec & _gate & {
	parameter: monitors: tags: ["service:shop"]
	resources: [_site.out, _app.out]
	mocks: "vela/http": "#HTTPDo": {$returns: {statusCode: 403, header: _date, body: #"{"errors":["Forbidden"]}"#}}
	expect: {phase: "failed", message: "Datadog refused the key (403): Forbidden. This call needs an application key with monitors_read"}
}

"a Config without an application key fails before calling Datadog": test.#WorkflowStepExec & _gate & {
	parameter: monitors: tags: ["service:shop"]
	resources: [(_site & {_appKey: "false"}).out, _app.out]
	expect: {
		phase:   "failed"
		message: "The datadog Config has no application key, which monitor-gate needs, with monitors_read"
		calls: "vela/http"?: _|_
	}
}

"neither selector is refused": test.#WorkflowStepExec & _gate & {
	resources: [_site.out, _app.out]
	expect: {phase: "failed", message: "Name the monitors to gate on as monitors.ids or monitors.tags, one of the two", calls: "vela/http"?: _|_}
}

"both selectors are refused": test.#WorkflowStepExec & _gate & {
	parameter: monitors: {ids: [1], tags: ["service:shop"]}
	resources: [_site.out, _app.out]
	expect: {phase: "failed", message: "Name the monitors to gate on as monitors.ids or monitors.tags, one of the two", calls: "vela/http"?: _|_}
}

"the flat monitorIDs and monitorTags are refused, naming monitors": test.#WorkflowStepExec & _gate & {
	parameter: monitorTags: ["service:shop"]
	resources: [_site.out, _app.out]
	expect: {phase: "failed", message: "monitorIDs and monitorTags are now monitors.ids and monitors.tags", calls: "vela/http"?: _|_}
}
