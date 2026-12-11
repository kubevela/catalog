import (
	"encoding/json"
	"vela/test"
)

_uptime: {
	definition: "datadog-operator/v1alpha1/uptime-check"
	context: {name: "shop", namespace: "shop"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "shop"}
}

"probes the component's public URL from Datadog's locations, expecting a 200": test.#TraitRender & _uptime & {
	parameter: {url: "https://shop.example.com/healthz", locations: ["aws:eu-west-1"]}
	expect: outputs: "uptime-check": {
		apiVersion: "datadoghq.com/v1alpha1"
		kind:       "DatadogGenericResource"
		metadata: name: "shop-uptime"
		spec: {
			type: "synthetics_api_test"
			jsonSpec: json.Marshal({
				name:    "shop uptime"
				type:    "api"
				subtype: "http"
				config: {
					request: {method: "GET", url: "https://shop.example.com/healthz"}
					assertions: [{type: "statusCode", operator: "is", target: 200}]
				}
				locations: ["aws:eu-west-1"]
				message: ""
				options: tick_every: 300
			})
		} @exact()
	}
}

"a method, status, response time bound, frequency, alert message and tags": test.#TraitRender & _uptime & {
	parameter: {
		name:            "Shop checkout"
		url:             "https://shop.example.com/api/cart"
		method:          "HEAD"
		expectedStatus:  204
		maxResponseTime: 500
		timeout:         10
		locations: ["aws:eu-west-1", "aws:us-east-2"]
		frequency: 60
		message:   "Checkout is down @slack-shop"
		tags: ["team:shop"]
	}
	expect: outputs: "uptime-check": spec: jsonSpec: json.Marshal({
		name:    "Shop checkout"
		type:    "api"
		subtype: "http"
		config: {
			request: {method: "HEAD", url: "https://shop.example.com/api/cart", timeout: 10}
			assertions: [{type: "statusCode", operator: "is", target: 204}, {type: "responseTime", operator: "lessThan", target: 500}]
		}
		locations: ["aws:eu-west-1", "aws:us-east-2"]
		message: "Checkout is down @slack-shop"
		options: tick_every: 60
		tags: ["team:shop"]
	})
}

"refuses a URL that is not http or https": test.#TraitRender & _uptime & {
	parameter: {url: "shop.example.com", locations: ["aws:eu-west-1"]}
	expect: error: =~#"invalid value "shop.example.com""#
}

"refuses a frequency under 30 seconds": test.#TraitRender & _uptime & {
	parameter: {url: "https://shop.example.com", locations: ["aws:eu-west-1"], frequency: 10}
	expect: error: =~"invalid value 10"
}

"refuses no locations": test.#TraitRender & _uptime & {
	parameter: {url: "https://shop.example.com", locations: []}
	expect: error: =~"locations"
}

_uptimeStatus: _uptime & {parameter: {url: "https://shop.example.com", locations: ["aws:eu-west-1"]}}

"healthy once synced, its test's public ID in details": test.#TraitStatus & _uptimeStatus & {
	observed: outputs: "uptime-check": status: {id: "abc-123-def", syncStatus: "OK"}
	expect: {healthy: true, message: "Synced to Datadog as abc-123-def", details: id: "abc-123-def"}
}

"not healthy when the sync fails": test.#TraitStatus & _uptimeStatus & {
	observed: outputs: "uptime-check": status: {syncStatus: "error creating object", conditions: [{type: "Error", status: "True", reason: "x", message: "400 Bad Request: invalid location", lastTransitionTime: "2026-12-02T10:00:00Z"}]}
	expect: {healthy: false, message: "error creating object: 400 Bad Request: invalid location"}
}

"waiting for the operator names the switch that turns its controller on": test.#TraitStatus & _uptimeStatus & {
	observed: outputs: "uptime-check": status: {}
	expect: {healthy: false, message: "Waiting for the Datadog Operator: its generic resource controller is on with the addon's apiResources.genericResources"}
}
