import (
	"encoding/json"
	"vela/test"
)

// The key strings the mocks would have to leak: no call, output or message may hold them.
_apiKeyValue: "0123456789abcdef0123456789abcdef"
_appKeyValue: "0123456789abcdef0123456789abcdef01234567"

_site: {
	_appKey: *"true" | string
	out: {
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: name: "datadog-site"
		data: {site: "datadoghq.com", hasAppKey: _appKey}
	}
}
_secret: {
	apiVersion: "v1"
	kind:       "Secret"
	metadata: name: "datadog"
	stringData: {"api-key": _apiKeyValue, "app-key": _appKeyValue}
}
_app: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	metadata: name: *"shop" | string
	spec: components: []
	status: workflow: {startTime: "2026-12-03T10:00:00Z", mode: "StepByStep-DAG", suspend: false, terminated: false, finished: false}
}
_date: header: Date: ["Wed, 03 Dec 2026 10:04:30 GMT"]

_step: {
	definition: "datadog/v1alpha1/deployment"
	crds: ["crds/applications.yaml"]
	context: {appName: *"shop" | string, namespace: *"shop" | string}
}

_bothKeys: [
	{header: "DD-API-KEY", secret: "datadog", key: "api-key"},
	{header: "DD-APPLICATION-KEY", secret: "datadog", key: "app-key"},
]

"looks the run's deployment up, then records it with the run's start and Datadog's time": test.#WorkflowStepExec & _step & {
	parameter: {env: "prod", version: "1.4.2", team: "shop", tags: tier: "web", git: {commitSHA: "9f8e7d6c5b4a39281706f5e4d3c2b1a098765432", repositoryURL: "https://github.com/example/shop"}}
	resources: [_site.out, _secret, _app]
	mocks: "vela/http": "#HTTPDo": [
		{$params: method: "GET", $returns: _date & {statusCode: 404, body: #"{"errors":[{"status":"404","title":"Not Found"}]}"#}},
		{$params: method: "POST", $returns: {statusCode: 200, body: #"{"data":{"id":"kubevela:shop:shop:1796292000","type":"dora_deployment"}}"#}},
	]
	expect: {
		phase:   "succeeded"
		message: "Recorded deployment kubevela:shop:shop:1796292000 of shop in Datadog"
		calls: "vela/http": "#HTTPDo": [
			{$params: {
				method: "GET"
				url:    "https://api.datadoghq.com/api/v2/dora/deployments/kubevela:shop:shop:1796292000"
				request: {timeout: "30s", header: {"Content-Type": "application/json"} @exact(), headersFromSecret: _bothKeys}
			}},
			{$params: {
				method: "POST"
				url:    "https://api.datadoghq.com/api/v2/dora/deployment"
				request: {
					timeout: "30s"
					header: {"Content-Type": "application/json"} @exact()
					headersFromSecret: [{header: "DD-API-KEY", secret: "datadog", key: "api-key"}] @exact()
					body: json.Marshal({data: attributes: {
						id:          "kubevela:shop:shop:1796292000"
						service:     "shop"
						started_at:  1796292000
						finished_at: 1796292270
						env:         "prod"
						version:     "1.4.2"
						team:        "shop"
						git: {commit_sha: "9f8e7d6c5b4a39281706f5e4d3c2b1a098765432", repository_url: "https://github.com/example/shop"}
						custom_tags: ["tier:web"]
					}})
				}
			}},
		]
	}
}

"a deployment already recorded in this run is not posted again": test.#WorkflowStepExec & _step & {
	resources: [_site.out, _app]
	mocks: "vela/http": "#HTTPDo": {$params: method: "GET", $returns: _date & {statusCode: 200, body: #"{"data":{"id":"kubevela:shop:shop:1796292000"}}"#}}
	expect: {
		phase:   "succeeded"
		message: "Deployment kubevela:shop:shop:1796292000 is already recorded in Datadog"
		calls: "vela/http": "#HTTPDo": [{$params: method: "GET"}]
	}
}

"without an application key it asks for the time, then records without looking up": test.#WorkflowStepExec & _step & {
	parameter: service: "shop-web"
	resources: [(_site & {_appKey: "false"}).out, _app]
	mocks: "vela/http": "#HTTPDo": [
		{$params: method: "GET", $returns: _date & {statusCode: 200, body: #"{"valid":true}"#}},
		{$params: method: "POST", $returns: {statusCode: 202, body: "{}"}},
	]
	expect: {
		phase: "succeeded"
		calls: "vela/http": "#HTTPDo": [
			{$params: {
				url: "https://api.datadoghq.com/api/v1/validate"
				request: headersFromSecret: [{header: "DD-API-KEY", secret: "datadog", key: "api-key"}] @exact()
			}},
			{$params: {
				method: "POST"
				request: headersFromSecret: [{header: "DD-API-KEY"}] @exact()
				request: body: =~#""service":"shop-web""#
			}},
		]
	}
}

"a long namespace and name are hashed into an id of at most 128": test.#WorkflowStepExec & _step & {
	context: {appName: "a-very-long-application-name-that-keeps-going-and-going-until-it-is-long", namespace: "a-namespace-with-a-long-name-for-the-test-of-hashing-ids"}
	resources: [_site.out, _app & {metadata: name: "a-very-long-application-name-that-keeps-going-and-going-until-it-is-long"}]
	mocks: "vela/http": "#HTTPDo": {$params: method: "GET", $returns: _date & {statusCode: 200, body: "{}"}}
	expect: calls: "vela/http": "#HTTPDo": [{$params: url: =~"/api/v2/dora/deployments/kubevela:[0-9a-f]{64}$"}]
}

"no Config fails, naming it and the namespace, and calls nothing": test.#WorkflowStepExec & _step & {
	parameter: credentials: "dd-prod"
	resources: [_app]
	expect: {
		phase:   "failed"
		message: "No datadog-credentials Config named dd-prod in namespace shop"
		calls: "vela/http"?: _|_
	}
}

"a refused key fails with Datadog's reason and the permission, never the key": test.#WorkflowStepExec & _step & {
	resources: [_site.out, _secret, _app]
	mocks: "vela/http": "#HTTPDo": {$params: method: "GET", $returns: _date & {statusCode: 403, body: #"{"errors":["Forbidden"]}"#}}
	expect: {
		phase:   "failed"
		message: "Datadog refused the key (403): Forbidden. This call needs an application key with dora_metrics_read"
		message: !~_apiKeyValue & !~_appKeyValue
	}
}

"a bad request fails with Datadog's message": test.#WorkflowStepExec & _step & {
	resources: [_site.out, _app]
	mocks: "vela/http": "#HTTPDo": [
		{$params: method: "GET", $returns: _date & {statusCode: 404, body: ""}},
		{$params: method: "POST", $returns: {statusCode: 400, body: #"{"errors":[{"status":"400","title":"Bad Request","detail":"service is required"}]}"#}},
	]
	expect: {phase: "failed", message: "Datadog answered 400: service is required"}
}

"rate limited waits and names the limit": test.#WorkflowStepExec & _step & {
	resources: [_site.out, _app]
	mocks: "vela/http": "#HTTPDo": {$params: method: "GET", $returns: {statusCode: 429, body: "", header: {"X-Ratelimit-Name": ["dora_metrics"], Date: _date.header.Date}}}
	expect: {phase: "running", message: "Rate limited by Datadog (dora_metrics), retrying"}
}

"a server error waits": test.#WorkflowStepExec & _step & {
	resources: [_site.out, _app]
	mocks: "vela/http": "#HTTPDo": {$params: method: "GET", $returns: _date & {statusCode: 503, body: "<html>unavailable</html>"}}
	expect: {phase: "running", message: "Datadog answered 503, retrying"}
}

"a site that isn't Datadog's fails without sending the key anywhere": test.#WorkflowStepExec & _step & {
	parameter: service: "shop"
	resources: [{
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: name: "datadog-site"
		data: {site: "evil.example.com", hasAppKey: "true"}
	}, _secret, _app]
	expect: {phase: "failed", message: "The datadog Config names no Datadog site", calls: "vela/http"?: _|_}
}
