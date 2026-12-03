// Each case renders the YAML its docs/definitions/ page shows, character for character: change the two together.

import (
	"encoding/json"
	"encoding/yaml"
	"vela/test"
)

_site: {
	apiVersion: "v1"
	kind:       "ConfigMap"
	metadata: name: "datadog-site"
	data: {site: "datadoghq.com", hasAppKey: "true"}
}
_secret: {
	apiVersion: "v1"
	kind:       "Secret"
	metadata: name: "datadog"
	stringData: {"api-key": "0123456789abcdef0123456789abcdef", "app-key": "fedcba9876543210fedcba9876543210fedcba98"}
}
// _running is the Application as the controller reports it while its workflow runs.
_running: {
	_from: {...}
	_step: string
	out: _from & {
		spec: components: [...]
		status: workflow: {
			startTime: "2026-12-03T10:00:00Z", mode: "StepByStep-DAG", suspend: false, terminated: false, finished: false
			steps: [{id: "s1", name: _step, type: "x", phase: "running", firstExecuteTime: "2026-12-03T10:05:00Z"}]
		}
	}
}
_date: "Wed, 03 Dec 2026 10:08:00 GMT"
_step: {
	crds: ["crds/applications.yaml"]
	context: {appName: "shop", namespace: "shop"}
}

_deployment: yaml.Unmarshal(#"""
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
	        image: ghcr.io/example/shop:1.4.2
	  workflow:
	    steps:
	      - name: deploy
	        type: apply-component
	        properties:
	          component: shop
	      - name: record
	        type: datadog/v1alpha1/deployment
	        properties:
	          env: prod
	          version: "1.4.2"
	          git:
	            commitSHA: 9f8e7d6c5b4a39281706f5e4d3c2b1a098765432
	            repositoryURL: https://github.com/example/shop
	"""#)

"the deployment page's example records the deployment": test.#WorkflowStepExec & _step & {
	definition: _deployment.spec.workflow.steps[1].type
	parameter:  _deployment.spec.workflow.steps[1].properties
	resources: [_site, (_running & {_from: _deployment, _step: "record"}).out]
	mocks: "vela/http": "#HTTPDo": [
		{$params: method: "GET", $returns: {statusCode: 404, header: Date: [_date], body: #"{"errors":[{"title":"Not Found"}]}"#}},
		{$params: method: "POST", $returns: {statusCode: 200, body: #"{"data":{"id":"x","type":"dora_deployment"}}"#}},
	]
	expect: {phase: "succeeded", message: =~"^Recorded deployment kubevela:shop:shop:1796292000 of shop in Datadog$"}
}

_monitorGate: yaml.Unmarshal(#"""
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
	        image: ghcr.io/example/shop:1.4.2
	  workflow:
	    steps:
	      - name: deploy
	        type: apply-component
	        properties:
	          component: shop
	      - name: soak
	        type: datadog/v1alpha1/monitor-gate
	        properties:
	          monitors:
	            tags: ["service:shop", "env:prod"]
	          mode: soak
	          duration: 10m
	"""#)

"the monitor-gate page's example soaks": test.#WorkflowStepExec & _step & {
	definition: _monitorGate.spec.workflow.steps[1].type
	parameter:  _monitorGate.spec.workflow.steps[1].properties
	context: stepName: "soak"
	resources: [_site, (_running & {_from: _monitorGate, _step: "soak"}).out]
	mocks: "vela/http": "#HTTPDo": {$returns: {statusCode: 200, header: Date: [_date], body: json.Marshal([{id: 1, name: "Shop errors", overall_state: "OK", state: groups: {}}])}}
	expect: {phase: "running", message: "Soaking for 10m: 1 monitors passing so far"}
}

_sloGate: yaml.Unmarshal(#"""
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
	        image: ghcr.io/example/shop:1.4.2
	  workflow:
	    steps:
	      - name: slos
	        type: datadog/v1alpha1/slo-gate
	        properties:
	          query: service:shop env:prod
	          minErrorBudget: 10
	      - name: deploy
	        type: apply-component
	        properties:
	          component: shop
	"""#)

"the slo-gate page's example passes with budget left": test.#WorkflowStepExec & _step & {
	definition: _sloGate.spec.workflow.steps[0].type
	parameter:  _sloGate.spec.workflow.steps[0].properties
	resources: [_site]
	mocks: "vela/http": "#HTTPDo": {$returns: {statusCode: 200, header: Date: [_date], body: json.Marshal({data: attributes: slos: [{data: {id: "a1", attributes: {name: "Shop availability", overall_status: [{timeframe: "30d", state: "ok", error_budget_remaining: 64.5}]}}}]})}}
	expect: {phase: "succeeded", message: "SLOs over 30d: Shop availability (a1): ok, 64.5% error budget left"}
}

_mute: yaml.Unmarshal(#"""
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
	        image: ghcr.io/example/shop:1.4.2
	  workflow:
	    steps:
	      - name: mute
	        type: datadog/v1alpha1/mute
	        outputs:
	          - name: downtime
	            valueFrom: downtimeID
	        properties:
	          scope: env:prod AND service:shop
	          monitors:
	            tags: ["service:shop"]
	          duration: 30m
	          message: Rolling out shop
	      - name: deploy
	        type: apply-component
	        properties:
	          component: shop
	      - name: unmute
	        type: datadog/v1alpha1/unmute
	        inputs:
	          - from: downtime
	            parameterKey: downtimeID
	"""#)

"the mute page's example mutes the monitors for 30 minutes": test.#WorkflowStepExec & _step & {
	definition: _mute.spec.workflow.steps[0].type
	parameter:  _mute.spec.workflow.steps[0].properties
	resources: [_site]
	mocks: "vela/http": "#HTTPDo": [
		{$params: method: "GET", $returns: {statusCode: 200, header: Date: [_date], body: #"{"data":[]}"#}},
		{$params: method: "POST", $returns: {statusCode: 200, body: #"{"data":{"id":"00000000-0000-1234-0000-000000000000","type":"downtime"}}"#}},
	]
	expect: {phase: "succeeded", message: "Muted env:prod AND service:shop until 2026-12-03T10:38:00Z with downtime 00000000-0000-1234-0000-000000000000"}
}

"the unmute page's example ends the downtime mute made": test.#WorkflowStepExec & _step & {
	definition: _mute.spec.workflow.steps[2].type
	parameter: {(_mute.spec.workflow.steps[2].inputs[0].parameterKey): "00000000-0000-1234-0000-000000000000"}
	resources: [_site]
	mocks: "vela/http": "#HTTPDo": {$params: method: "DELETE", $returns: {statusCode: 204, body: ""}}
	expect: {phase: "succeeded", message: "Ended downtime 00000000-0000-1234-0000-000000000000"}
}

_synthetics: yaml.Unmarshal(#"""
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
	        image: ghcr.io/example/shop:1.4.2
	  workflow:
	    steps:
	      - name: deploy
	        type: apply-component
	        properties:
	          component: shop
	      - name: e2e
	        type: datadog/v1alpha1/synthetics
	        properties:
	          tests:
	            - publicID: abc-def-ghi
	            - publicID: jkl-mno-pqr
	              startUrl: https://shop.example.com/checkout
	          git:
	            branch: main
	            commitSHA: 9f8e7d6c5b4a39281706f5e4d3c2b1a098765432
	"""#)

"the synthetics page's example triggers both tests": test.#WorkflowStepExec & _step & {
	definition: _synthetics.spec.workflow.steps[1].type
	parameter:  _synthetics.spec.workflow.steps[1].properties
	context: stepName: "e2e"
	resources: [_site, (_running & {_from: _synthetics, _step: "e2e"}).out]
	mocks: "vela/http": "#HTTPDo": [
		{$params: method: "POST", $returns: {statusCode: 200, body: #"{"batch_id":"b-1"}"#}},
		{$params: method: "GET", $returns: {statusCode: 200, header: Date: [_date], body: #"{"data":{"status":"in_progress","results":[]}}"#}},
	]
	expect: {phase: "running", message: =~"^Waiting for Synthetics batch b-1"}
}

_ipRanges: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	  annotations:
	    app.oam.dev/cel-expressions: "true"
	spec:
	  sources:
	    - name: datadog
	      type: datadog/v1alpha1/ip-ranges
	      properties:
	        site: datadoghq.eu
	  components:
	    - name: shop-webhooks
	      type: k8s-objects
	      properties:
	        objects:
	          - apiVersion: networking.k8s.io/v1
	            kind: NetworkPolicy
	            metadata:
	              name: shop-datadog-webhooks
	            spec:
	              podSelector:
	                matchLabels:
	                  app.oam.dev/component: shop
	              policyTypes: ["Ingress"]
	              ingress:
	                - from: '$(source.datadog.ranges.webhooks.ipv4.map(p, {"ipBlock": {"cidr": p}}))'
	"""#)

"the ip-ranges page's example reads the EU list": test.#SourceExec & {
	definition: _ipRanges.spec.sources[0].type
	parameter:  _ipRanges.spec.sources[0].properties
	context: {name: "shop", namespace: "shop"}
	mocks: "vela/http": "#Get": {$returns: {statusCode: 200, body: #"{"version":1,"modified":"2026-12-01-00-00-00","webhooks":{"prefixes_ipv4":["192.0.2.0/24"],"prefixes_ipv6":[]}}"#}}
	expect: {
		output: ranges: webhooks: ipv4: ["192.0.2.0/24"]
		calls: "vela/http": "#Get": [{$params: url: "https://ip-ranges.datadoghq.eu/"}]
	}
}

_catalogEntity: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	  annotations:
	    app.oam.dev/cel-expressions: "true"
	spec:
	  sources:
	    - name: catalog
	      type: datadog/v1alpha1/catalog-entity
	      properties:
	        name: shop
	  components:
	    - name: shop
	      type: webservice
	      properties:
	        image: ghcr.io/example/shop:1.4.2
	        labels:
	          team: '$(source.catalog.owner)'
	          tier: '$(source.catalog.tier)'
	"""#)

"the catalog-entity page's example reads the owner and tier": test.#SourceExec & {
	definition: _catalogEntity.spec.sources[0].type
	parameter:  _catalogEntity.spec.sources[0].properties
	context: {name: "shop", namespace: "shop"}
	resources: [_site, _secret]
	mocks: "vela/http": "#Get": {$returns: {statusCode: 200, body: json.Marshal({
		data: [{id: "e1", attributes: {name: "shop", kind: "service", owner: "team-shop"}}]
		included: [{id: "s1", type: "schema", attributes: schema: spec: tier: "1"}]
	})
	}}
	expect: output: {owner: "team-shop", tier: "1"}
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
	        image: ghcr.io/example/shop:1.4.2
	      traits:
	        - type: datadog/v1alpha1/service
	          properties:
	            env: prod
	            version: "1.4.2"
	            logsSource: go
	"""#)

"the service page's example tags the component": test.#TraitRender & {
	definition: _service.spec.components[0].traits[0].type
	parameter:  _service.spec.components[0].traits[0].properties
	context: {name: _service.spec.components[0].name, namespace: _service.metadata.namespace}
	workload: {
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: name: "shop"
		spec: template: spec: containers: [{name: "shop", image: _service.spec.components[0].properties.image}]
	}
	expect: output: spec: template: metadata: {
		labels: {"tags.datadoghq.com/env": "prod", "tags.datadoghq.com/service": "shop", "tags.datadoghq.com/version": "1.4.2"}
		annotations: "ad.datadoghq.com/shop.logs": #"[{"source":"go","service":"shop"}]"#
	}
}
