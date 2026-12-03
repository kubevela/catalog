import (
	"encoding/json"
	"vela/test"
)

// jsonSpec is compared as the string the template writes: a field under an if comes first, and what a parameter passes
// through arrives with its keys sorted.

_apiTest: {
	definition: "datadog-operator/v1alpha1/api-test"
	context: {name: "payments-api", namespace: "shop"}
}

"an HTTP test with typed assertions": test.#ComponentRender & _apiTest & {
	parameter: {
		url: "https://payments.example.com/v1/health"
		headers: {"X-Probe": "datadog"}
		assertions: [
			{type: "statusCode", operator: "is", target: 200},
			{type: "body", operator: "contains", target: "ok"},
			{type: "header", property: "content-type", operator: "is", target: "application/json"},
		]
		locations: ["aws:eu-west-1"]
	}
	expect: output: {
		apiVersion: "datadoghq.com/v1alpha1"
		kind:       "DatadogGenericResource"
		metadata: name: "payments-api"
		spec: {
			type: "synthetics_api_test"
			jsonSpec: json.Marshal({
				name:    "payments-api"
				type:    "api"
				subtype: "http"
				config: {
					request: {method: "GET", url: "https://payments.example.com/v1/health", headers: {"X-Probe": "datadog"}}
					assertions: [
						{type: "statusCode", operator: "is", target: 200},
						{type: "body", operator: "contains", target: "ok"},
						{property: "content-type", type: "header", operator: "is", target: "application/json"},
					]
				}
				locations: ["aws:eu-west-1"]
				message: ""
				options: tick_every: 300
			})
		} @exact()
	}
}

"a POST with a body, and assertions the parameters don't type": test.#ComponentRender & _apiTest & {
	parameter: {
		name:     "Payments charge"
		url:      "https://payments.example.com/v1/charge"
		method:   "POST"
		body:     "{\"amount\": 1}"
		bodyType: "application/json"
		assertions: [{type: "statusCode", operator: "is", target: 201}]
		extraAssertions: [{type: "body", operator: "validatesJSONPath", target: {jsonPath: "$.id", operator: "isNot", targetValue: ""}}]
		locations: ["aws:eu-west-1"]
		frequency: 600
		message:   "Charges fail"
		tags: ["team:payments"]
	}
	expect: output: spec: jsonSpec: json.Marshal({
		name:    "Payments charge"
		type:    "api"
		subtype: "http"
		config: {
			request: {method: "POST", url: "https://payments.example.com/v1/charge", body: "{\"amount\": 1}", bodyType: "application/json"}
			assertions: [
				{type: "statusCode", operator: "is", target: 201},
				{operator: "validatesJSONPath", target: {jsonPath: "$.id", operator: "isNot", targetValue: ""}, type: "body"},
			]
		}
		locations: ["aws:eu-west-1"]
		message: "Charges fail"
		options: tick_every: 600
		tags: ["team:payments"]
	})
}

"an SSL test of a host's certificate": test.#ComponentRender & _apiTest & {
	parameter: {
		subtype: "ssl"
		host:    "payments.example.com"
		assertions: [{type: "certificate", operator: "isInMoreThan", target: 30}]
		locations: ["aws:eu-west-1"]
	}
	expect: output: spec: jsonSpec: json.Marshal({
		name:    "payments-api"
		type:    "api"
		subtype: "ssl"
		config: {
			request: {host: "payments.example.com", port: 443}
			assertions: [{type: "certificate", operator: "isInMoreThan", target: 30}]
		}
		locations: ["aws:eu-west-1"]
		message: ""
		options: tick_every: 300
	})
}

"a DNS test against a given server": test.#ComponentRender & _apiTest & {
	parameter: {
		subtype:   "dns"
		host:      "payments.example.com"
		dnsServer: "1.1.1.1"
		assertions: [{type: "recordSome", operator: "is", property: "A", target: "203.0.113.10"}]
		locations: ["aws:eu-west-1"]
	}
	expect: output: spec: jsonSpec: json.Marshal({
		name:    "payments-api"
		type:    "api"
		subtype: "dns"
		config: {
			request: {host: "payments.example.com", dnsServer: "1.1.1.1"}
			assertions: [{property: "A", type: "recordSome", operator: "is", target: "203.0.113.10"}]
		}
		locations: ["aws:eu-west-1"]
		message: ""
		options: tick_every: 300
	})
}

"a TCP test of a port": test.#ComponentRender & _apiTest & {
	parameter: {
		subtype: "tcp"
		host:    "db.example.com"
		port:    5432
		assertions: [{type: "responseTime", operator: "lessThan", target: 200}]
		locations: ["aws:eu-west-1"]
	}
	expect: output: spec: jsonSpec: json.Marshal({
		name:    "payments-api"
		type:    "api"
		subtype: "tcp"
		config: {
			request: {host: "db.example.com", port: 5432}
			assertions: [{type: "responseTime", operator: "lessThan", target: 200}]
		}
		locations: ["aws:eu-west-1"]
		message: ""
		options: tick_every: 300
	})
}

"refuses an HTTP test without its URL": test.#ComponentRender & _apiTest & {
	parameter: {assertions: [{type: "statusCode", operator: "is", target: 200}], locations: ["aws:eu-west-1"]}
	expect: error: =~"url"
}

"refuses a TCP test without its port": test.#ComponentRender & _apiTest & {
	parameter: {subtype: "tcp", host: "db.example.com", assertions: [{type: "responseTime", operator: "lessThan", target: 200}], locations: ["aws:eu-west-1"]}
	expect: error: =~"port"
}

"refuses a test with no assertions": test.#ComponentRender & _apiTest & {
	parameter: {url: "https://payments.example.com", assertions: [], locations: ["aws:eu-west-1"]}
	expect: error: =~"assertions"
}

"refuses an operator Datadog doesn't have": test.#ComponentRender & _apiTest & {
	parameter: {url: "https://payments.example.com", assertions: [{type: "statusCode", operator: "equals", target: 200}], locations: ["aws:eu-west-1"]}
	expect: error: =~"equals"
}

_apiTestStatus: _apiTest & {parameter: {url: "https://payments.example.com", assertions: [{type: "statusCode", operator: "is", target: 200}], locations: ["aws:eu-west-1"]}}

"healthy once synced, its public ID in details": test.#ComponentStatus & _apiTestStatus & {
	observed: output: status: {id: "abc-123-def", syncStatus: "OK"}
	expect: {healthy: true, message: "Synced to Datadog as abc-123-def", details: id: "abc-123-def"}
}

"waiting for the operator names the switch that turns its controller on": test.#ComponentStatus & _apiTestStatus & {
	expect: {healthy: false, message: "Waiting for the Datadog Operator: its generic resource controller is on with the addon's apiResources.genericResources"}
}
