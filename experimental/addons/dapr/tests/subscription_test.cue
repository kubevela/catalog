import "vela/test"

_sub: {
	definition: "../crates/dapr/v1alpha1/definitions/subscription"
	context: {name: "orders", namespace: "shop"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "orders"}
}

"a subscription delivering a topic to one route, scoped to the app": test.#TraitRender & _sub & {
	parameter: {pubsub: "events", topic: "orders", route: "/orders"}
	expect: outputs: subscription: {
		apiVersion: "dapr.io/v2alpha1"
		kind:       "Subscription"
		metadata: name: "orders-orders"
		spec: {pubsubname: "events", topic: "orders", routes: {default: "/orders"} @exact()} @exact()
		scopes: ["orders"]
	}
}

"rules route by the message, falling back to the route, failures to a dead letter topic": test.#TraitRender & _sub & {
	parameter: {
		pubsub: "events"
		topic:  "Orders.Created"
		route:  "/orders"
		rules: [{match: "event.type == \"order.priority\"", path: "/priority"}]
		deadLetterTopic: "orders-failed"
		appId:           "orders-api"
	}
	expect: outputs: subscription: {
		metadata: name: "orders-orders-created"
		spec: {
			routes: {default: "/orders", rules: [{match: "event.type == \"order.priority\"", path: "/priority"}]}
			deadLetterTopic: "orders-failed"
		}
		scopes: ["orders-api"]
	}
}

"bulk delivery and broker metadata": test.#TraitRender & _sub & {
	parameter: {pubsub: "events", topic: "orders", route: "/orders", name: "orders-bulk", bulkSubscribe: maxMessagesCount: 50, metadata: rawPayload: "true"}
	expect: outputs: subscription: {
		metadata: name: "orders-bulk"
		spec: {
			bulkSubscribe: {enabled: true, maxMessagesCount: 50} @exact()
			metadata: rawPayload: "true"
		}
	}
}

"refuses a subscription with nowhere to deliver": test.#TraitRender & _sub & {
	parameter: {pubsub: "events", topic: "orders"}
	expect: error: =~"a subscription needs a route, a rule, or both"
}

"refuses a route that isn't a path": test.#TraitRender & _sub & {
	parameter: {pubsub: "events", topic: "orders", route: "orders"}
	expect: error: =~"orders"
}

"the status names the topic, the pub/sub and the route": test.#TraitStatus & _sub & {
	parameter: {pubsub: "events", topic: "orders", route: "/orders", deadLetterTopic: "orders-failed"}
	expect: {
		message: "Delivers orders from events to /orders"
		details: {pubsub: "events", topic: "orders", deadLetterTopic: "orders-failed"}
	}
}

"the status of rules alone": test.#TraitStatus & _sub & {
	parameter: {pubsub: "events", topic: "orders", rules: [{match: "true", path: "/all"}]}
	expect: message: "Delivers orders from events by its rules"
}
