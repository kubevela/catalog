import "encoding/json"

downtime: {
	type:        "component"
	description: "A Datadog downtime, through a DatadogGenericResource: mutes monitors, chosen by tags or by ID, in a scope, once or on a schedule."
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
			type: "downtime"
			jsonSpec: json.Marshal({data: {
				type: "downtime"
				attributes: {
					scope: parameter.scope
					if parameter.monitorBy == "tags" {monitor_identifier: monitor_tags: parameter.monitorTags}
					if parameter.monitorBy == "id" {monitor_identifier: monitor_id: parameter.monitorID}
					if parameter.schedule == "once" if parameter.start != _|_ || parameter.end != _|_ {
						schedule: {
							if parameter.start != _|_ {start: parameter.start}
							if parameter.end != _|_ {end: parameter.end}
						}
					}
					if parameter.schedule == "recurring" {
						schedule: {recurrences: parameter.recurrences, timezone: parameter.timezone}
					}
					if parameter.message != _|_ {message: parameter.message}
					if parameter.displayTimezone != _|_ {display_timezone: parameter.displayTimezone}
					if parameter.muteFirstRecoveryNotification != _|_ {mute_first_recovery_notification: parameter.muteFirstRecoveryNotification}
					if parameter.notifyEndStates != _|_ {notify_end_states: parameter.notifyEndStates}
					if parameter.notifyEndTypes != _|_ {notify_end_types: parameter.notifyEndTypes}
				}
			}})
		}
	}

	parameter: {
		// +usage=Where the downtime applies, in Datadog's search syntax, such as env:prod AND service:shop
		// +ui:label=Scope
		// +ui:placeholder=env:prod AND service:shop
		scope: string
		// +usage=Pick the monitors by tags, or one by its ID
		// +ui:label=Monitors By
		monitorBy: *"tags" | "id"
		if monitorBy == "tags" {
			// +usage=Monitor tags, all of which a monitor must carry; * for every monitor
			// +ui:label=Monitor Tags
			monitorTags: [string, ...string]
		}
		if monitorBy == "id" {
			// +usage=ID of the monitor to mute
			// +ui:label=Monitor ID
			monitorID: int
		}

		// +usage=once is one window, from start to end; recurring repeats on recurrences
		// +ui:label=Schedule
		schedule: *"once" | "recurring"
		if schedule == "once" {
			// +usage=When it starts, as an ISO-8601 time in UTC such as 2026-12-24T22:00:00Z. Default: now
			// +ui:label=Start
			// +ui:placeholder=2026-12-24T22:00:00Z
			start?: =~"^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}(:[0-9]{2})?Z$"
			// +usage=When it ends, as an ISO-8601 time in UTC. Default: never
			// +ui:label=End
			// +ui:placeholder=2026-12-25T06:00:00Z
			end?: =~"^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}(:[0-9]{2})?Z$"
		}
		if schedule == "recurring" {
			// +usage=When it repeats
			// +ui:label=Recurrences
			// +ui:itemLabel=rrule
			recurrences: [#Recurrence, ...#Recurrence]
			// +usage=Timezone the recurrences are in, such as Europe/Dublin
			// +ui:label=Timezone
			timezone: *"UTC" | string
		}

		// +usage=Message sent with notifications about the downtime, with @-handles
		// +ui:label=Message
		message?: string
		// +usage=Timezone Datadog shows the times in, such as Europe/Dublin. Default: UTC
		// +ui:advanced
		// +ui:label=Display Timezone
		displayTimezone?: string
		// +usage=Mute the first recovery notification during the downtime
		// +ui:advanced
		// +ui:label=Mute First Recovery Notification
		muteFirstRecoveryNotification?: bool
		// +usage=States that notify when the downtime ends, with notifyEndTypes: alert, warn or no data
		// +ui:advanced
		// +ui:label=Notify End States
		notifyEndStates?: [..."alert" | "warn" | "no data"]
		// +usage=Ends that notify: canceled or expired
		// +ui:advanced
		// +ui:label=Notify End Types
		notifyEndTypes?: [..."canceled" | "expired"]
	}

	#Recurrence: {
		// +usage=The repeat rule, in iCalendar RRULE form, such as FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR
		// +ui:label=RRULE
		// +ui:placeholder=FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR
		rrule: string
		// +usage=How long each window lasts: a number then m, h, d or w, such as 8h
		// +ui:label=Duration
		// +ui:placeholder=8h
		duration: =~"^[0-9]+(m|h|d|w)$"
		// +usage=When the first window starts, as an ISO-8601 time without an offset, in the timezone. Default: now
		// +ui:label=Start
		// +ui:placeholder=2026-12-01T20:00:00
		start?: =~"^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}(:[0-9]{2})?$"
	}
}
