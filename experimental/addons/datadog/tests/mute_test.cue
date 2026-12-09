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
		data: {site: "datadoghq.eu", hasAppKey: _appKey}
	}
}
_app: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	metadata: name: "shop"
	spec: components: []
	status: workflow: {startTime: "2026-12-03T10:00:00Z", mode: "StepByStep-DAG", suspend: false, terminated: false, finished: false}
}
_clock: {$params: method: "GET", $returns: {statusCode: 200, header: Date: ["Wed, 03 Dec 2026 10:20:00 GMT"], body: #"{"data":[]}"#}}
_created: {$params: method: "POST", $returns: {statusCode: 200, body: #"{"data":{"id":"00000000-0000-1234-0000-000000000000","type":"downtime"}}"#}}

_mute: {
	definition: "datadog/v1alpha1/mute"
	crds: ["crds/applications.yaml"]
	context: {appName: "shop", namespace: "shop"}
}

"makes a downtime ending duration after Datadog's now, marked with the Application and run": test.#WorkflowStepExec & _mute & {
	parameter: {scope: "env:prod AND service:shop", monitors: tags: ["service:shop"], duration: "45m", message: "Deploying shop."}
	resources: [_site.out, _app]
	mocks: "vela/http": "#HTTPDo": [_clock, _created]
	expect: {
		phase:   "succeeded"
		message: "Muted env:prod AND service:shop until 2026-12-03T11:05:00Z with downtime 00000000-0000-1234-0000-000000000000"
		calls: "vela/http": "#HTTPDo": [
			{$params: {
				method: "GET"
				url:    "https://api.datadoghq.eu/api/v2/downtime?current_only=true&page%5Blimit%5D=1"
				request: headersFromSecret: [{header: "DD-API-KEY", key: "api-key"}, {header: "DD-APPLICATION-KEY", key: "app-key"}]
			}},
			{$params: {
				method: "POST"
				url:    "https://api.datadoghq.eu/api/v2/downtime"
				request: body: json.Marshal({data: {
					type: "downtime"
					attributes: {
						scope: "env:prod AND service:shop"
						monitor_identifier: monitor_tags: ["service:shop"]
						schedule: end: "2026-12-03T11:05:00Z"
						message:                          "Deploying shop. [kubevela shop/shop run 2026-12-03T10:00:00Z]"
						mute_first_recovery_notification: true
					}
				}})
			}},
		]
	}
}

"monitors.id mutes one monitor, and the default duration is 30m": test.#WorkflowStepExec & _mute & {
	parameter: {scope: "*", monitors: id: 42, muteFirstRecovery: false}
	resources: [_site.out, _app]
	mocks: "vela/http": "#HTTPDo": [_clock, _created]
	expect: calls: "vela/http": "#HTTPDo": [_, {$params: request: body: json.Marshal({data: {
		type: "downtime"
		attributes: {
			scope: "*"
			monitor_identifier: monitor_id: 42
			schedule: end: "2026-12-03T10:50:00Z"
			message:                          "[kubevela shop/shop run 2026-12-03T10:00:00Z]"
			mute_first_recovery_notification: false
		}
	}})}]
}

"monitors.id as text, as VelaUX's form writes it, goes to Datadog as a number": test.#WorkflowStepExec & _mute & {
	parameter: {scope: "*", monitors: id: "42"}
	resources: [_site.out, _app]
	mocks: "vela/http": "#HTTPDo": [_clock, _created]
	expect: calls: "vela/http": "#HTTPDo": [_, {$params: request: body: json.Marshal({data: {
		type: "downtime"
		attributes: {
			scope: "*"
			monitor_identifier: monitor_id: 42
			schedule: end: "2026-12-03T10:50:00Z"
			message:                          "[kubevela shop/shop run 2026-12-03T10:00:00Z]"
			mute_first_recovery_notification: true
		}
	}})}]
}

"over 4h is refused before calling Datadog": test.#WorkflowStepExec & _mute & {
	parameter: {scope: "*", monitors: id: 42, duration: "4h1m"}
	resources: [_site.out, _app]
	expect: {
		phase:   "failed"
		message: "A downtime from mute lasts at most 4h; for longer, use a downtime Datadog keeps on its own"
		calls: "vela/http"?: _|_
	}
}

"exactly 4h is allowed": test.#WorkflowStepExec & _mute & {
	parameter: {scope: "*", monitors: id: 42, duration: "4h"}
	resources: [_site.out, _app]
	mocks: "vela/http": "#HTTPDo": [_clock, _created]
	expect: phase: "succeeded"
}

"neither monitor selector is refused": test.#WorkflowStepExec & _mute & {
	parameter: scope: "*"
	resources: [_site.out, _app]
	expect: {phase: "failed", message: "Name the monitors to mute as monitors.id or monitors.tags, one of the two", calls: "vela/http"?: _|_}
}

"both monitor selectors are refused": test.#WorkflowStepExec & _mute & {
	parameter: {scope: "*", monitors: {id: 1, tags: ["service:shop"]}}
	resources: [_site.out, _app]
	expect: {phase: "failed", message: "Name the monitors to mute as monitors.id or monitors.tags, one of the two", calls: "vela/http"?: _|_}
}

"a refused key fails naming the permission, and nothing is posted": test.#WorkflowStepExec & _mute & {
	parameter: {scope: "*", monitors: id: 42}
	resources: [_site.out, _app]
	mocks: "vela/http": "#HTTPDo": {$params: method: "GET", $returns: {statusCode: 403, body: #"{"errors":["Forbidden"]}"#}}
	expect: {
		phase:   "failed"
		message: "Datadog refused the key (403): Forbidden. This call needs an application key with monitors_downtime"
		calls: "vela/http": "#HTTPDo": [{$params: method: "GET"}]
	}
}

"a bad downtime fails with Datadog's message": test.#WorkflowStepExec & _mute & {
	parameter: {scope: "env:prod AND", monitors: id: 42}
	resources: [_site.out, _app]
	mocks: "vela/http": "#HTTPDo": [_clock, {$params: method: "POST", $returns: {statusCode: 400, body: #"{"errors":[{"title":"Invalid scope"}]}"#}}]
	expect: {phase: "failed", message: "Datadog answered 400: Invalid scope"}
}

"a Config without an application key fails before calling Datadog": test.#WorkflowStepExec & _mute & {
	parameter: {scope: "*", monitors: id: 42}
	resources: [(_site & {_appKey: "false"}).out, _app]
	expect: {phase: "failed", message: "The datadog Config has no application key, which mute needs, with monitors_downtime", calls: "vela/http"?: _|_}
}

"the flat monitorID and monitorTags are refused, naming monitors": test.#WorkflowStepExec & _mute & {
	parameter: {scope: "*", monitorID: 42}
	resources: [_site.out, _app]
	expect: {phase: "failed", message: "monitorID and monitorTags are now monitors.id and monitors.tags", calls: "vela/http"?: _|_}
}
