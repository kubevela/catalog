import ( "vela/test"

	// pubsub, binding, secret-store and config-store are made from the same template as state-store, whose own tests
	// cover it: each here renders its kind's type and a typed field.
)

"a Kafka pub/sub, its SASL password from a Secret": test.#ComponentRender & {
	definition: "../crates/dapr/v1alpha1/definitions/pubsub"
	context: name: "events"
	parameter: {
		type: "kafka"
		metadata: {
			brokers:      "kafka.shop.svc:9092"
			authType:     "password"
			saslUsername: "app"
			saslPassword: {name: "kafka", key: "password"}
		}
	}
	expect: output: spec: {
		type: "pubsub.kafka"
		metadata: [
			{name: "authType", value: "password"},
			{name: "brokers", value: "kafka.shop.svc:9092"},
			{name: "saslPassword", secretKeyRef: {name: "kafka", key: "password"}},
			{name: "saslUsername", value: "app"},
		]
	}
}

"refuses a Kafka pub/sub without its brokers": test.#ComponentRender & {
	definition: "../crates/dapr/v1alpha1/definitions/pubsub"
	context: name: "events"
	parameter: {type: "kafka", metadata: authType: "none"}
	expect: error: =~"brokers"
}

"a cron input binding": test.#ComponentRender & {
	definition: "../crates/dapr/v1alpha1/definitions/binding"
	context: name: "nightly"
	parameter: {type: "cron", metadata: {schedule: "@daily", route: "/nightly"}}
	expect: output: spec: {
		type: "bindings.cron"
		metadata: [{name: "route", value: "/nightly"}, {name: "schedule", value: "@daily"}]
	}
}

"a Kubernetes secret store, which takes no metadata": test.#ComponentRender & {
	definition: "../crates/dapr/v1alpha1/definitions/secret-store"
	context: name:   "secrets"
	parameter: type: "kubernetes"
	expect: output: spec: {type: "secretstores.kubernetes", version: "v1", metadata: []}
}

"refuses metadata on a secret store that reads none": test.#ComponentRender & {
	definition: "../crates/dapr/v1alpha1/definitions/secret-store"
	context: name: "secrets"
	parameter: {type: "kubernetes", metadata: namespace: "other"}
	expect: error: =~"namespace"
}

"a Vault secret store, its token from a Secret": test.#ComponentRender & {
	definition: "../crates/dapr/v1alpha1/definitions/secret-store"
	context: name: "vault"
	parameter: {type: "hashicorp.vault", metadata: {vaultAddr: "https://vault.example.com:8200", vaultToken: {name: "vault", key: "token"}}}
	expect: output: spec: {
		type: "secretstores.hashicorp.vault"
		metadata: [{name: "vaultAddr", value: "https://vault.example.com:8200"}, {name: "vaultToken", secretKeyRef: {name: "vault", key: "token"}}]
	}
}

"a Redis configuration store": test.#ComponentRender & {
	definition: "../crates/dapr/v1alpha1/definitions/config-store"
	context: name: "flags"
	parameter: {type: "redis", metadata: redisHost: "redis:6379"}
	expect: output: spec: {type: "configuration.redis", metadata: [{name: "redisHost", value: "redis:6379"}]}
}
