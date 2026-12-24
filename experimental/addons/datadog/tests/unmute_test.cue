import "vela/test"

_site: {
	apiVersion: "v1"
	kind:       "ConfigMap"
	metadata: name: "datadog-site"
	data: {site: "datadoghq.com", hasAppKey: "true"}
}

_unmute: {
	definition: "datadog/v1alpha1/unmute"
	context: {appName: "shop", namespace: "shop"}
	parameter: downtimeID: "00000000-0000-1234-0000-000000000000"
	resources: [_site]
}

"deletes the downtime by id": test.#WorkflowStepExec & _unmute & {
	mocks: "vela/http": "#HTTPDo": $returns: {statusCode: 204, body: ""}
	expect: {
		phase:   "succeeded"
		message: "Ended downtime 00000000-0000-1234-0000-000000000000"
		calls: "vela/http": "#HTTPDo": [{$params: {
			method: "DELETE"
			url:    "https://api.datadoghq.com/api/v2/downtime/00000000-0000-1234-0000-000000000000"
			request: headersFromSecret: [{header: "DD-API-KEY"}, {header: "DD-APPLICATION-KEY"}]
		}}]
	}
}

"a downtime already gone counts as ended": test.#WorkflowStepExec & _unmute & {
	mocks: "vela/http": "#HTTPDo": $returns: {statusCode: 404, body: #"{"errors":["Downtime not found"]}"#}
	expect: {phase: "succeeded", message: "Downtime 00000000-0000-1234-0000-000000000000 is already gone"}
}

"a refused key fails naming the permission": test.#WorkflowStepExec & _unmute & {
	mocks: "vela/http": "#HTTPDo": $returns: {statusCode: 403, body: #"{"errors":["Forbidden"]}"#}
	expect: {phase: "failed", message: "Datadog refused the key (403): Forbidden. This call needs an application key with monitors_downtime"}
}

"no Config fails": test.#WorkflowStepExec & {
	definition: "datadog/v1alpha1/unmute"
	context: {appName: "shop", namespace: "shop"}
	parameter: downtimeID: "x"
	expect: {phase: "failed", message: "No datadog-credentials Config named datadog in namespace shop"}
}
