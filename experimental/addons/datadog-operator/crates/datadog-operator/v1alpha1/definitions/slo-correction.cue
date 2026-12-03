import "encoding/json"

"slo-correction": {
	type:        "component"
	description: "A correction to a Datadog SLO, through a DatadogGenericResource: a window, once or recurring, that the SLO leaves out, such as planned maintenance."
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
	errs: [
		if parameter.schedule == "once" if parameter.end != _|_ if parameter.end <= parameter.start {
			"end \(parameter.end) is before start \(parameter.start)"
		},
	]

	output: {
		apiVersion: "datadoghq.com/v1alpha1"
		kind:       "DatadogGenericResource"
		metadata: name: context.name
		spec: {
			type: "slo_correction"
			jsonSpec: json.Marshal({data: {
				type: "correction"
				attributes: {
					slo_id:   parameter.sloID
					category: parameter.category
					start:    parameter.start
					if parameter.schedule == "once" {end: parameter.end}
					if parameter.schedule == "recurring" {
						rrule:    parameter.rrule
						duration: parameter.duration
					}
					if parameter.timezone != _|_ {timezone: parameter.timezone}
					if parameter.description != _|_ {description: parameter.description}
				}
			}})
		}
	}

	parameter: {
		// +usage=ID of the SLO to correct, as Datadog shows it, or as the slo component's details give it
		// +ui:label=SLO ID
		sloID: string
		// +usage=Why: Scheduled Maintenance, Outside Business Hours, Deployment or Other
		// +ui:label=Category
		category: "Scheduled Maintenance" | "Outside Business Hours" | "Deployment" | "Other"
		// +usage=When the window starts, in seconds since the Unix epoch
		// +ui:label=Start
		start: int & >0
		// +usage=once is one window, from start to end; recurring repeats on rrule for duration
		// +ui:label=Schedule
		schedule: *"once" | "recurring"
		if schedule == "once" {
			// +usage=When the window ends, in seconds since the Unix epoch
			// +ui:label=End
			end: int & >0
		}
		if schedule == "recurring" {
			// +usage=The repeat rule, in iCalendar RRULE form, with FREQ, INTERVAL, COUNT, UNTIL and BYDAY, such as FREQ=DAILY;INTERVAL=1
			// +ui:label=RRULE
			// +ui:placeholder=FREQ=DAILY;INTERVAL=1
			rrule: string
			// +usage=How long each window lasts, in seconds
			// +ui:label=Duration
			duration: int & >0
		}

		// +usage=Timezone of the times, for Datadog's display and the rule, such as Europe/Dublin. Default: UTC
		// +ui:advanced
		// +ui:label=Timezone
		timezone?: string
		// +usage=What the correction is for
		// +ui:label=Description
		description?: string
	}
}
