slo: {
	type:        "component"
	description: "A Datadog service level objective, kept in step with Datadog by the Datadog Operator: from good and total events, from monitors, or from time slices of a query."
	attributes: {
		workload: {
			definition: {
				apiVersion: "datadoghq.com/v1alpha1"
				kind:       "DatadogSLO"
			}
			type: "datadogslos.datadoghq.com"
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
					"Waiting for the Datadog Operator: its SLO controller is on with the addon's apiResources.slos",
				][0]
				"""#
			details: #"""
				if context.output.status.id != _|_ {id: context.output.status.id}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "datadoghq.com/v1alpha1"
		kind:       "DatadogSLO"
		metadata: name: context.name
		spec: {
			name:      [if parameter.name != _|_ {parameter.name}, context.name][0]
			type:      parameter.type
			timeframe: parameter.timeframe
			if parameter.type == "metric" {query: parameter.query}
			if parameter.type == "monitor" {
				monitorIDs: parameter.monitorIDs
				if parameter.groups != _|_ {groups: parameter.groups}
			}
			if parameter.type == "time_slice" {
				timeSlice: {
					query:      parameter.timeSlice.query
					comparator: parameter.timeSlice.comparator
					threshold:  "\(parameter.timeSlice.threshold)"
				}
			}
			// The CRD takes thresholds as an integer or a string, so a decimal goes as a string.
			targetThreshold: "\(parameter.targetThreshold)"
			if parameter.warningThreshold != _|_ {warningThreshold: "\(parameter.warningThreshold)"}
			if parameter.tags != _|_ {tags: parameter.tags}
			if parameter.description != _|_ {description: parameter.description}
		}
	}

	parameter: {
		// +usage=SLO name in Datadog. Default: the component's name
		// +ui:advanced
		// +ui:label=Name
		name?: string
		// +usage=What the SLO counts: metric (good events over total events), monitor (the time monitors are up) or time_slice (the minutes a query meets a threshold)
		// +ui:label=Type
		type: *"metric" | "monitor" | "time_slice"
		if type == "metric" {
			// +usage=The two queries a metric SLO divides, each summed with sum by
			// +ui:label=Query
			query: {
				// +usage=Datadog metric query for good events, such as sum:trace.http.request.hits{service:shop}.as_count() - sum:trace.http.request.errors{service:shop}.as_count()
				// +ui:label=Numerator
				numerator: string
				// +usage=Datadog metric query for every event, such as sum:trace.http.request.hits{service:shop}.as_count()
				// +ui:label=Denominator
				denominator: string
			}
		}
		if type == "monitor" {
			// +usage=IDs of the monitors whose uptime the SLO measures
			// +ui:label=Monitor IDs
			monitorIDs: [int, ...int]
			// +usage=Monitor groups to narrow it to, for a single multi-alert monitor, such as env:prod
			// +ui:label=Groups
			groups?: [...string]
		}
		if type == "time_slice" {
			// +usage=The query each time slice is judged by
			// +ui:label=Time Slice
			timeSlice: {
				// +usage=Datadog metric query giving the value of each slice, such as avg:trace.http.request.duration{service:shop}
				// +ui:label=Query
				query: string
				// +usage=How the value is compared with the threshold for a slice to count as good
				// +ui:label=Comparator
				comparator: ">" | ">=" | "<" | "<="
				// +usage=The value a slice is compared with
				// +ui:label=Threshold
				threshold: number
			}
		}
		// +usage=The window the SLO is measured over: 7d, 30d or 90d
		// +ui:label=Timeframe
		timeframe: *"30d" | "7d" | "90d"
		// +usage=The target, as a percentage below 100, such as 99.9
		// +ui:label=Target
		targetThreshold: number & >0 & <100
		// +usage=Warns below this percentage, which is above the target
		// +ui:label=Warning
		warningThreshold?: number & >0 & <100
		// +usage=Tags on the SLO, as key:value
		// +ui:label=Tags
		tags?: [...string]
		// +usage=What the SLO is for, shown in Datadog
		// +ui:label=Description
		description?: string
	}
}
