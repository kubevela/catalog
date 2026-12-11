// Each case renders the YAML its docs/definitions/ page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"vela/test"
)

_monitor: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: shop-cpu
	      type: datadog-operator/v1alpha1/monitor
	      properties:
	        query: avg(last_5m):avg:kubernetes.cpu.usage.total{kube_deployment:shop} > 800000000
	        message: CPU on shop is high. @slack-shop-alerts
	        tags: ["team:shop"]
	        priority: 2
	        options:
	          thresholds:
	            critical: 800000000
	            warning: 600000000
	          notifyNoData: true
	          noDataTimeframe: 10
	"""#)

"the monitor page's example renders": test.#ComponentRender & {
	definition: _monitor.spec.components[0].type
	context: {name: _monitor.spec.components[0].name, namespace: _monitor.metadata.namespace}
	parameter: _monitor.spec.components[0].properties
	expect: output: spec: {type: "metric alert", options: thresholds: {critical: "800000000", warning: "600000000"}}
}

_slo: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: shop-availability
	      type: datadog-operator/v1alpha1/slo
	      properties:
	        query:
	          numerator: sum:trace.http.request.hits{service:shop}.as_count() - sum:trace.http.request.errors{service:shop}.as_count()
	          denominator: sum:trace.http.request.hits{service:shop}.as_count()
	        targetThreshold: 99.9
	        warningThreshold: 99.95
	        tags: ["team:shop"]
	"""#)

"the slo page's example renders": test.#ComponentRender & {
	definition: _slo.spec.components[0].type
	context: {name: _slo.spec.components[0].name, namespace: _slo.metadata.namespace}
	parameter: _slo.spec.components[0].properties
	expect: output: spec: {type: "metric", timeframe: "30d", targetThreshold: "99.9", warningThreshold: "99.95"}
}

_dashboard: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: shop-overview
	      type: datadog-operator/v1alpha1/dashboard
	      properties:
	        title: Shop overview
	        templateVariables:
	          - name: env
	            prefix: env
	            defaults: ["prod"]
	        widgets:
	          - definition:
	              type: timeseries
	              title: Requests
	              requests:
	                - q: sum:trace.http.request.hits{service:shop,$env}.as_count()
	                  display_type: bars
	"""#)

"the dashboard page's example renders": test.#ComponentRender & {
	definition: _dashboard.spec.components[0].type
	context: {name: _dashboard.spec.components[0].name, namespace: _dashboard.metadata.namespace}
	parameter: _dashboard.spec.components[0].properties
	expect: output: spec: {layoutType: "ordered", widgets: =~"\"title\":\"Requests\""}
}

_metric: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: orders-queue
	      type: datadog-operator/v1alpha1/metric
	      properties:
	        query: avg:rabbitmq.queue.messages{queue:orders}
	        timeWindow: 5m
	"""#)

"the metric page's example renders": test.#ComponentRender & {
	definition: _metric.spec.components[0].type
	context: {name: _metric.spec.components[0].name, namespace: _metric.metadata.namespace}
	parameter: _metric.spec.components[0].properties
	expect: output: spec: {query: "avg:rabbitmq.queue.messages{queue:orders}", timeWindow: "5m"}
}

_agent_profile: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: datadog-profiles
	  namespace: datadog
	spec:
	  components:
	    - name: gpu-nodes
	      type: datadog-operator/v1alpha1/agent-profile
	      properties:
	        nodes:
	          - key: pool
	            operator: In
	            values: ["gpu"]
	        config:
	          override:
	            nodeAgent:
	              containers:
	                agent:
	                  resources:
	                    limits:
	                      memory: 1Gi
	"""#)

"the agent-profile page's example renders": test.#ComponentRender & {
	definition: _agent_profile.spec.components[0].type
	context: {name: _agent_profile.spec.components[0].name, namespace: _agent_profile.metadata.namespace}
	parameter: _agent_profile.spec.components[0].properties
	expect: output: spec: profileAffinity: profileNodeAffinity: [{key: "pool", operator: "In", values: ["gpu"]}]
}

_api_test: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: payments
	  namespace: payments
	spec:
	  components:
	    - name: payments-health
	      type: datadog-operator/v1alpha1/api-test
	      properties:
	        url: https://payments.example.com/v1/health
	        assertions:
	          - type: statusCode
	            operator: is
	            target: 200
	          - type: responseTime
	            operator: lessThan
	            target: 500
	        locations: ["aws:eu-west-1", "aws:us-east-1"]
	        message: The payments API is down. @pagerduty-payments
	        tags: ["team:payments"]
	"""#)

"the api-test page's example renders": test.#ComponentRender & {
	definition: _api_test.spec.components[0].type
	context: {name: _api_test.spec.components[0].name, namespace: _api_test.metadata.namespace}
	parameter: _api_test.spec.components[0].properties
	expect: output: spec: {type: "synthetics_api_test", jsonSpec: =~"\"subtype\":\"http\""}
}

_browser_test: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: shop-cart
	      type: datadog-operator/v1alpha1/browser-test
	      properties:
	        url: https://shop.example.com
	        locations: ["aws:eu-west-1"]
	        steps:
	          - name: Open the cart
	            type: goToUrl
	            value: https://shop.example.com/cart
	          - name: The cart shows
	            type: assertPageContains
	            value: Your cart
	        message: The cart page broke. @slack-shop-alerts
	"""#)

"the browser-test page's example renders": test.#ComponentRender & {
	definition: _browser_test.spec.components[0].type
	context: {name: _browser_test.spec.components[0].name, namespace: _browser_test.metadata.namespace}
	parameter: _browser_test.spec.components[0].properties
	expect: output: spec: {type: "synthetics_browser_test", jsonSpec: =~"\"type\":\"assertPageContains\""}
}

_catalog_entity: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: shop-db
	      type: datadog-operator/v1alpha1/catalog-entity
	      properties:
	        kind: datastore
	        owner: shop
	        type: postgres
	        tier: "1"
	        lifecycle: production
	        componentOf: ["system:commerce"]
	"""#)

"the catalog-entity page's example renders": test.#ComponentRender & {
	definition: _catalog_entity.spec.components[0].type
	context: {name: _catalog_entity.spec.components[0].name, namespace: _catalog_entity.metadata.namespace}
	parameter: _catalog_entity.spec.components[0].properties
	expect: output: spec: {type: "software_catalog_entity", jsonSpec: =~"\"kind\":\"datastore\""}
}

_downtime: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: staging-nights
	      type: datadog-operator/v1alpha1/downtime
	      properties:
	        scope: env:staging
	        monitorTags: ["team:shop"]
	        schedule: recurring
	        recurrences:
	          - rrule: FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR
	            duration: 10h
	            start: "2026-12-07T20:00:00"
	        timezone: Europe/Dublin
	"""#)

"the downtime page's example renders": test.#ComponentRender & {
	definition: _downtime.spec.components[0].type
	context: {name: _downtime.spec.components[0].name, namespace: _downtime.metadata.namespace}
	parameter: _downtime.spec.components[0].properties
	expect: output: spec: {type: "downtime", jsonSpec: =~"\"timezone\":\"Europe/Dublin\""}
}

_slo_correction: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: sunday-maintenance
	      type: datadog-operator/v1alpha1/slo-correction
	      properties:
	        sloID: abc123def456
	        category: Scheduled Maintenance
	        start: 1796940000
	        schedule: recurring
	        rrule: FREQ=WEEKLY;INTERVAL=1
	        duration: 7200
	        timezone: Europe/Dublin
	"""#)

"the slo-correction page's example renders": test.#ComponentRender & {
	definition: _slo_correction.spec.components[0].type
	context: {name: _slo_correction.spec.components[0].name, namespace: _slo_correction.metadata.namespace}
	parameter: _slo_correction.spec.components[0].properties
	expect: output: spec: {type: "slo_correction", jsonSpec: =~"\"duration\":7200"}
}

_notification_rule: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: shop-alerts
	      type: datadog-operator/v1alpha1/notification-rule
	      properties:
	        tags: ["team:shop", "env:prod"]
	        recipients: ["slack-shop-alerts", "pagerduty-shop"]
	"""#)

"the notification-rule page's example renders": test.#ComponentRender & {
	definition: _notification_rule.spec.components[0].type
	context: {name: _notification_rule.spec.components[0].name, namespace: _notification_rule.metadata.namespace}
	parameter: _notification_rule.spec.components[0].properties
	expect: output: spec: {type: "monitor_notification_rule", jsonSpec: =~"\"recipients\":\\[\"slack-shop-alerts\",\"pagerduty-shop\"\\]"}
}

_notebook: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: checkout-runbook
	      type: datadog-operator/v1alpha1/notebook
	      properties:
	        name: When checkout fails
	        type: runbook
	        timeSpan: 4h
	        cells:
	          - markdown: |
	              # When checkout fails
	              Check the payments API test first, then the error rate below.
	          - cell:
	              definition:
	                type: timeseries
	                requests:
	                  - q: sum:trace.http.request.errors{service:shop}.as_count()
	                    display_type: bars
	              graph_size: m
	"""#)

"the notebook page's example renders": test.#ComponentRender & {
	definition: _notebook.spec.components[0].type
	context: {name: _notebook.spec.components[0].name, namespace: _notebook.metadata.namespace}
	parameter: _notebook.spec.components[0].properties
	expect: output: spec: {type: "notebook", jsonSpec: =~"\"live_span\":\"4h\""}
}

_service: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: shop
	      type: webservice
	      properties:
	        image: registry.example.com/shop:1.4.2
	      traits:
	        - type: datadog-operator/v1alpha1/service
	          properties:
	            env: prod
	            version: 1.4.2
	            logsSource: java
	"""#)

"the service page's example renders": test.#TraitRender & {
	definition: _service.spec.components[0].traits[0].type
	context: {name: _service.spec.components[0].name, namespace: _service.metadata.namespace}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: _service.spec.components[0].name, spec: template: spec: containers: [{name: _service.spec.components[0].name, image: _service.spec.components[0].properties.image}]}
	parameter: _service.spec.components[0].traits[0].properties
	expect: output: spec: template: metadata: {labels: "tags.datadoghq.com/service": "shop", annotations: "ad.datadoghq.com/shop.logs": "[{\"source\":\"java\",\"service\":\"shop\"}]"}
}

_monitors: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: shop
	      type: webservice
	      properties:
	        image: registry.example.com/shop:1.4.2
	      traits:
	        - type: datadog-operator/v1alpha1/monitors
	          properties:
	            env: prod
	            recipients: ["@slack-shop-alerts", "@pagerduty-shop"]
	            priority: 2
	            tags: ["team:shop"]
	            restarts:
	              critical: 5
	            errorRate:
	              enabled: true
	              critical: 5
	              warning: 2
	            latency:
	              enabled: true
	              critical: 0.5
	"""#)

"the monitors page's example renders": test.#TraitRender & {
	definition: _monitors.spec.components[0].traits[0].type
	context: {name: _monitors.spec.components[0].name, namespace: _monitors.metadata.namespace}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: _monitors.spec.components[0].name, spec: template: spec: containers: [{name: _monitors.spec.components[0].name, image: _monitors.spec.components[0].properties.image}]}
	parameter: _monitors.spec.components[0].traits[0].properties
	expect: outputs: {"monitor-restarts": spec: query: "change(max(last_10m),10m_ago):sum:kubernetes_state.container.restarts{kube_namespace:shop,kube_deployment:shop} > 5", "monitor-latency": spec: query: "percentile(last_10m):p99:trace.http.request{service:shop,env:prod} > 0.5"}
}

_slos: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: shop
	      type: webservice
	      properties:
	        image: registry.example.com/shop:1.4.2
	      traits:
	        - type: datadog-operator/v1alpha1/slos
	          properties:
	            env: prod
	            availability:
	              target: 99.9
	              warning: 99.95
	            latency:
	              threshold: 0.5
	              target: 99
	"""#)

"the slos page's example renders": test.#TraitRender & {
	definition: _slos.spec.components[0].traits[0].type
	context: {name: _slos.spec.components[0].name, namespace: _slos.metadata.namespace}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: _slos.spec.components[0].name, spec: template: spec: containers: [{name: _slos.spec.components[0].name, image: _slos.spec.components[0].properties.image}]}
	parameter: _slos.spec.components[0].traits[0].properties
	expect: outputs: {"slo-availability": spec: targetThreshold: "99.9", "slo-latency": spec: timeSlice: query: "p99:trace.http.request{service:shop,env:prod}"}
}

_autoscaler: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: shop
	      type: webservice
	      properties:
	        image: registry.example.com/shop:1.4.2
	      traits:
	        - type: datadog-operator/v1alpha1/autoscaler
	          properties:
	            minReplicas: 2
	            maxReplicas: 20
	            objectives:
	              - resource: cpu
	                utilization: 70
	"""#)

"the autoscaler page's example renders": test.#TraitRender & {
	definition: _autoscaler.spec.components[0].traits[0].type
	context: {name: _autoscaler.spec.components[0].name, namespace: _autoscaler.metadata.namespace}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: _autoscaler.spec.components[0].name, spec: template: spec: containers: [{name: _autoscaler.spec.components[0].name, image: _autoscaler.spec.components[0].properties.image}]}
	parameter: _autoscaler.spec.components[0].traits[0].properties
	expect: outputs: autoscaler: spec: constraints: {minReplicas: 2, maxReplicas: 20}
}

_instrumentation: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: orders
	  namespace: shop
	spec:
	  components:
	    - name: orders-api
	      type: webservice
	      properties:
	        image: registry.example.com/orders-api:2.0.1
	        ports:
	          - port: 8000
	            expose: true
	          - port: 9000
	            name: metrics
	      traits:
	        - type: datadog-operator/v1alpha1/instrumentation
	          properties:
	            apm:
	              tracers:
	                python: "3"
	            logs:
	              - source: python
	                rules:
	                  - type: exclude
	                    name: health-checks
	                    pattern: GET /healthz
	                  - type: mask
	                    name: card-numbers
	                    pattern: '\b\d{4}[ -]?\d{4}[ -]?\d{4}[ -]?\d{4}\b'
	                    replacement: "[card]"
	                  - type: multiLine
	                    name: stack-traces
	                    pattern: '\d{4}-\d{2}-\d{2}'
	            openmetrics:
	              - port: metrics
	                namespace: orders
	                metrics:
	                  - orders_placed_total
	                  - http_request_duration_seconds
	"""#)

"the instrumentation page's example renders": test.#TraitRender & {
	definition: _instrumentation.spec.components[0].traits[0].type
	context: {name: _instrumentation.spec.components[0].name, namespace: _instrumentation.metadata.namespace}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: _instrumentation.spec.components[0].name, spec: template: spec: containers: [{name: _instrumentation.spec.components[0].name, image: _instrumentation.spec.components[0].properties.image}]}
	parameter: _instrumentation.spec.components[0].traits[0].properties
	expect: outputs: instrumentation: spec: config: {
		apm: {enabled: true, ddTraceVersions: python: "3"}
		logs: [{containerName: "orders-api", source: "python", log_processing_rules: [{type: "exclude_at_match"}, {type: "mask_sequences", replace_placeholder: "[card]"}, {type: "multi_line"}]}]
		checks: [{integration: "openmetrics", containerName: "orders-api", instances: [{openmetrics_endpoint: "http://%%host%%:%%port_metrics%%/metrics", namespace: "orders"}]}]
	}
}

_uptime_check: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: shop
	      type: webservice
	      properties:
	        image: registry.example.com/shop:1.4.2
	      traits:
	        - type: datadog-operator/v1alpha1/uptime-check
	          properties:
	            url: https://shop.example.com/healthz
	            maxResponseTime: 1000
	            locations: ["aws:eu-west-1", "aws:us-east-1"]
	            message: The shop is down. @slack-shop-alerts
	"""#)

"the uptime-check page's example renders": test.#TraitRender & {
	definition: _uptime_check.spec.components[0].traits[0].type
	context: {name: _uptime_check.spec.components[0].name, namespace: _uptime_check.metadata.namespace}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: _uptime_check.spec.components[0].name, spec: template: spec: containers: [{name: _uptime_check.spec.components[0].name, image: _uptime_check.spec.components[0].properties.image}]}
	parameter: _uptime_check.spec.components[0].traits[0].properties
	expect: outputs: "uptime-check": spec: {type: "synthetics_api_test", jsonSpec: =~"\"url\":\"https://shop.example.com/healthz\""}
}

_catalog: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: shop
	      type: webservice
	      properties:
	        image: registry.example.com/shop:1.4.2
	      traits:
	        - type: datadog-operator/v1alpha1/catalog
	          properties:
	            owner: shop
	            tier: "1"
	            lifecycle: production
	            languages: ["java"]
	            links:
	              - name: Runbook
	                type: runbook
	                url: https://wiki.example.com/shop/runbook
	            dependsOn: ["service:payments", "datastore:shop-db"]
	"""#)

"the catalog page's example renders": test.#TraitRender & {
	definition: _catalog.spec.components[0].traits[0].type
	context: {name: _catalog.spec.components[0].name, namespace: _catalog.metadata.namespace}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: _catalog.spec.components[0].name, spec: template: spec: containers: [{name: _catalog.spec.components[0].name, image: _catalog.spec.components[0].properties.image}]}
	parameter: _catalog.spec.components[0].traits[0].properties
	expect: outputs: catalog: spec: {type: "software_catalog_entity", jsonSpec: =~"\"dependsOn\":\\[\"service:payments\",\"datastore:shop-db\"\\]"}
}

_collection: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: orders-edge
	  namespace: shop
	spec:
	  components:
	    - name: orders-edge
	      type: webservice
	      properties:
	        image: registry.example.com/orders-api:2.0.1
	        ports:
	          - port: 8000
	            expose: true
	      traits:
	        - type: sidecar
	          properties:
	            name: proxy
	            image: envoyproxy/envoy:v1.36.2
	        - type: datadog-operator/v1alpha1/collection
	          properties:
	            tags:
	              team: orders
	            containers:
	              - name: proxy
	                logs: false
	            configMode: socket
	"""#)

"the collection page's example renders": test.#TraitRender & {
	definition: _collection.spec.components[0].traits[1].type
	context: {name: _collection.spec.components[0].name, namespace: _collection.metadata.namespace}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: _collection.spec.components[0].name, spec: template: spec: containers: [{name: _collection.spec.components[0].name, image: _collection.spec.components[0].properties.image}]}
	parameter: _collection.spec.components[0].traits[1].properties
	expect: output: spec: template: metadata: {
		annotations: {
			"ad.datadoghq.com/tags":               #"{"team":"orders"}"#
			"ad.datadoghq.com/proxy.logs_exclude": "true"
		} @exact()
		labels: "admission.datadoghq.com/config.mode": "socket"
	}
}
