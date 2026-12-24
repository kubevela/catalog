import ( "vela/test"

	// 1.0.0's four traits ship as released: the same parameters, rendering what 1.0.0 did.
)

_deploy: {
	context: {name: "shop", namespace: "default"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "shop"}
}

"dapr-publish-injection gives the pods a sidecar under the component's name": test.#TraitRender & _deploy & {
	definition: "../definitions/dapr-publish-injection"
	parameter: {}
	expect: output: spec: template: metadata: {
		annotations: {"dapr.io/enabled": "true", "dapr.io/app-id": "shop"} @exact()
	}
}

"dapr-subscribe-injection adds the app's port": test.#TraitRender & _deploy & {
	definition: "../definitions/dapr-subscribe-injection"
	parameter: port: "3000"
	expect: output: spec: template: metadata: {
		annotations: {"dapr.io/enabled": "true", "dapr.io/app-id": "shop", "dapr.io/app-port": "3000"} @exact()
	}
}

"dapr-publish-message-broker renders a Component as 1.0.0 did": test.#TraitRender & _deploy & {
	definition: "../definitions/dapr-publish-message-broker"
	parameter: {
		name:    "pubsub"
		type:    "pubsub.redis"
		version: "v1"
		metadata: [{name: "redisHost", value: "redis-master:6379"}, {name: "redisPassword", secretKeyRef: {name: "redis", key: "redis-password"}}]
	}
	expect: outputs: daprComponent: {
		apiVersion: "dapr.io/v1alpha1"
		kind:       "Component"
		metadata: {name: "pubsub", namespace: "default"}
		spec: {
			type:    "pubsub.redis"
			version: "v1"
			metadata: [{name: "redisHost", value: "redis-master:6379"}, {name: "redisPassword", secretKeyRef: {name: "redis", key: "redis-password"}}]
		} @exact()
	}
}

"dapr-subscription renders a v1alpha1 Subscription as 1.0.0 did": test.#TraitRender & _deploy & {
	definition: "../definitions/dapr-subscription"
	parameter: {topic: "orders", route: "/orders", pubsubname: "pubsub"}
	expect: outputs: daprSubscription: {
		apiVersion: "dapr.io/v1alpha1"
		kind:       "Subscription"
		metadata: {name: "shop", namespace: "default"}
		spec: {topic: "orders", route: "/orders", pubsubname: "pubsub"} @exact()
		scopes: ["shop"]
	}
}

"dapr-subscription says where it delivers": test.#TraitStatus & _deploy & {
	definition: "../definitions/dapr-subscription"
	parameter: {topic: "orders", route: "/orders", pubsubname: "pubsub"}
	expect: message: "Delivers orders from pubsub to /orders"
}

"dapr-publish-message-broker names the Component": test.#TraitStatus & _deploy & {
	definition: "../definitions/dapr-publish-message-broker"
	parameter: {name: "pubsub", type: "pubsub.redis", version: "v1", metadata: []}
	expect: message: "Dapr Component pubsub, pubsub.redis v1"
}
