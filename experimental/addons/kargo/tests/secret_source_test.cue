import "vela/test"

_es: {
	secretSource: "external-secrets"
	secretStore: name: "platform"
	adminCredentials: key: "kargo/admin"
}

_adminES: {
	apiVersion: "external-secrets.io/v1"
	kind:       "ExternalSecret"
	metadata: {name: "kargo-admin", namespace: "kargo"}
	spec: {
		secretStoreRef: {name: "platform", kind: "ClusterSecretStore"} @exact()
		refreshInterval: "1h"
		target: {name: "kargo-admin", creationPolicy: "Owner", template: type: "Opaque"}
		data: [
			{secretKey: "ADMIN_ACCOUNT_PASSWORD_HASH", remoteRef: {key: "kargo/admin", property: "passwordHash"} @exact()},
			{secretKey: "ADMIN_ACCOUNT_TOKEN_SIGNING_KEY", remoteRef: {key: "kargo/admin", property: "tokenSigningKey"} @exact()},
		] @exact()
	}
}

"inline copies the admin Config and needs no external-secrets addon": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "kargo-admin-copy-access": type: "k8s-objects"
		plan: scenarios: "external-secrets": false
	}
}

"external-secrets keeps the admin Secret from the store, in with the chart, with no copy Job": test.#AddonRender & {
	addon: ".."
	parameter: _es
	expect: {
		components: {
			kargo: properties: values: {
				api: secret: name: "kargo-admin"
				extraObjects: [_adminES] @exact()
			}
			"kargo-admin-copy-access"?: _|_
			"kargo-admin-secret-source"?: _|_
		}
		application: spec: components: [{type: "task"}] @contains() @not()
		plan: {
			scenarios: "external-secrets": true
			dependencies: [{name: "external-secrets", version: ">=1.0.0"}] @contains()
		}
	}
}

"another adminSecret and properties of its own": test.#AddonRender & {
	addon: ".."
	parameter: {
		secretSource: "external-secrets"
		secretStore: {name: "platform", kind: "SecretStore", refreshInterval: "15m"}
		adminSecret: "kargo-admin-2026"
		adminCredentials: {key: "kargo", passwordHashProperty: "hash", tokenSigningKeyProperty: "signing"}
	}
	expect: components: kargo: properties: values: {
		api: secret: name: "kargo-admin-2026"
		extraObjects: [{
			metadata: name: "kargo-admin-2026"
			spec: {
				secretStoreRef: kind: "SecretStore"
				refreshInterval: "15m"
				target: name: "kargo-admin-2026"
				data: [{remoteRef: property: "hash"}, {remoteRef: property: "signing"}]
			}
		}] @exact()
	}
}

"flux carries the ExternalSecret in the HelmRelease's values": test.#AddonRender & {
	addon: ".."
	parameter: _es & {installWith: "flux"}
	expect: {
		components: kargo: properties: objects: [_, {kind: "HelmRelease", spec: values: extraObjects: [_adminES] @exact()}]
		components: "kargo-admin-copy-access"?: _|_
	}
}

"argo carries the ExternalSecret in the Application's values": test.#AddonRender & {
	addon: ".."
	parameter: _es & {installWith: "argo"}
	expect: components: kargo: properties: objects: [{
		kind: "Application"
		spec: source: helm: values: =~"kind: ExternalSecret"
	}]
}

"adminAccount false makes no ExternalSecret and needs no admin credentials": test.#AddonRender & {
	addon: ".."
	parameter: {secretSource: "external-secrets", secretStore: name: "platform", adminAccount: false}
	expect: components: kargo: properties: values: extraObjects?: _|_
}

"refuses external-secrets without the admin credentials' key": test.#AddonRender & {
	addon: ".."
	parameter: {secretSource: "external-secrets", secretStore: name: "platform"}
	expect: error: =~"ADMIN_ACCOUNT_PASSWORD_HASH.key: cannot convert incomplete"
}

"refuses external-secrets without a store": test.#AddonRender & {
	addon: ".."
	parameter: {secretSource: "external-secrets", adminCredentials: key: "kargo/admin"}
	expect: error: =~"secretStore"
}
