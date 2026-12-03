metric: {
	type:        "component"
	description: "A DatadogMetric: a Datadog query the Cluster Agent serves to HorizontalPodAutoscalers as the external metric datadogmetric@<namespace>:<name>."
	attributes: {
		workload: {
			definition: {
				apiVersion: "datadoghq.com/v1alpha1"
				kind:       "DatadogMetric"
			}
			type: "datadogmetrics.datadoghq.com"
		}
		status: {
			// The Cluster Agent queries a metric only while an autoscaler uses it, so it is valid only then.
			healthPolicy: #"""
				_conditions: *context.output.status.conditions | []
				isHealth: len([for c in _conditions if c.type == "Valid" && c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				_conditions: *context.output.status.conditions | []
				_ns: [if context.output.metadata.namespace != _|_ {context.output.metadata.namespace}, if context.namespace != _|_ {context.namespace}, ""][0]
				_name: "datadogmetric@\(_ns):\(context.name)"
				_valid: [for c in _conditions if c.type == "Valid" && c.status == "True" {c}]
				_inactive: [for c in _conditions if c.type == "Active" && c.status != "True" {c}]
				_errors: [for c in _conditions if c.type == "Error" && c.status == "True" {c}]
				message: [
					for c in _errors if c.message != _|_ {"Error: \(c.message)"},
					if len(_valid) > 0 {"\(*context.output.status.currentValue | ""), as \(_name)"},
					if len(_inactive) > 0 {"Waiting for an autoscaler to use \(_name)"},
					"Waiting for the Datadog Cluster Agent: its external metrics server is on with the addon's features.externalMetrics",
				][0]
				"""#
			details: #"""
				$ns: [if context.output.metadata.namespace != _|_ {context.output.metadata.namespace}, if context.namespace != _|_ {context.namespace}, ""][0]
				hpaMetric: "datadogmetric@\($ns):\(context.name)"
				$valid: [if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.type == "Valid" && c.status == "True" {c}]
				if len($valid) > 0 if context.output.status.currentValue != _|_ {value: context.output.status.currentValue}
				if context.output.status.autoscalerReferences != _|_ if context.output.status.autoscalerReferences != "" {autoscalers: context.output.status.autoscalerReferences}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "datadoghq.com/v1alpha1"
		kind:       "DatadogMetric"
		metadata: name: context.name
		spec: {
			query: parameter.query
			if parameter.timeWindow != _|_ {timeWindow: parameter.timeWindow}
			if parameter.maxAge != _|_ {maxAge: parameter.maxAge}
		}
	}

	#Duration: =~"^([0-9]+(\\.[0-9]+)?(ns|us|ms|s|m|h))+$"

	parameter: {
		// +usage=Datadog metric query giving one value, such as avg:rabbitmq.queue.messages{queue:orders}. An HPA reads it as the external metric datadogmetric@<namespace>:<component name>
		// +ui:label=Query
		// +ui:placeholder=avg:rabbitmq.queue.messages{queue:orders}
		query: string
		// +usage=How far back the query looks, as a duration such as 5m. Default: maxAge
		// +ui:label=Time Window
		timeWindow?: #Duration
		// +usage=How old a value may be before the HPA stops using it, as a duration such as 2m. Default: the Cluster Agent's, 2m
		// +ui:label=Max Age
		// +ui:placeholder=2m
		maxAge?: #Duration
	}
}
