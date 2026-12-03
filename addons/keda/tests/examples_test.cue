// Each case renders the YAML its docs/definitions/ page shows, character for character: change the two together.
// The pause-autoscaling page's example runs in 0_pause_autoscaling_test.cue, with the other step cases.

import (
	"encoding/yaml"
	"vela/test"
)

_autoscaler: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: web
	      type: webservice
	      properties:
	        image: ghcr.io/example/shop-web:1.8
	        cpu: "0.5"
	        ports:
	          - port: 8000
	            expose: true
	      traits:
	        - type: keda/v1alpha1/autoscaler
	          properties:
	            minReplicas: 2
	            maxReplicas: 20
	            triggers:
	              - name: cpu
	                type: cpu
	                value: 70
	              - name: requests
	                type: prometheus
	                serverAddress: http://prometheus-server.o11y-system.svc:9090
	                query: sum(rate(http_requests_total{app="web"}[2m]))
	                threshold: 50
	            schedules:
	              - name: office-hours
	                start: 0 8 * * 1-5
	                end: 0 20 * * 1-5
	                timezone: Europe/Dublin
	                replicas: 10
	"""#)

"the autoscaler page's example renders": test.#TraitRender & {
	_c:         _autoscaler.spec.components[0]
	definition: _c.traits[0].type
	context: {name: _c.name, namespace: _autoscaler.metadata.namespace}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: _c.name}
	parameter: _c.traits[0].properties
	expect: outputs: scaledobject: spec: {
		minReplicaCount: 2
		maxReplicaCount: 20
		triggers: [
			{name: "cpu", type: "cpu", metricType: "Utilization", metadata: value: "70"},
			{name: "requests", type: "prometheus", metadata: {serverAddress: "http://prometheus-server.o11y-system.svc:9090", threshold: "50"}},
			{name: "office-hours", type: "cron", metadata: {timezone: "Europe/Dublin", start: "0 8 * * 1-5", end: "0 20 * * 1-5", desiredReplicas: "10"}},
		]
	}
}

_scaledJob: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: thumbnails
	  namespace: shop
	spec:
	  components:
	    - name: rabbitmq
	      type: keda/v1alpha1/trigger-auth
	      properties:
	        credentials:
	          secret: rabbitmq
	          type: rabbitmq
	    - name: thumbnails
	      type: keda/v1alpha1/scaled-job
	      properties:
	        image: ghcr.io/example/thumbnails:1.4
	        memory: 512Mi
	        maxReplicas: 20
	        triggers:
	          - name: uploads
	            type: rabbitmq
	            queueName: uploads
	            value: 1
	            authentication:
	              name: rabbitmq
	"""#)

"the scaled-job page's example renders its trigger-auth": test.#ComponentRender & {
	_c:         _scaledJob.spec.components[0]
	definition: _c.type
	context: {name: _c.name, namespace: _scaledJob.metadata.namespace}
	parameter: _c.properties
	expect: output: {kind: "TriggerAuthentication", spec: secretTargetRef: [{parameter: "host", name: "rabbitmq", key: "host"}]}
}

"the scaled-job page's example renders its ScaledJob": test.#ComponentRender & {
	_c:         _scaledJob.spec.components[1]
	definition: _c.type
	context: {name: _c.name, namespace: _scaledJob.metadata.namespace, appName: _scaledJob.metadata.name}
	parameter: _c.properties
	expect: output: spec: {
		maxReplicaCount: 20
		triggers: [{type: "rabbitmq", authenticationRef: name: "rabbitmq", metadata: {queueName: "uploads", value: "1"}}]
	}
}

_triggerAuth: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-scaling
	  namespace: shop
	spec:
	  components:
	    - name: prometheus
	      type: keda/v1alpha1/trigger-auth
	      properties:
	        credentials:
	          secret: prometheus
	          type: bearer
	"""#)

"the trigger-auth page's example renders": test.#ComponentRender & {
	_c:         _triggerAuth.spec.components[0]
	definition: _c.type
	context: {name: _c.name, namespace: _triggerAuth.metadata.namespace}
	parameter: _c.properties
	expect: output: spec: {secretTargetRef: [{parameter: "bearerToken", name: "prometheus", key: "bearerToken"}]} @exact()
}

_httpAutoscaler: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: web
	      type: webservice
	      properties:
	        image: ghcr.io/example/shop-web:1.8
	        ports:
	          - port: 8000
	            expose: true
	      traits:
	        - type: keda/v1alpha1/http-autoscaler
	          properties:
	            port: 8000
	            concurrency: 20
	            maxReplicas: 5
	"""#)

"the http-autoscaler page's example renders": test.#TraitRender & {
	_c:         _httpAutoscaler.spec.components[0]
	definition: _c.traits[0].type
	context: {name: _c.name, namespace: _httpAutoscaler.metadata.namespace}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: _c.name}
	parameter: _c.traits[0].properties
	expect: outputs: {
		route: spec: {target: {service: "web", port: 8000}, scalingMetric: concurrency: targetValue: 20}
		scaledobject: spec: {minReplicaCount: 0, maxReplicaCount: 5}
		proxy: metadata: name: "web-proxy"
	}
}

_kedaAutoScaler: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: web
	      type: webservice
	      properties:
	        image: ghcr.io/example/shop-web:1.8
	      traits:
	        - type: keda-auto-scaler
	          properties:
	            minReplicaCount: 1
	            maxReplicaCount: 5
	            triggers:
	              - type: cron
	                metadata:
	                  timezone: Europe/Dublin
	                  start: 0 8 * * 1-5
	                  end: 0 20 * * 1-5
	                  desiredReplicas: "3"
	"""#)

"the keda-auto-scaler page's example renders": test.#TraitRender & {
	_c:         _kedaAutoScaler.spec.components[0]
	definition: "../definitions/keda-scaler"
	context: {name: _c.name, namespace: _kedaAutoScaler.metadata.namespace}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: _c.name}
	parameter: _c.traits[0].properties
	expect: outputs: scaler: spec: {minReplicaCount: 1, maxReplicaCount: 5, idleReplicaCount: 0, triggers: [{type: "cron"}]}
}
