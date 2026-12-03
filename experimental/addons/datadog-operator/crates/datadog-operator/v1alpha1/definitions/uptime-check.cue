import "encoding/json"

"uptime-check": {
	type:        "trait"
	description: "Checks the component's endpoint from Datadog's locations with a Synthetic API test, through a DatadogGenericResource: the status it answers with, and how fast. The URL is the one people reach, which the component can't know."
	attributes: {
		appliesToWorkloads: ["*"]
		podDisruptive: false
		status: {
			healthPolicy: #"""
				_s: *context.outputs."uptime-check".status | {}
				_conditions: *_s.conditions | []
				_errors: [for c in _conditions if c.type == "Error" && c.status == "True" {c}]
				isHealth: (*_s.syncStatus | "") == "OK" && (*_s.id | "") != "" && len(_errors) == 0
				"""#
			customStatus: #"""
				_s: *context.outputs."uptime-check".status | {}
				_conditions: *_s.conditions | []
				_errors: [for c in _conditions if c.type == "Error" && c.status == "True" {c}]
				_sync: *_s.syncStatus | ""
				_id: *_s.id | ""
				message: [
					for c in _errors if _sync != "" && _sync != "OK" {"\(_sync): \(c.message)"},
					for c in _errors {"Error: \(c.message)"},
					if _sync != "" && _sync != "OK" {_sync},
					if _sync == "OK" && _id != "" {"Synced to Datadog as \(_id)"},
					"Waiting for the Datadog Operator: its generic resource controller is on with the addon's apiResources.genericResources",
				][0]
				"""#
			details: #"""
				if context.outputs."uptime-check".status.id != _|_ {id: context.outputs."uptime-check".status.id}
				if context.outputs."uptime-check".status.state != _|_ {state: context.outputs."uptime-check".status.state}
				"""#
		}
	}
}

template: {
	outputs: "uptime-check": {
		apiVersion: "datadoghq.com/v1alpha1"
		kind:       "DatadogGenericResource"
		metadata: name: "\(context.name)-uptime"
		spec: {
			type: "synthetics_api_test"
			jsonSpec: json.Marshal({
				name:    [if parameter.name != _|_ {parameter.name}, "\(context.name) uptime"][0]
				type:    "api"
				subtype: "http"
				config: {
					request: {
						method: parameter.method
						url:    parameter.url
						if parameter.timeout != _|_ {timeout: parameter.timeout}
					}
					assertions: [
						{type: "statusCode", operator: "is", target: parameter.expectedStatus},
						if parameter.maxResponseTime != _|_ {type: "responseTime", operator: "lessThan", target: parameter.maxResponseTime},
					]
				}
				locations: parameter.locations
				message:   parameter.message
				options: tick_every: parameter.frequency
				if parameter.tags != _|_ {tags: parameter.tags}
			})
		}
	}

	parameter: {
		// +usage=Test name in Datadog. Default: the component's name, then uptime
		// +ui:advanced
		// +ui:label=Name
		name?: string
		// +usage=URL to request, as people reach it, such as https://shop.example.com/healthz
		// +ui:label=URL
		// +ui:placeholder=https://shop.example.com/healthz
		url: =~"^https?://.+"
		// +usage=HTTP method
		// +ui:label=Method
		method: *"GET" | "HEAD" | "POST" | "PUT" | "PATCH" | "DELETE" | "OPTIONS"
		// +usage=The status code the endpoint must answer with
		// +ui:label=Expected Status
		expectedStatus: *200 | int & >=100 & <=599
		// +usage=Most milliseconds the response may take. Leave empty for no bound
		// +ui:label=Max Response Time
		maxResponseTime?: int & >=1
		// +usage=Seconds before the request fails. Default: Datadog's, 60
		// +ui:advanced
		// +ui:label=Timeout
		timeout?: number & >0 & <=60
		// +usage=Datadog's managed locations to test from, such as aws:eu-west-1, or your private locations' IDs
		// +ui:label=Locations
		locations: [string, ...string]
		// +usage=Seconds between runs, from 30 to 604800 (a week)
		// +ui:label=Frequency
		frequency: *300 | int & >=30 & <=604800
		// +usage=Notification text when it fails, with @-handles for who it notifies
		// +ui:label=Message
		message: *"" | string
		// +usage=Tags on the test, as key:value
		// +ui:label=Tags
		tags?: [...string]
	}
}
