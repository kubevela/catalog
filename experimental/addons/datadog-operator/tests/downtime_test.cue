import (
	"encoding/json"
	"vela/test"
)

_downtime: {
	definition: "datadog-operator/v1alpha1/downtime"
	context: {name: "shop-maintenance", namespace: "shop"}
}

"mutes the monitors with these tags, in a scope, from now on": test.#ComponentRender & _downtime & {
	parameter: {scope: "env:prod AND service:shop", monitorTags: ["team:shop"]}
	expect: output: {
		apiVersion: "datadoghq.com/v1alpha1"
		kind:       "DatadogGenericResource"
		metadata: name: "shop-maintenance"
		spec: {
			type: "downtime"
			jsonSpec: json.Marshal({data: {
				type: "downtime"
				attributes: {
					scope: "env:prod AND service:shop"
					monitor_identifier: monitor_tags: ["team:shop"]
				}
			}})
		} @exact()
	}
}

"one monitor by ID, for a one-off window, with a message": test.#ComponentRender & _downtime & {
	parameter: {
		scope:                         "env:prod"
		monitorBy:                     "id"
		monitorID:                     123456
		start:                         "2026-12-24T22:00:00Z"
		end:                           "2026-12-25T06:00:00Z"
		message:                       "Christmas freeze"
		muteFirstRecoveryNotification: true
		notifyEndStates: ["alert", "warn"]
		notifyEndTypes: ["expired"]
	}
	expect: output: spec: jsonSpec: json.Marshal({data: {
		type: "downtime"
		attributes: {
			scope: "env:prod"
			monitor_identifier: monitor_id: 123456
			schedule: {start: "2026-12-24T22:00:00Z", end: "2026-12-25T06:00:00Z"}
			message:                          "Christmas freeze"
			mute_first_recovery_notification: true
			notify_end_states: ["alert", "warn"]
			notify_end_types: ["expired"]
		}
	}})
}

"a recurring window, every weekday night, in a timezone": test.#ComponentRender & _downtime & {
	parameter: {
		scope: "env:staging"
		monitorTags: ["*"]
		schedule: "recurring"
		recurrences: [{rrule: "FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR", duration: "8h", start: "2026-12-01T20:00:00"}]
		timezone:        "Europe/Dublin"
		displayTimezone: "Europe/Dublin"
	}
	expect: output: spec: jsonSpec: json.Marshal({data: {
		type: "downtime"
		attributes: {
			scope: "env:staging"
			monitor_identifier: monitor_tags: ["*"]
			schedule: {
				recurrences: [{rrule: "FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR", duration: "8h", start: "2026-12-01T20:00:00"}]
				timezone: "Europe/Dublin"
			}
			display_timezone: "Europe/Dublin"
		}
	}})
}

"refuses a recurring downtime with no recurrence": test.#ComponentRender & _downtime & {
	parameter: {scope: "env:prod", monitorTags: ["*"], schedule: "recurring", recurrences: []}
	expect: error: =~"recurrences"
}

"refuses a duration Datadog can't read": test.#ComponentRender & _downtime & {
	parameter: {scope: "env:prod", monitorTags: ["*"], schedule: "recurring", recurrences: [{rrule: "FREQ=DAILY", duration: "eight hours"}]}
	expect: error: =~#"invalid value "eight hours""#
}

"refuses a monitor ID chosen without one": test.#ComponentRender & _downtime & {
	parameter: {scope: "env:prod", monitorBy: "id"}
	expect: error: =~"monitorID"
}

"healthy once synced": test.#ComponentStatus & _downtime & {
	parameter: {scope: "env:prod", monitorTags: ["*"]}
	observed: output: status: {id: "00000000-0000-1234-0000-000000000000", syncStatus: "OK"}
	expect: {healthy: true, message: "Synced to Datadog as 00000000-0000-1234-0000-000000000000"}
}
