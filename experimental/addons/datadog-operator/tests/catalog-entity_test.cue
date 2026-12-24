import (
	"encoding/json"
	"vela/test"
)

_entity: {
	definition: "datadog-operator/v1alpha1/catalog-entity"
	context: {name: "commerce", namespace: "shop"}
}

"a system and the components it holds": test.#ComponentRender & _entity & {
	parameter: {kind: "system", owner: "shop-team", components: ["service:shop", "service:payments"]}
	expect: output: {
		apiVersion: "datadoghq.com/v1alpha1"
		kind:       "DatadogGenericResource"
		metadata: name: "commerce"
		spec: {
			type: "software_catalog_entity"
			jsonSpec: json.Marshal({
				apiVersion: "v3"
				kind:       "system"
				metadata: {name: "commerce", owner: "shop-team"}
				spec: components: ["service:shop", "service:payments"]
			})
		} @exact()
	}
}

"a datastore, part of a system": test.#ComponentRender & _entity & {
	parameter: {kind: "datastore", name: "shop-db", type: "postgres", tier: "1", componentOf: ["system:commerce"]}
	expect: output: spec: jsonSpec: json.Marshal({
		apiVersion: "v3"
		kind:       "datastore"
		metadata: name: "shop-db"
		spec: {
			type: "postgres"
			tier: "1"
			componentOf: ["system:commerce"]
		}
	})
}

"a queue": test.#ComponentRender & _entity & {
	parameter: {kind: "queue", name: "orders", type: "kafka", lifecycle: "production"}
	expect: output: spec: jsonSpec: json.Marshal({
		apiVersion: "v3"
		kind:       "queue"
		metadata: name: "orders"
		spec: {
			type:      "kafka"
			lifecycle: "production"
		}
	})
}

"an API and the services that implement it": test.#ComponentRender & _entity & {
	parameter: {kind: "api", name: "payments-api", type: "openapi", implementedBy: ["service:payments"], description: "Takes payments"}
	expect: output: spec: jsonSpec: json.Marshal({
		apiVersion: "v3"
		kind:       "api"
		metadata: {name: "payments-api", description: "Takes payments"}
		spec: {
			type: "openapi"
			implementedBy: ["service:payments"]
		}
	})
}

"refuses a service, which the catalog trait registers": test.#ComponentRender & _entity & {
	parameter: kind: "service"
	expect: error:   =~"service"
}

"refuses components on anything but a system": test.#ComponentRender & _entity & {
	parameter: {kind: "queue", components: ["service:shop"]}
	expect: error: =~"components"
}

"healthy once synced": test.#ComponentStatus & _entity & {
	parameter: kind: "system"
	observed: output: status: {id: "system:default/commerce", syncStatus: "OK"}
	expect: {healthy: true, message: "Synced to Datadog as system:default/commerce"}
}
