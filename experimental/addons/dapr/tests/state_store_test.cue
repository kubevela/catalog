import "vela/test"

_store: {
	definition: "../crates/dapr/v1alpha1/definitions/state-store"
	context: {name: "orders-state", namespace: "shop"}
}

"a Redis state store, its password from a Secret": test.#ComponentRender & _store & {
	parameter: {
		type: "redis"
		metadata: {
			redisHost: "redis-master.shop.svc:6379"
			redisPassword: {name: "redis", key: "password"}
			actorStateStore: true
			redisDB:         2
		}
		scopes: ["orders"]
	}
	expect: output: {
		apiVersion: "dapr.io/v1alpha1"
		kind:       "Component"
		metadata: name: "orders-state"
		spec: {
			type:    "state.redis"
			version: "v1"
			metadata: [
				{name: "actorStateStore", value: "true"},
				{name: "redisDB", value: "2"},
				{name: "redisHost", value: "redis-master.shop.svc:6379"},
				{name: "redisPassword", secretKeyRef: {name: "redis", key: "password"}},
			]
		} @exact()
		scopes: ["orders"]
		auth?: _|_
	}
}

"refuses a password written inline, without echoing it": test.#ComponentRender & _store & {
	parameter: {type: "redis", metadata: {redisHost: "redis:6379", redisPassword: "hunter2"}}
	expect: error: =~"redisPassword"
}

"refuses a Redis store without its host": test.#ComponentRender & _store & {
	parameter: {type: "redis", metadata: {}}
	expect: error: =~"redisHost"
}

"refuses metadata the store doesn't read": test.#ComponentRender & _store & {
	parameter: {type: "redis", metadata: {redisHost: "redis:6379", redisHots: "typo"}}
	expect: error: =~"redisHots"
}

"refuses a value outside the field's choices": test.#ComponentRender & _store & {
	parameter: {type: "redis", metadata: {redisHost: "redis:6379", redisType: "sharded"}}
	expect: error: =~"sharded"
}

"a store with two versions takes the newest by default": test.#ComponentRender & _store & {
	parameter: {type: "postgresql", metadata: connectionString: {name: "pg", key: "dsn"}}
	expect: output: spec: {type: "state.postgresql", version: "v2"}
}

"version picks the older one": test.#ComponentRender & _store & {
	parameter: {type: "postgresql", version: "v1", metadata: connectionString: {name: "pg", key: "dsn"}}
	expect: output: spec: {type: "state.postgresql", version: "v1"}
}

"refuses a version the store doesn't have": test.#ComponentRender & _store & {
	parameter: {type: "redis", version: "v2", metadata: redisHost: "redis:6379"}
	expect: error: =~"state\\.redis has no version v2: it has v1"
}

"any field may come from a secret, and secrets from a secret store": test.#ComponentRender & _store & {
	parameter: {
		type: "redis"
		metadata: redisHost: "redis:6379"
		secretRefs: redisUsername: {name: "redis", key: "username"}
		secretStore: "vault"
	}
	expect: output: {
		spec: metadata: [{name: "redisHost", value: "redis:6379"}, {name: "redisUsername", secretKeyRef: {name: "redis", key: "username"}}]
		auth: secretStore: "vault"
	}
}

"refuses a field given both inline and from a secret": test.#ComponentRender & _store & {
	parameter: {type: "redis", metadata: {redisHost: "redis:6379", redisUsername: "app"}, secretRefs: redisUsername: {name: "redis", key: "username"}}
	expect: error: =~"redisUsername is given in both metadata and secretRefs: give it once"
}

"initTimeout and ignoreErrors": test.#ComponentRender & _store & {
	parameter: {type: "in-memory", initTimeout: "30s", ignoreErrors: true}
	expect: output: spec: {type: "state.in-memory", initTimeout: "30s", ignoreErrors: true, metadata: []}
}

"refuses a store components-contrib has only as alpha": test.#ComponentRender & _store & {
	parameter: {type: "coherence", metadata: {}}
	expect: error: =~"coherence"
}

"healthy once it exists, naming the type and the apps": test.#ComponentStatus & _store & {
	parameter: {type: "redis", metadata: redisHost: "redis:6379", scopes: ["orders", "billing"]}
	expect: {
		healthy: true
		message: "state.redis v1, for orders, billing. Sidecars load it when they start"
		details: {type: "state.redis", version: "v1", scopes: "orders,billing"}
	}
}

"a store for every app says so": test.#ComponentStatus & _store & {
	parameter: {type: "in-memory", secretStore: "vault"}
	expect: {
		message: "state.in-memory v1, for every app in the namespace. Sidecars load it when they start"
		details: {secretStore: "vault", scopes?: _|_}
	}
}
