monitor: {
	type:        "component"
	description: "A Datadog monitor, kept in step with Datadog by the Datadog Operator: a query, the thresholds it alerts at, and who it notifies."
	attributes: {
		workload: {
			definition: {
				apiVersion: "datadoghq.com/v1alpha1"
				kind:       "DatadogMonitor"
			}
			type: "datadogmonitors.datadoghq.com"
		}
		status: {
			// Healthy means Datadog has the monitor as written. Whether it is alerting is its state, in details: an
			// alert says something about the service, not about the Application.
			healthPolicy: #"""
				_conditions: *context.output.status.conditions | []
				_created: [for c in _conditions if c.type == "Created" && c.status == "True" {c}]
				_errors: [for c in _conditions if c.type == "Error" && c.status == "True" {c}]
				isHealth: len(_created) > 0 && len(_errors) == 0
				"""#
			customStatus: #"""
				_conditions: *context.output.status.conditions | []
				_created: [for c in _conditions if c.type == "Created" && c.status == "True" {c}]
				_errors: [for c in _conditions if c.type == "Error" && c.status == "True" {c}]
				_state: *context.output.status.monitorState | ""
				message: [
					for c in _errors if c.message != _|_ {"Error: \(c.message)"},
					if len(_created) > 0 && _state != "" {"Synced to Datadog: \(_state)"},
					if len(_created) > 0 {"Synced to Datadog"},
					"Waiting for the Datadog Operator: its monitor controller is on with the addon's apiResources.monitors",
				][0]
				"""#
			details: #"""
				if context.output.status.id != _|_ {id: "\(context.output.status.id)"}
				if context.output.status.monitorState != _|_ {state: context.output.status.monitorState}
				if context.output.status.triggeredState != _|_ {triggered: "\(len(context.output.status.triggeredState))"}
				"""#
		}
	}
}

template: {
	_options: {
		if parameter.options.thresholds != _|_ {
			thresholds: {for k, v in parameter.options.thresholds {(k): "\(v)"}}
		}
		for k in ["notifyNoData", "noDataTimeframe", "renotifyInterval", "evaluationDelay", "includeTags"] if parameter.options[k] != _|_ {
			(k): parameter.options[k]
		}
		if parameter.extraOptions != _|_ {parameter.extraOptions}
	}

	output: {
		apiVersion: "datadoghq.com/v1alpha1"
		kind:       "DatadogMonitor"
		metadata: name: context.name
		spec: {
			name:    [if parameter.name != _|_ {parameter.name}, context.name][0]
			type:    parameter.type
			query:   parameter.query
			message: parameter.message
			if parameter.tags != _|_ {tags: parameter.tags}
			if parameter.priority != _|_ {priority: parameter.priority}
			if len(_options) > 0 {options: _options}
		}
	}

	#Threshold: string | number

	parameter: {
		// +usage=Monitor name in Datadog. Default: the component's name
		// +ui:advanced
		// +ui:label=Name
		name?: string
		// +usage=Monitor type, as Datadog names it: metric alert, query alert, service check, event alert, log alert, process alert, rum alert, trace-analytics alert, slo alert, event-v2 alert, audit alert, composite or error-tracking alert
		// +ui:label=Type
		type: *"metric alert" | "query alert" | "service check" | "event alert" | "log alert" | "process alert" | "rum alert" | "trace-analytics alert" | "slo alert" | "event-v2 alert" | "audit alert" | "composite" | "error-tracking alert"
		// +usage=The monitor's query, in Datadog's query syntax for its type, such as avg(last_5m):avg:system.cpu.user{service:shop} > 90
		// +ui:label=Query
		// +ui:placeholder=avg(last_5m):avg:system.cpu.user{service:shop} > 90
		query: string
		// +usage=Notification text, with @-handles for who it notifies, such as @slack-shop or @pagerduty-shop
		// +ui:label=Message
		message: string
		// +usage=Tags on the monitor, as key:value
		// +ui:label=Tags
		tags?: [...string]
		// +usage=Severity, from 1 (high) to 5 (low)
		// +ui:label=Priority
		priority?: int & >=1 & <=5
		// +usage=The options most monitors set
		// +ui:label=Options
		options?: {
			// +usage=Values the query is compared with, as numbers
			// +ui:label=Thresholds
			thresholds?: {
				// +usage=Alerts at this value
				// +ui:label=Critical
				critical?: #Threshold
				// +usage=Recovers from an alert at this value
				// +ui:label=Critical Recovery
				criticalRecovery?: #Threshold
				// +usage=Warns at this value
				// +ui:label=Warning
				warning?: #Threshold
				// +usage=Recovers from a warning at this value
				// +ui:label=Warning Recovery
				warningRecovery?: #Threshold
				// +usage=OK at this value, for service checks
				// +ui:advanced
				// +ui:label=OK
				ok?: #Threshold
				// +usage=Unknown at this value, for service checks
				// +ui:advanced
				// +ui:label=Unknown
				unknown?: #Threshold
			}
			// +usage=Notify when the query stops returning data
			// +ui:label=Notify No Data
			notifyNoData?: bool
			// +usage=Minutes without data before notifying, with notifyNoData. Datadog recommends twice the query's window
			// +ui:label=No Data Timeframe
			noDataTimeframe?: int & >=1
			// +usage=Minutes after the last notification before notifying again while the monitor stays triggered
			// +ui:label=Renotify Interval
			renotifyInterval?: int & >=0
			// +usage=Seconds to delay evaluation by, for metrics that arrive late, such as cloud integrations' (300 or more)
			// +ui:advanced
			// +ui:label=Evaluation Delay
			evaluationDelay?: int & >=0
			// +usage=Put the tags that triggered the monitor in the notification's title. Default: true, in Datadog
			// +ui:label=Include Tags
			includeTags?: bool
		}
		// +usage=Any other monitor options, as Datadog's DatadogMonitor documents them, merged with options
		// +ui:advanced
		// +ui:type=YAML
		// +ui:label=Extra Options
		extraOptions?: {...}
	}
}
