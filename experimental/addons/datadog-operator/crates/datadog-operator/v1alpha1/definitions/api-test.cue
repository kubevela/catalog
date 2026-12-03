import "encoding/json"

"api-test": {
	type:        "component"
	description: "A Synthetic API test, through a DatadogGenericResource: an HTTP request, a TLS certificate, a DNS lookup or a TCP connection, checked from Datadog's locations against assertions."
	attributes: {
		workload: {
			definition: {
				apiVersion: "datadoghq.com/v1alpha1"
				kind:       "DatadogGenericResource"
			}
			type: "datadoggenericresources.datadoghq.com"
		}
		status: {
			healthPolicy: #"""
				_s: *context.output.status | {}
				_conditions: *_s.conditions | []
				_errors: [for c in _conditions if c.type == "Error" && c.status == "True" {c}]
				isHealth: (*_s.syncStatus | "") == "OK" && (*_s.id | "") != "" && len(_errors) == 0
				"""#
			customStatus: #"""
				_s: *context.output.status | {}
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
				if context.output.status.id != _|_ {id: context.output.status.id}
				if context.output.status.state != _|_ {state: context.output.status.state}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "datadoghq.com/v1alpha1"
		kind:       "DatadogGenericResource"
		metadata: name: context.name
		spec: {
			type: "synthetics_api_test"
			jsonSpec: json.Marshal({
				name:    [if parameter.name != _|_ {parameter.name}, context.name][0]
				type:    "api"
				subtype: parameter.subtype
				config: {
					request: {
						if parameter.subtype == "http" {
							method: parameter.method
							url:    parameter.url
							if parameter.headers != _|_ {headers: parameter.headers}
							if parameter.body != _|_ {body: parameter.body}
							if parameter.bodyType != _|_ {bodyType: parameter.bodyType}
							if parameter.timeout != _|_ {timeout: parameter.timeout}
						}
						if parameter.subtype != "http" {host: parameter.host}
						if parameter.subtype == "ssl" || parameter.subtype == "tcp" {port: parameter.port}
						if parameter.subtype == "dns" {
							if parameter.dnsServer != _|_ {dnsServer: parameter.dnsServer}
							if parameter.dnsServerPort != _|_ {dnsServerPort: parameter.dnsServerPort}
						}
					}
					assertions: [
						for a in parameter.assertions {
							type:     a.type
							operator: a.operator
							if a.property != _|_ {property: a.property}
							target: a.target
						},
						if parameter.extraAssertions != _|_ for a in parameter.extraAssertions {a},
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
		// +usage=Test name in Datadog. Default: the component's name
		// +ui:advanced
		// +ui:label=Name
		name?: string
		// +usage=What it tests: http (a request), ssl (a host's certificate), dns (a lookup) or tcp (a connection)
		// +ui:label=Subtype
		subtype: *"http" | "ssl" | "dns" | "tcp"
		if subtype == "http" {
			// +usage=URL to request
			// +ui:label=URL
			// +ui:placeholder=https://api.example.com/v1/health
			url: =~"^https?://.+"
			// +usage=HTTP method
			// +ui:label=Method
			method: *"GET" | "HEAD" | "POST" | "PUT" | "PATCH" | "DELETE" | "OPTIONS"
			// +usage=Headers to send
			// +ui:label=Headers
			headers?: [string]: string
			// +usage=Body to send
			// +ui:label=Body
			body?: string
			// +usage=The body's content type
			// +ui:label=Body Type
			bodyType?: "text/plain" | "application/json" | "text/xml" | "text/html" | "application/x-www-form-urlencoded" | "graphql"
			// +usage=Seconds before the request fails. Default: Datadog's, 60
			// +ui:advanced
			// +ui:label=Timeout
			timeout?: number & >0 & <=60
		}
		if subtype != "http" {
			// +usage=Host to test, such as api.example.com
			// +ui:label=Host
			// +ui:placeholder=api.example.com
			host: string
		}
		if subtype == "ssl" {
			// +usage=Port the host serves TLS on
			// +ui:label=Port
			port: *443 | int & >=1 & <=65535
		}
		if subtype == "tcp" {
			// +usage=Port to connect to
			// +ui:label=Port
			port: int & >=1 & <=65535
		}
		if subtype == "dns" {
			// +usage=DNS server to ask. Default: Datadog's
			// +ui:label=DNS Server
			// +ui:placeholder=1.1.1.1
			dnsServer?: string
			// +usage=Port of the DNS server. Default: 53
			// +ui:label=DNS Server Port
			dnsServerPort?: int & >=1 & <=65535
		}
		// +usage=What must hold for the test to pass
		// +ui:label=Assertions
		// +ui:itemLabel=type
		assertions: [#Assertion, ...#Assertion]
		// +usage=Assertions the fields above don't type, such as validatesJSONPath on the body, as Datadog's API takes them
		// +ui:advanced
		// +ui:type=YAML
		// +ui:label=Extra Assertions
		extraAssertions?: [...{...}]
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

	#Assertion: {
		// +usage=What is checked: statusCode, responseTime (milliseconds), header, body, certificate (days to expiry), tlsVersion, minTlsVersion, recordEvery or recordSome (DNS records), or connection (TCP)
		// +ui:label=Type
		type: "statusCode" | "responseTime" | "header" | "body" | "certificate" | "tlsVersion" | "minTlsVersion" | "recordEvery" | "recordSome" | "connection"
		// +usage=How it is compared with the target
		// +ui:label=Operator
		operator: "is" | "isNot" | "contains" | "doesNotContain" | "lessThan" | "lessThanOrEqual" | "moreThan" | "moreThanOrEqual" | "matches" | "doesNotMatch" | "validates" | "isInMoreThan" | "isInLessThan"
		// +usage=Which one, for header (its name) and DNS records (the record type, such as A)
		// +ui:label=Property
		property?: string
		// +usage=The value to compare with
		// +ui:label=Target
		target: string | number
	}
}
