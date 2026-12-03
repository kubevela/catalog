import "vela/test"

_pw: {
	definition: "external-secrets/v1alpha1/password"
	context: {name: "shop-db-password", namespace: "shop"}
}

"generates a password once, into an immutable Secret, never rotated by accident": test.#ComponentRender & _pw & {
	expect: {
		outputs: generator: {
			apiVersion: "generators.external-secrets.io/v1alpha1"
			kind:       "Password"
			metadata: name: "shop-db-password"
			spec: {length: 24, noUpper: false, allowRepeat: false, encoding: "raw", secretKeys: ["password"]} @exact()
		}
		output: {
			apiVersion: "external-secrets.io/v1"
			kind:       "ExternalSecret"
			metadata: name: "shop-db-password"
			spec: {
				refreshPolicy: "CreatedOnce"
				target: {name: "shop-db-password", creationPolicy: "Owner", deletionPolicy: "Retain", immutable: true} @exact()
				dataFrom: [{sourceRef: generatorRef: {apiVersion: "generators.external-secrets.io/v1alpha1", kind: "Password", name: "shop-db-password"} @exact()}] @exact()
				refreshInterval?: _|_
				secretStoreRef?:  _|_
			} @exact()
		}
	}
}

"several keys, each its own password, with digits and symbols from a set": test.#ComponentRender & _pw & {
	parameter: {
		secretName: "shop-db"
		keys: ["password", "replication-password"]
		length:           32
		digits:           6
		symbols:          4
		symbolCharacters: "-_."
		noUpper:          true
		encoding:         "hex"
	}
	expect: {
		outputs: generator: spec: {
			length:           32
			digits:           6
			symbols:          4
			symbolCharacters: "-_."
			noUpper:          true
			encoding:         "hex"
			secretKeys: ["password", "replication-password"]
		}
		output: spec: target: name: "shop-db"
	}
}

"rotateEvery makes a new password on a timer, so the Secret can't be immutable": test.#ComponentRender & _pw & {
	parameter: rotateEvery: "720h"
	expect: output: spec: {
		refreshPolicy:   "Periodic"
		refreshInterval: "720h"
		target: {immutable?: _|_}
	}
}

"keep leaves the Secret when the component goes": test.#ComponentRender & _pw & {
	parameter: keep: true
	expect: output: spec: target: creationPolicy: "Orphan"
}

"refuses a password shorter than its digits and symbols": test.#ComponentRender & _pw & {
	parameter: {length: 8, digits: 6, symbols: 4}
	expect: error: =~"length 8 is shorter than its 6 digits and 4 symbols"
}

"refuses no keys": test.#ComponentRender & _pw & {
	parameter: keys: []
	expect: error: =~"keys"
}

"healthy once the Secret holds the password": test.#ComponentStatus & _pw & {
	observed: output: status: {
		binding: name: "shop-db-password"
		conditions: [{type: "Ready", status: "True", reason: "SecretSynced"}]
	}
	expect: {healthy: true, message: "Generated into Secret shop-db-password", details: secret: "shop-db-password"}
}

"not healthy when generating fails": test.#ComponentStatus & _pw & {
	observed: output: status: conditions: [{type: "Ready", status: "False", reason: "SecretSyncedError", message: "error processing spec.dataFrom[0].sourceRef.generatorRef"}]
	expect: {healthy: false, message: "SecretSyncedError: error processing spec.dataFrom[0].sourceRef.generatorRef"}
}
