import "vela/test"

_push: {
	definition: "external-secrets/v1alpha1/push-secret"
	context: {name: "shop-db-push", namespace: "shop"}
}

"pushes a Secret's keys out to a store": test.#ComponentRender & _push & {
	parameter: {
		stores: [{name: "vault"}]
		secret: "shop-db"
		data: [{key: "password", remoteKey: "shop/db", property: "password"}]
	}
	expect: output: {
		apiVersion: "external-secrets.io/v1alpha1"
		kind:       "PushSecret"
		metadata: name: "shop-db-push"
		spec: {
			secretStoreRefs: [{name: "vault", kind: "SecretStore"}] @exact()
			selector: {secret: name: "shop-db"} @exact()
			data: [{match: {secretKey: "password", remoteRef: {remoteKey: "shop/db", property: "password"} @exact()} @exact()}] @exact()
			updatePolicy:    "Replace"
			deletionPolicy:  "None"
			refreshInterval: "1h"
		} @exact()
	}
}

"pushes the whole Secret when a key is left out, to several stores": test.#ComponentRender & _push & {
	parameter: {
		stores: [{name: "vault"}, {name: "aws", kind: "ClusterSecretStore"}]
		secret: "shop-db"
		data: [{remoteKey: "shop/db"}]
		updatePolicy:   "IfNotExists"
		deletionPolicy: "Delete"
	}
	expect: output: spec: {
		secretStoreRefs: [{name: "vault", kind: "SecretStore"}, {name: "aws", kind: "ClusterSecretStore"}]
		data: [{match: {remoteRef: remoteKey: "shop/db", secretKey?: _|_}}]
		updatePolicy:   "IfNotExists"
		deletionPolicy: "Delete"
	}
}

"pushes what a generator makes, such as a password component's": test.#ComponentRender & _push & {
	parameter: {
		stores: [{name: "vault"}]
		generator: name: "shop-db-password"
		data: [{key: "password", remoteKey: "shop/db-password"}]
	}
	expect: output: spec: selector: {generatorRef: {apiVersion: "generators.external-secrets.io/v1alpha1", kind: "Password", name: "shop-db-password"} @exact()} @exact()
}

"refuses both a Secret and a generator, or neither": test.#ComponentRender & _push & {
	parameter: {stores: [{name: "vault"}], data: [{remoteKey: "a"}]}
	expect: error: =~"push-secret pushes exactly one of secret or generator"
}

"refuses no stores": test.#ComponentRender & _push & {
	parameter: {stores: [], secret: "shop-db", data: [{remoteKey: "a"}]}
	expect: error: =~"stores"
}

"healthy once pushed": test.#ComponentStatus & _push & {
	parameter: {stores: [{name: "vault"}], secret: "shop-db", data: [{remoteKey: "shop/db"}]}
	observed: output: status: conditions: [{type: "Ready", status: "True", reason: "Synced", message: "PushSecret synced successfully"}]
	expect: {healthy: true, message: "Pushed to vault", details: {stores: "1", secret: "shop-db"}}
}

"not healthy when the store refuses it": test.#ComponentStatus & _push & {
	parameter: {stores: [{name: "vault"}], secret: "shop-db", data: [{remoteKey: "shop/db"}]}
	observed: output: status: conditions: [{type: "Ready", status: "False", reason: "Errored", message: "set secret failed: permission denied"}]
	expect: {healthy: false, message: "Errored: set secret failed: permission denied"}
}
