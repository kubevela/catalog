import "vela/test"

_es: {
	secretSource: "external-secrets"
	secretStore: name: "platform"
	adminCredentials: key: "widget/admin"
}

"config renders no ExternalSecret and needs no external-secrets addon": test.#AddonRender & {
	addon: ".."
	expect: {
		components: {
			widget: {
				dependsOn?: _|_
				properties: objects: [{data: {adminUsername: "admin", existingSecret?: _|_}}]
			}
			"widget-admin-secret-source"?: _|_
		}
		plan: {
			scenarios: "external-secrets": false
			dependencies?: _|_
		}
	}
}

"external-secrets keeps the chart's Secret from the store, before the chart": test.#AddonRender & {
	addon: ".."
	parameter: _es
	expect: {
		components: {
			widget: {
				dependsOn: ["widget-admin-secret-source"] @exact()
				properties: objects: [{data: existingSecret: "widget-admin"}]
			}
			"widget-admin-secret-source": {
				type: "k8s-objects"
				properties: objects: [{
					apiVersion: "external-secrets.io/v1"
					kind:       "ExternalSecret"
					metadata: {name: "widget-admin", namespace: "widget-system"}
					spec: {
						secretStoreRef: {name: "platform", kind: "ClusterSecretStore"} @exact()
						refreshInterval: "1h"
						target: {
							name:           "widget-admin"
							creationPolicy: "Owner"
							template: {type: "Opaque", metadata: labels: {"app.kubernetes.io/part-of": "widget"} @exact()}
						}
						data: [
							{secretKey: "username", remoteRef: {key: "widget/admin", property: "username"} @exact()},
							{secretKey: "password", remoteRef: {key: "widget/admin", property: "password"} @exact()},
						] @exact()
					}
				}] @exact()
			}
		}
		plan: {
			scenarios: "external-secrets": true
			dependencies: [{name: "external-secrets", version: ">=1.0.0"}] @contains()
		}
	}
}

"a SecretStore in the namespace, read every 15 minutes, with properties of its own": test.#AddonRender & {
	addon: ".."
	parameter: _es & {
		secretStore: {kind: "SecretStore", refreshInterval: "15m"}
		adminCredentials: {usernameProperty: "user", passwordProperty: "pass"}
	}
	expect: components: "widget-admin-secret-source": properties: objects: [{spec: {
		secretStoreRef: {name: "platform", kind: "SecretStore"}
		refreshInterval: "15m"
		data: [{remoteRef: property: "user"}, {remoteRef: property: "pass"}]
	}}]
}

"refuses external-secrets without a store": test.#AddonRender & {
	addon: ".."
	parameter: {secretSource: "external-secrets", adminCredentials: key: "widget/admin"}
	expect: error: =~"secretStore"
}

"refuses a refresh interval that isn't a duration": test.#AddonRender & {
	addon: ".."
	parameter: _es & {secretStore: refreshInterval: "hourly"}
	expect: error: =~"refreshInterval"
}
