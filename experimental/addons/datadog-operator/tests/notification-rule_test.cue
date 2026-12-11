import (
	"encoding/json"
	"vela/test"
)

_rule: {
	definition: "datadog-operator/v1alpha1/notification-rule"
	context: {name: "shop-alerts", namespace: "shop"}
}

"sends every alert of monitors with these tags to these recipients": test.#ComponentRender & _rule & {
	parameter: {tags: ["team:shop", "env:prod"], recipients: ["slack-shop-alerts", "pagerduty-shop"]}
	expect: output: {
		apiVersion: "datadoghq.com/v1alpha1"
		kind:       "DatadogGenericResource"
		metadata: name: "shop-alerts"
		spec: {
			type: "monitor_notification_rule"
			jsonSpec: json.Marshal({data: {
				type: "monitor-notification-rule"
				attributes: {
					name: "shop-alerts"
					filter: tags: ["team:shop", "env:prod"]
					recipients: ["slack-shop-alerts", "pagerduty-shop"]
				}
			}})
		} @exact()
	}
}

"a name of its own": test.#ComponentRender & _rule & {
	parameter: {name: "Shop on-call", tags: ["team:shop"], recipients: ["pagerduty-shop"]}
	expect: output: spec: jsonSpec: json.Marshal({data: {
		type: "monitor-notification-rule"
		attributes: {
			name: "Shop on-call"
			filter: tags: ["team:shop"]
			recipients: ["pagerduty-shop"]
		}
	}})
}

"refuses a tag that is not key:value": test.#ComponentRender & _rule & {
	parameter: {tags: ["shop"], recipients: ["pagerduty-shop"]}
	expect: error: =~#"invalid value "shop""#
}

"refuses a rule with no recipients": test.#ComponentRender & _rule & {
	parameter: {tags: ["team:shop"], recipients: []}
	expect: error: =~"recipients"
}

"healthy once synced": test.#ComponentStatus & _rule & {
	parameter: {tags: ["team:shop"], recipients: ["pagerduty-shop"]}
	observed: output: status: {id: "rule-1", syncStatus: "OK"}
	expect: {healthy: true, message: "Synced to Datadog as rule-1"}
}
