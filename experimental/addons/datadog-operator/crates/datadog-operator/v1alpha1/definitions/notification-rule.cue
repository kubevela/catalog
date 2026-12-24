import "encoding/json"

"notification-rule": {
	type:        "component"
	description: "A Datadog monitor notification rule, through a DatadogGenericResource: every monitor carrying the tags notifies the recipients, without each monitor's message naming them."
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
			type: "monitor_notification_rule"
			jsonSpec: json.Marshal({data: {
				type: "monitor-notification-rule"
				attributes: {
					name: [if parameter.name != _|_ {parameter.name}, context.name][0]
					filter: tags: parameter.tags
					recipients: parameter.recipients
				}
			}})
		}
	}

	parameter: {
		// +usage=Rule name in Datadog. Default: the component's name
		// +ui:advanced
		// +ui:label=Name
		name?: string
		// +usage=Tags a monitor must carry, all of them, as key:value, such as team:shop
		// +ui:label=Tags
		tags: [=~"^[^:]+:.+$", ...=~"^[^:]+:.+$"]
		// +usage=Who it notifies, as a monitor message names them without the @, such as slack-shop-alerts or pagerduty-shop
		// +ui:label=Recipients
		recipients: [string, ...string]
	}
}
