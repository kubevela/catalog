import (
	"regexp"
	"strings"
)

subscription: {
	type:        "trait"
	alias:       "Dapr Subscription"
	description: "Subscribes the component's app to a topic on a Dapr pub/sub, through a Subscription scoped to its app id: Dapr delivers each message to the app's route, chosen by rules on the message, and failed ones to a dead letter topic."
	attributes: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps"]
		podDisruptive: false
		status: {
			// A Subscription carries no status: the app's sidecar reads it when it starts.
			customStatus: #"""
				_s: *context.outputs.subscription.spec | {}
				_r: *_s.routes | {}
				message: [
					if _r.default != _|_ {"Delivers \(*_s.topic | "") from \(*_s.pubsubname | "") to \(_r.default)"},
					"Delivers \(*_s.topic | "") from \(*_s.pubsubname | "") by its rules",
				][0]
				"""#
			details: #"""
				$s: *context.outputs.subscription.spec | {}
				pubsub: *$s.pubsubname | ""
				topic:  *$s.topic | ""
				if $s.deadLetterTopic != _|_ {deadLetterTopic: $s.deadLetterTopic}
				"""#
		}
	}
}

template: {
	_appId: *parameter.appId | context.name
	// Named for the component and the topic, so one component can subscribe to several topics, a trait each.
	_name: [if parameter.name != _|_ {parameter.name}, strings.Trim(regexp.ReplaceAll("[^a-z0-9-]+", strings.ToLower("\(context.name)-\(parameter.topic)"), "-"), "-")][0]

	outputs: subscription: {
		apiVersion: "dapr.io/v2alpha1"
		kind:       "Subscription"
		metadata: name: _name
		spec: {
			pubsubname: parameter.pubsub
			topic:      parameter.topic
			routes: {
				if parameter.route != _|_ {default: parameter.route}
				if parameter.rules != _|_ {rules: [for r in parameter.rules {match: r.match, path: r.path}]}
			}
			if parameter.deadLetterTopic != _|_ {deadLetterTopic: parameter.deadLetterTopic}
			if parameter.bulkSubscribe != _|_ {
				bulkSubscribe: {
					enabled: true
					if parameter.bulkSubscribe.maxMessagesCount != _|_ {maxMessagesCount: parameter.bulkSubscribe.maxMessagesCount}
					if parameter.bulkSubscribe.maxAwaitDurationMs != _|_ {maxAwaitDurationMs: parameter.bulkSubscribe.maxAwaitDurationMs}
				}
			}
			if parameter.metadata != _|_ {metadata: parameter.metadata}
		}
		scopes: [_appId]
	}

	errs: [
		if parameter.route == _|_ if parameter.rules == _|_ {
			"a subscription needs a route, a rule, or both: Dapr delivers a message no rule matches to route"
		},
		if parameter.name == _|_ if len(_name) > 253 {
			"the component and topic make a Subscription name over 253 characters: set name"
		},
	]

	parameter: {
		// +usage=The pub/sub Component to subscribe through, such as a dapr/v1alpha1/pubsub component's name
		// +ui:label=Pub/Sub
		// +ui:placeholder=orders-pubsub
		pubsub: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The topic
		// +ui:label=Topic
		// +ui:placeholder=orders
		topic: string & !=""
		// +usage=The app's path Dapr delivers messages to that no rule matches, such as /orders
		// +ui:label=Route
		// +ui:placeholder=/orders
		route?: =~"^/"
		// +usage=Rules sending a message to another path, by a CEL expression on its CloudEvent, the first match winning, such as event.type == "order.created"
		// +ui:label=Rules
		// +ui:itemLabel=path
		rules?: [...{
			// +usage=A CEL expression on the message's CloudEvent, such as event.type == "order.created"
			// +ui:label=Match
			match: string & !=""
			// +usage=The app's path for a message that matches
			// +ui:label=Path
			path: =~"^/"
		}]
		// +usage=A topic Dapr sends messages the app fails to process to, after its retries run out
		// +ui:label=Dead Letter Topic
		deadLetterTopic?: string & !=""
		// +usage=Deliver messages to the app in batches. Needs a broker that supports bulk subscribe
		// +ui:advanced
		// +ui:label=Bulk Subscribe
		bulkSubscribe?: {
			// +usage=Most messages in one batch. Default: Dapr's, 100
			// +ui:label=Max Messages
			maxMessagesCount?: int & >=1
			// +usage=Longest Dapr waits to fill a batch, in milliseconds. Default: Dapr's, 1000
			// +ui:label=Max Await (ms)
			maxAwaitDurationMs?: int & >=1
		}
		// +usage=The subscribing app's id, as its sidecar trait gives it. Default: the component's name, as the sidecar trait's is
		// +ui:advanced
		// +ui:label=App ID
		appId?: =~"^[a-zA-Z0-9]([-._a-zA-Z0-9]*[a-zA-Z0-9])?$"
		// +usage=The Subscription's name. Default: the component's name and the topic
		// +ui:advanced
		// +ui:label=Name
		name?: =~"^[a-z0-9]([-.a-z0-9]*[a-z0-9])?$"
		// +usage=Metadata for the broker, such as rawPayload: "true"
		// +ui:advanced
		// +ui:label=Metadata
		metadata?: [string]: string
	}
}
