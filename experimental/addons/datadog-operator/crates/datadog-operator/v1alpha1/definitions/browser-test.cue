import "encoding/json"

"browser-test": {
	type:        "component"
	description: "A Synthetic browser test, through a DatadogGenericResource: Datadog opens a page in real browsers from its locations and runs the steps, such as checking text or following a link."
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
			type: "synthetics_browser_test"
			jsonSpec: json.Marshal({
				name: [if parameter.name != _|_ {parameter.name}, context.name][0]
				type: "browser"
				config: {
					request: {method: "GET", url: parameter.url}
					assertions: []
				}
				locations: parameter.locations
				message:   parameter.message
				options: {device_ids: parameter.devices, tick_every: parameter.frequency}
				steps: [for s in parameter.steps {
					name: s.name
					type: s.type
					// The typed fields are the params of the steps that take a value; a recorded step's come as written.
					params: {
						if s.check != _|_ {check: s.check}
						if s.value != _|_ {value: s.value}
						if s.params != _|_ {s.params}
					}
					if s.allowFailure != _|_ {allowFailure: s.allowFailure}
				}]
				if parameter.tags != _|_ {tags: parameter.tags}
			})
		}
	}

	parameter: {
		// +usage=Test name in Datadog. Default: the component's name
		// +ui:advanced
		// +ui:label=Name
		name?: string
		// +usage=The page the test starts on
		// +ui:label=URL
		// +ui:placeholder=https://shop.example.com
		url: =~"^https?://.+"
		// +usage=Browsers and screen sizes to run in
		// +ui:label=Devices
		devices: *["chrome.laptop_large"] | [#Device, ...#Device]
		// +usage=Datadog's managed locations to test from, such as aws:eu-west-1, or your private locations' IDs
		// +ui:label=Locations
		locations: [string, ...string]
		// +usage=Seconds between runs, from 300 to 604800 (a week)
		// +ui:label=Frequency
		frequency: *900 | int & >=300 & <=604800
		// +usage=Notification text when it fails, with @-handles for who it notifies
		// +ui:label=Message
		message: *"" | string
		// +usage=Tags on the test, as key:value
		// +ui:label=Tags
		tags?: [...string]
		// +usage=What the browser does, in order. goToUrl takes the URL as value; assertPageContains, assertPageLacks and assertCurrentUrl (with check) the text; wait the seconds. Steps on page elements are best recorded in Datadog and pasted in as params
		// +ui:label=Steps
		// +ui:itemLabel=name
		steps: *[] | [...{
			// +usage=Step name, shown in Datadog's results
			// +ui:label=Name
			name: string
			// +usage=Step type, as Datadog names it
			// +ui:label=Type
			type: "assertCurrentUrl" | "assertElementAttribute" | "assertElementContent" | "assertElementPresent" | "assertEmail" | "assertFileDownload" | "assertFromJavascript" | "assertPageContains" | "assertPageLacks" | "assertRequests" | "click" | "drag" | "drop" | "extractFromEmailBody" | "extractFromJavascript" | "extractVariable" | "goToEmailLink" | "goToUrl" | "goToUrlAndMeasureTti" | "hover" | "playSubTest" | "pressKey" | "refresh" | "runApiTest" | "scroll" | "selectOption" | "typeText" | "uploadFiles" | "wait"
			// +usage=The URL, text or seconds the step takes
			// +ui:label=Value
			value?: string
			// +usage=How assertCurrentUrl compares the URL with value
			// +ui:label=Check
			check?: "equals" | "notEquals" | "contains" | "notContains" | "startsWith" | "notStartsWith" | "matchRegex" | "isEmpty"
			// +usage=Let the test go on if the step fails
			// +ui:label=Allow Failure
			allowFailure?: bool
			// +usage=The step's other params as Datadog's API takes them, such as the element a click targets
			// +ui:advanced
			// +ui:type=YAML
			// +ui:label=Params
			params?: {...}
		}]
	}

	// The devices Datadog's managed locations offer.
	#Device: "chrome.laptop_large" | "chrome.tablet" | "chrome.mobile_small" | "firefox.laptop_large" | "firefox.tablet" | "firefox.mobile_small" | "edge.laptop_large" | "edge.tablet" | "edge.mobile_small"
}
