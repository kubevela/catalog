import "vela/test"

_existing: {
	definition: "dapr/v1alpha1/existing-component"
	context: {name: "store", namespace: "shop"}
	crds: ["crds/components.yaml"]
}

_daprComponent: {
	_name:  string
	_type:  string
	_scope: [...string]
	apiVersion: "dapr.io/v1alpha1"
	kind:       "Component"
	metadata: {name: _name, namespace: "shop"}
	spec: {
		type:    _type
		version: "v1"
		metadata: [{name: "redisHost", value: "redis-master.shop.svc:6379"}]
	}
	if len(_scope) > 0 {
		scopes: _scope
	}
}

_statestore: _daprComponent & {_name: "statestore", _type: "state.redis", _scope: ["orders", "cart"]}
_events:     _daprComponent & {_name: "events", _type: "pubsub.kafka", _scope: []}

"a Component in the Application's namespace: its type, kind, version and scopes": test.#SourceExec & _existing & {
	parameter: name: "statestore"
	resources: [_statestore]
	expect: {
		output: {
			name:    "statestore"
			type:    "state.redis"
			kind:    "state-store"
			version: "v1"
			scopes: ["orders", "cart"]
		} @exact() // no metadata, so no credential the Component names passes through
		calls: "vela/kube": "#Get": [{$params: resource: {kind: "Component", metadata: {name: "statestore", namespace: "shop"}}}]
	}
}

"a Component with no scopes is for every app, so scopes is empty": test.#SourceExec & _existing & {
	parameter: name: "events"
	resources: [_events]
	expect: output: {type: "pubsub.kafka", kind: "pubsub", scopes: []}
}

"each block's prefix gives the definition's kind": test.#SourceExec & _existing & {
	parameter: name: "c"
	resources: [_daprComponent & {_name: "c", _type: "bindings.http", _scope: []}]
	expect: output: kind: "binding"
}

"a configuration store is config-store": test.#SourceExec & _existing & {
	parameter: name: "c"
	resources: [_daprComponent & {_name: "c", _type: "configuration.redis", _scope: []}]
	expect: output: kind: "config-store"
}

"a kind with no definition of its own is component": test.#SourceExec & _existing & {
	parameter: name: "c"
	resources: [_daprComponent & {_name: "c", _type: "middleware.http.ratelimit", _scope: []}]
	expect: output: {kind: "component", type: "middleware.http.ratelimit"}
}

"a Component with no version reads as v1, Dapr's default": test.#SourceExec & _existing & {
	parameter: name: "c"
	resources: [{
		apiVersion: "dapr.io/v1alpha1"
		kind:       "Component"
		metadata: {name: "c", namespace: "shop"}
		spec: {type: "secretstores.kubernetes", version: "", metadata: []}
	}]
	expect: output: {kind: "secret-store", version: "v1"}
}

"kind checks the Component is the building block the app expects": test.#SourceExec & _existing & {
	parameter: {name: "statestore", kind: "state-store"}
	resources: [_statestore]
	expect: output: kind: "state-store"
}

"a Component of another kind is refused, naming both": test.#SourceExec & _existing & {
	parameter: {name: "events", kind: "state-store"}
	resources: [_events]
	expect: error: =~"Component events in shop is a pubsub \\(pubsub.kafka\\), not a state-store"
}

"appId passes when the Component is scoped to it": test.#SourceExec & _existing & {
	parameter: {name: "statestore", appId: "orders"}
	resources: [_statestore]
	expect: output: scopes: ["orders", "cart"]
}

"appId passes for a Component with no scopes": test.#SourceExec & _existing & {
	parameter: {name: "events", appId: "orders"}
	resources: [_events]
	expect: output: name: "events"
}

"a Component scoped away from appId is refused, naming its apps": test.#SourceExec & _existing & {
	parameter: {name: "statestore", appId: "billing"}
	resources: [_statestore]
	expect: error: =~"Component statestore in shop is scoped to orders, cart: billing's sidecar won't load it"
}

"a Component that isn't there is an error naming it": test.#SourceExec & _existing & {
	parameter: name: "nope"
	resources: []
	expect: error: =~"nope"
}
