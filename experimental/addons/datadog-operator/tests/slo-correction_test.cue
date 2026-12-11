import (
	"encoding/json"
	"vela/test"
)

_correction: {
	definition: "datadog-operator/v1alpha1/slo-correction"
	context: {name: "shop-release", namespace: "shop"}
}

"leaves a one-off window out of an SLO": test.#ComponentRender & _correction & {
	parameter: {sloID: "abc123", category: "Deployment", start: 1796000000, end: 1796003600, description: "1.5 release"}
	expect: output: {
		apiVersion: "datadoghq.com/v1alpha1"
		kind:       "DatadogGenericResource"
		metadata: name: "shop-release"
		spec: {
			type: "slo_correction"
			jsonSpec: json.Marshal({data: {
				type: "correction"
				attributes: {
					slo_id:      "abc123"
					category:    "Deployment"
					start:       1796000000
					end:         1796003600
					description: "1.5 release"
				}
			}})
		} @exact()
	}
}

"a recurring window, its length in seconds, in a timezone": test.#ComponentRender & _correction & {
	parameter: {
		sloID:    "abc123"
		category: "Outside Business Hours"
		start:    1796000000
		schedule: "recurring"
		rrule:    "FREQ=DAILY;INTERVAL=1"
		duration: 28800
		timezone: "Europe/Dublin"
	}
	expect: output: spec: jsonSpec: json.Marshal({data: {
		type: "correction"
		attributes: {
			slo_id:   "abc123"
			category: "Outside Business Hours"
			start:    1796000000
			rrule:    "FREQ=DAILY;INTERVAL=1"
			duration: 28800
			timezone: "Europe/Dublin"
		}
	}})
}

"refuses a category Datadog doesn't have": test.#ComponentRender & _correction & {
	parameter: {sloID: "abc123", category: "Incident", start: 1796000000, end: 1796003600}
	expect: error: =~"Incident"
}

"refuses a one-off window with no end": test.#ComponentRender & _correction & {
	parameter: {sloID: "abc123", category: "Other", start: 1796000000}
	expect: error: =~"end"
}

"refuses an end before the start": test.#ComponentRender & _correction & {
	parameter: {sloID: "abc123", category: "Other", start: 1796003600, end: 1796000000}
	expect: error: =~"end 1796000000 is before start 1796003600"
}

"healthy once synced": test.#ComponentStatus & _correction & {
	parameter: {sloID: "abc123", category: "Other", start: 1796000000, end: 1796003600}
	observed: output: status: {id: "corr-1", syncStatus: "OK"}
	expect: {healthy: true, message: "Synced to Datadog as corr-1"}
}
