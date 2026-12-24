import (
	"encoding/json"
	"vela/test"
)

_catalog: {
	definition: "datadog-operator/v1alpha1/catalog"
	context: {name: "shop", namespace: "shop"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "shop"}
}

"registers the component as a service in the Software Catalog, named after it": test.#TraitRender & _catalog & {
	parameter: owner: "shop-team"
	expect: outputs: catalog: {
		apiVersion: "datadoghq.com/v1alpha1"
		kind:       "DatadogGenericResource"
		metadata: name: "shop-catalog"
		spec: {
			type: "software_catalog_entity"
			jsonSpec: json.Marshal({
				apiVersion: "v3"
				kind:       "service"
				metadata: {name: "shop", owner: "shop-team"}
			})
		} @exact()
	}
}

"every field people set, in the entity's own shape": test.#TraitRender & _catalog & {
	parameter: {
		name:        "storefront"
		displayName: "Storefront"
		description: "Sells things"
		owner:       "shop-team"
		tags: ["env:prod"]
		links: [{name: "Runbook", type: "runbook", url: "https://wiki.example.com/shop"}]
		contacts: [{type: "slack", contact: "https://example.slack.com/archives/C123"}]
		type:      "web"
		tier:      "1"
		lifecycle: "production"
		languages: ["java"]
		dependsOn: ["service:payments", "datastore:shop-db"]
		componentOf: ["system:commerce"]
	}
	expect: outputs: catalog: spec: jsonSpec: json.Marshal({
		apiVersion: "v3"
		kind:       "service"
		metadata: {
			name:        "storefront"
			displayName: "Storefront"
			description: "Sells things"
			owner:       "shop-team"
			tags: ["env:prod"]
			links: [{name: "Runbook", type: "runbook", url: "https://wiki.example.com/shop"}]
			contacts: [{type: "slack", contact: "https://example.slack.com/archives/C123"}]
		}
		spec: {
			type:      "web"
			tier:      "1"
			lifecycle: "production"
			languages: ["java"]
			dependsOn: ["service:payments", "datastore:shop-db"]
			componentOf: ["system:commerce"]
		}
	})
}

"refuses a link with no URL": test.#TraitRender & _catalog & {
	parameter: links: [{name: "Runbook"}]
	expect: error: =~"url"
}

"healthy once synced": test.#TraitStatus & _catalog & {
	observed: outputs: catalog: status: {id: "service:default/shop", syncStatus: "OK"}
	expect: {healthy: true, message: "Synced to Datadog as service:default/shop"}
}
