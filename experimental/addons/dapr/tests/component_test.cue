import "vela/test"

_component: {
	definition: "../crates/dapr/v1alpha1/definitions/component"
	context: {name: "limits", namespace: "shop"}
}

"rate limiting middleware": test.#ComponentRender & _component & {
	parameter: {type: "middleware.http.ratelimit", metadata: maxRequestsPerSecond: 10}
	expect: output: spec: {type: "middleware.http.ratelimit", version: "v1", metadata: [{name: "maxRequestsPerSecond", value: "10"}]}
}

"an alpha component through type other, its metadata checked against the schema": test.#ComponentRender & _component & {
	parameter: {
		type:      "other"
		otherType: "lock.redis"
		metadata: {redisHost: "redis:6379", redisPassword: {name: "redis", key: "password"}}
	}
	expect: output: spec: {
		type:    "lock.redis"
		version: "v1"
		metadata: [{name: "redisHost", value: "redis:6379"}, {name: "redisPassword", secretKeyRef: {name: "redis", key: "password"}}]
	}
}

"refuses type other without otherType": test.#ComponentRender & _component & {
	parameter: type: "other"
	expect: error:   =~"type other needs otherType"
}

"refuses an otherType that isn't an alpha component": test.#ComponentRender & _component & {
	parameter: {type: "other", otherType: "state.redis"}
	expect: error: =~"state\\.redis isn't an alpha component components-contrib describes"
}

"refuses an alpha component's metadata it doesn't read": test.#ComponentRender & _component & {
	parameter: {type: "other", otherType: "lock.redis", metadata: {redisHost: "redis:6379", nope: "x"}}
	expect: error: =~"lock\\.redis v1 has no metadata nope"
}

"refuses an alpha component without what it needs": test.#ComponentRender & _component & {
	parameter: {type: "other", otherType: "lock.redis", metadata: {}}
	expect: error: =~"lock\\.redis v1 needs metadata redisHost"
}

"refuses an alpha component's credential written inline": test.#ComponentRender & _component & {
	parameter: {type: "other", otherType: "lock.redis", metadata: {redisHost: "redis:6379", redisPassword: "hunter2"}}
	expect: error: =~"redisPassword of lock\\.redis holds a credential: give it as a secret reference"
}

"a required field may come from secretRefs": test.#ComponentRender & _component & {
	parameter: {type: "other", otherType: "lock.redis", secretRefs: redisHost: {name: "redis", key: "host"}}
	expect: output: spec: metadata: [{name: "redisHost", secretKeyRef: {name: "redis", key: "host"}}]
}

"refuses otherType beside a typed component": test.#ComponentRender & _component & {
	parameter: {type: "middleware.http.ratelimit", otherType: "lock.redis"}
	expect: error: =~"otherType names a type only for type other"
}

"refuses a version an alpha component doesn't have": test.#ComponentRender & _component & {
	parameter: {type: "other", otherType: "lock.redis", version: "v9", metadata: redisHost: "redis:6379"}
	expect: error: =~"lock\\.redis has no version v9: it has v1"
}
