// Each case renders the YAML its docs page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"strings"
	"vela/test"
)

_guidePage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: hello-dapr
	  namespace: default
	spec:
	  components:
	    - name: statestore
	      type: dapr/v1alpha1/state-store
	      properties:
	        type: redis
	        metadata:
	          redisHost: redis-master.default.svc:6379
	          redisPassword:
	            name: redis
	            key: redis-password
	    - name: nodeapp
	      type: webservice
	      properties:
	        image: ghcr.io/dapr/samples/hello-k8s-node:latest
	        ports:
	          - port: 3000
	            expose: true
	      traits:
	        - type: dapr/v1alpha1/sidecar
	          properties:
	            appPort: 3000
	"""#)

_state_storePage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: orders-state
	  namespace: shop
	spec:
	  components:
	    - name: statestore
	      type: dapr/v1alpha1/state-store
	      properties:
	        type: redis
	        metadata:
	          redisHost: redis-master.shop.svc:6379
	          redisPassword:
	            name: redis
	            key: redis-password
	          actorStateStore: true
	        scopes:
	          - orders
	          - cart
	"""#)

_pubsubPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: orders-events
	  namespace: shop
	spec:
	  components:
	    - name: orders-pubsub
	      type: dapr/v1alpha1/pubsub
	      properties:
	        type: kafka
	        metadata:
	          brokers: kafka-bootstrap.kafka.svc:9092
	          authType: password
	          saslUsername: shop
	          saslPassword:
	            name: kafka-shop
	            key: password
	          consumerGroup: shop
	"""#)

_bindingPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: reports
	  namespace: shop
	spec:
	  components:
	    - name: nightly
	      type: dapr/v1alpha1/binding
	      properties:
	        type: cron
	        metadata:
	          schedule: "0 2 * * *"
	          route: /nightly
	        scopes:
	          - reports
	"""#)

_secret_storePage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-secrets
	  namespace: shop
	spec:
	  components:
	    - name: vault
	      type: dapr/v1alpha1/secret-store
	      properties:
	        type: hashicorp.vault
	        metadata:
	          vaultAddr: https://vault.example.com:8200
	          vaultToken:
	            name: vault-token
	            key: token
	    - name: orders-state
	      type: dapr/v1alpha1/state-store
	      properties:
	        type: redis
	        metadata:
	          redisHost: redis-master.shop.svc:6379
	        secretRefs:
	          redisPassword:
	            name: shop-redis
	            key: password
	        secretStore: vault
	"""#)

_config_storePage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-flags
	  namespace: shop
	spec:
	  components:
	    - name: flags
	      type: dapr/v1alpha1/config-store
	      properties:
	        type: redis
	        metadata:
	          redisHost: redis-master.shop.svc:6379
	          redisPassword:
	            name: redis
	            key: redis-password
	"""#)

_componentPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-extras
	  namespace: shop
	spec:
	  components:
	    - name: ratelimit
	      type: dapr/v1alpha1/component
	      properties:
	        type: middleware.http.ratelimit
	        metadata:
	          maxRequestsPerSecond: 20
	    - name: lockstore
	      type: dapr/v1alpha1/component
	      properties:
	        type: other
	        otherType: lock.redis
	        metadata:
	          redisHost: redis-master.shop.svc:6379
	          redisPassword:
	            name: redis
	            key: redis-password
	"""#)

_sidecarPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: nodeapp
	  namespace: shop
	spec:
	  components:
	    - name: nodeapp
	      type: webservice
	      properties:
	        image: ghcr.io/dapr/samples/hello-k8s-node:latest
	        ports:
	          - port: 3000
	      traits:
	        - type: dapr/v1alpha1/sidecar
	          properties:
	            appPort: 3000
	            config: tracing
	            resources:
	              requests:
	                cpu: 100m
	                memory: 64Mi
	"""#)

_subscriptionPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: checkout
	  namespace: shop
	spec:
	  components:
	    - name: checkout
	      type: webservice
	      properties:
	        image: ghcr.io/example/checkout:1.4
	        ports:
	          - port: 8080
	      traits:
	        - type: dapr/v1alpha1/sidecar
	          properties:
	            appPort: 8080
	        - type: dapr/v1alpha1/subscription
	          properties:
	            pubsub: orders-pubsub
	            topic: orders
	            route: /orders
	            rules:
	              - match: event.type == "order.priority"
	                path: /orders/priority
	            deadLetterTopic: orders-failed
	"""#)

_resiliencyPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-resiliency
	  namespace: shop
	spec:
	  components:
	    - name: shop-resiliency
	      type: dapr/v1alpha1/resiliency
	      properties:
	        timeouts:
	          - name: general
	            duration: 5s
	        retries:
	          - name: important
	            policy: exponential
	            maxInterval: 15s
	            maxRetries: 10
	        circuitBreakers:
	          - name: simple
	            trip: consecutiveFailures > 5
	            timeout: 30s
	        apps:
	          - appId: payments
	            timeout: general
	            retry: important
	            circuitBreaker: simple
	        components:
	          - name: statestore
	            outbound:
	              retry: important
	"""#)

_configurationPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-config
	  namespace: shop
	spec:
	  components:
	    - name: tracing
	      type: dapr/v1alpha1/configuration
	      properties:
	        tracing:
	          endpoint: otel-collector.monitoring.svc:4317
	          samplingRate: "0.1"
	        accessControl:
	          defaultAction: deny
	          policies:
	            - appId: checkout
	              operations:
	                - name: /orders/*
	                  httpVerb: ["GET", "POST"]
	                  action: allow
	"""#)

_comp: {
	_page:      _
	_i:         *0 | int
	_c:         _page.spec.components[_i]
	definition: "../crates/dapr/v1alpha1/definitions/" + strings.TrimPrefix(_c.type, "dapr/v1alpha1/")
	context: {name: _c.name, namespace: _page.metadata.namespace}
	parameter: _c.properties
}
_trait: {
	_page:      _
	_ci:        *0 | int
	_i:         *0 | int
	_c:         _page.spec.components[_ci]
	_t:         _c.traits[_i]
	definition: "../crates/dapr/v1alpha1/definitions/" + strings.TrimPrefix(_t.type, "dapr/v1alpha1/")
	context: {name: _c.name, namespace: _page.metadata.namespace}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: _c.name}
	parameter: _t.properties
}

"the guide's state store renders, its password by reference": test.#ComponentRender & _comp & {
	_page: _guidePage
	expect: output: spec: {
		type: "state.redis"
		metadata: [{name: "redisHost", value: "redis-master.default.svc:6379"}, {name: "redisPassword", secretKeyRef: {name: "redis", key: "redis-password"}}]
	}
}

"the guide's app takes a sidecar reaching it on 3000": test.#TraitRender & _trait & {
	_page: _guidePage
	_ci:   1
	expect: output: spec: template: metadata: annotations: {"dapr.io/enabled": "true", "dapr.io/app-id": "nodeapp", "dapr.io/app-port": "3000"}
}

"the state store page's Redis store renders, scoped to two apps": test.#ComponentRender & _comp & {
	_page: _state_storePage
	expect: output: {
		spec: {
			type: "state.redis"
			metadata: [
				{name: "actorStateStore", value: "true"},
				{name: "redisHost", value: "redis-master.shop.svc:6379"},
				{name: "redisPassword", secretKeyRef: {name: "redis", key: "redis-password"}},
			]
		}
		scopes: ["orders", "cart"]
	}
}

"the pubsub page's Kafka broker renders, its SASL password by reference": test.#ComponentRender & _comp & {
	_page: _pubsubPage
	expect: output: spec: {
		type: "pubsub.kafka"
		metadata: [{name: "authType", value: "password"}, {name: "brokers", value: "kafka-bootstrap.kafka.svc:9092"}, {name: "consumerGroup", value: "shop"}, {name: "saslPassword", secretKeyRef: {name: "kafka-shop", key: "password"}}, {name: "saslUsername", value: "shop"}]
	}
}

"the binding page's cron renders": test.#ComponentRender & _comp & {
	_page: _bindingPage
	expect: output: {spec: {type: "bindings.cron", metadata: [{name: "route", value: "/nightly"}, {name: "schedule", value: "0 2 * * *"}]}, scopes: ["reports"]}
}

"the secret store page's Vault renders, its token by reference": test.#ComponentRender & _comp & {
	_page: _secret_storePage
	expect: output: spec: {type: "secretstores.hashicorp.vault", metadata: [{name: "vaultAddr", value: "https://vault.example.com:8200"}, {name: "vaultToken", secretKeyRef: {name: "vault-token", key: "token"}}]}
}

"the secret store page's state store reads its password through Vault": test.#ComponentRender & _comp & {
	_page: _secret_storePage
	_i:    1
	expect: output: {spec: metadata: [{name: "redisHost", value: "redis-master.shop.svc:6379"}, {name: "redisPassword", secretKeyRef: {name: "shop-redis", key: "password"}}], auth: secretStore: "vault"}
}

"the configuration store page's Redis renders": test.#ComponentRender & _comp & {
	_page: _config_storePage
	expect: output: spec: {type: "configuration.redis", metadata: [{name: "redisHost", value: "redis-master.shop.svc:6379"}, {name: "redisPassword", secretKeyRef: {name: "redis", key: "redis-password"}}]}
}

"the component page's rate limit renders": test.#ComponentRender & _comp & {
	_page: _componentPage
	expect: output: spec: {type: "middleware.http.ratelimit", metadata: [{name: "maxRequestsPerSecond", value: "20"}]}
}

"the component page's alpha lock store renders, checked against its schema": test.#ComponentRender & _comp & {
	_page: _componentPage
	_i:    1
	expect: output: spec: {type: "lock.redis", version: "v1", metadata: [{name: "redisHost", value: "redis-master.shop.svc:6379"}, {name: "redisPassword", secretKeyRef: {name: "redis", key: "redis-password"}}]}
}

"the sidecar page's trait renders": test.#TraitRender & _trait & {
	_page: _sidecarPage
	expect: output: spec: template: metadata: annotations: {
		"dapr.io/enabled":                "true"
		"dapr.io/app-id":                 "nodeapp"
		"dapr.io/app-port":               "3000"
		"dapr.io/app-protocol":           "http"
		"dapr.io/config":                 "tracing"
		"dapr.io/sidecar-cpu-request":    "100m"
		"dapr.io/sidecar-memory-request": "64Mi"
	}
}

"the subscription page's sidecar and subscription render": test.#TraitRender & _trait & {
	_page: _subscriptionPage
	_i:    1
	expect: outputs: subscription: {
		metadata: name: "checkout-orders"
		spec: {pubsubname: "orders-pubsub", topic: "orders", deadLetterTopic: "orders-failed", routes: {default: "/orders", rules: [{match: "event.type == \"order.priority\"", path: "/orders/priority"}]}}
		scopes: ["checkout"]
	}
}

"the resiliency page's policies render": test.#ComponentRender & _comp & {
	_page: _resiliencyPage
	expect: output: spec: {
		policies: retries: important: {policy: "exponential", maxInterval: "15s", maxRetries: 10}
		targets: {
			apps: payments: {timeout: "general", retry: "important", circuitBreaker: "simple"}
			components: statestore: outbound: retry: "important"
		}
	}
}

"the configuration page's tracing and access control render": test.#ComponentRender & _comp & {
	_page: _configurationPage
	expect: output: spec: {
		tracing: {samplingRate: "0.1", otel: endpointAddress: "otel-collector.monitoring.svc:4317"}
		accessControl: {defaultAction: "deny", policies: [{appId: "checkout", namespace: "shop", operations: [{name: "/orders/*", httpVerb: ["GET", "POST"], action: "allow"}]}]}
	}
}

_existingComponentPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: orders
	  namespace: shop
	  annotations: {app.oam.dev/cel-expressions: "true"}
	spec:
	  sources:
	    - name: state
	      type: dapr/v1alpha1/existing-component
	      properties:
	        name: statestore
	        kind: state-store
	        appId: orders
	  components:
	    - name: orders
	      type: webservice
	      properties:
	        image: ghcr.io/example/orders:1.0.0
	        ports:
	          - port: 3000
	        env:
	          - name: STATE_STORE
	            value: '$(source.state.name)'
	      traits:
	        - type: dapr/v1alpha1/sidecar
	          properties:
	            appPort: 3000
	"""#)

"the existing-component page's source reads the state store page's store": test.#SourceExec & {
	_s:         _existingComponentPage.spec.sources[0]
	definition: _s.type
	context: {name: _s.name, namespace: _existingComponentPage.metadata.namespace}
	parameter: _s.properties
	crds: ["crds/components.yaml"]
	resources: [{
		apiVersion: "dapr.io/v1alpha1"
		kind:       "Component"
		metadata: name: _state_storePage.spec.components[0].name
		spec: {type: "state.\(_state_storePage.spec.components[0].properties.type)", version: "v1", metadata: []}
		scopes: _state_storePage.spec.components[0].properties.scopes
	}]
	expect: output: {name: "statestore", kind: "state-store", scopes: ["orders", "cart"]}
}

"the existing-component page's app reads the source's name": test.#TraitRender & _trait & {
	_page: _existingComponentPage
	expect: output: spec: template: metadata: annotations: "dapr.io/app-id": "orders"
}

"the existing-component page's refusal: billing is not among the store's apps": test.#SourceExec & {
	_s:         _existingComponentPage.spec.sources[0]
	definition: _s.type
	context: {name: _s.name, namespace: _existingComponentPage.metadata.namespace}
	parameter: {name: _s.properties.name, kind: _s.properties.kind, appId: "billing"}
	crds: ["crds/components.yaml"]
	resources: [{
		apiVersion: "dapr.io/v1alpha1"
		kind:       "Component"
		metadata: name: "statestore"
		spec: {type: "state.redis", version: "v1", metadata: []}
		scopes: ["orders", "cart"]
	}]
	expect: error: =~"scoped to orders, cart: billing's sidecar won't load it"
}
