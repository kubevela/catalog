import "vela/test"

"listens for HTTP on port 8080 by default": test.#ComponentRender & {
	definition: "gateway"
	context: name: "ai-gateway"
	expect: output: {
		apiVersion: "gateway.networking.k8s.io/v1"
		kind:       "Gateway"
		metadata: name: "ai-gateway"
		spec: {
			gatewayClassName: "agentgateway"
			listeners: [{
				name:     "http"
				port:     8080
				protocol: "HTTP"
				tls?:     _|_
				allowedRoutes: namespaces: from: "Same"
			}]
		}
	}
}

"a TLS secret makes the listener HTTPS": test.#ComponentRender & {
	definition: "gateway"
	parameter: {port: 8443, tlsSecret: "gateway-cert", allowRoutesFrom: "All"}
	expect: output: spec: listeners: [{
		port:     8443
		protocol: "HTTPS"
		tls: certificateRefs: [{name: "gateway-cert"}]
		allowedRoutes: namespaces: from: "All"
	}]
}

"healthy once the controller has programmed it": test.#ComponentStatus & {
	definition: "gateway"
	observed: output: status: {
		addresses: [{type: "IPAddress", value: "10.0.0.5"}]
		conditions: [
			{type: "Accepted", status: "True", reason: "Accepted", message: "", lastTransitionTime: "2026-11-30T00:00:00Z"},
			{type: "Programmed", status: "True", reason: "Programmed", message: "", lastTransitionTime: "2026-11-30T00:00:00Z"},
		]
	}
	expect: {
		healthy: true
		message: "Listening on 10.0.0.5:8080"
	}
}

"not healthy before the controller has seen it": test.#ComponentStatus & {
	definition: "gateway"
	expect: {
		healthy: false
		message: "Waiting for the agentgateway controller to start the proxy"
	}
}

"models: true lets model and model-router components attach to the listener": test.#ComponentRender & {
	definition: "gateway"
	context: name: "ai-gateway"
	parameter: models: true
	expect: output: spec: listeners: [{
		allowedRoutes: {
			namespaces: from: "Same"
			kinds: [
				{group: "gateway.networking.k8s.io", kind: "HTTPRoute"},
				{group: "agentgateway.dev", kind:       "AgentgatewayModel"},
			]
		}
	}]
}

"without models the listener keeps the default kinds": test.#ComponentRender & {
	definition: "gateway"
	context: name: "ai-gateway"
	expect: output: spec: listeners: [{
		allowedRoutes: kinds?: _|_
	}]
}

"healthy without an address says the proxy runs but has no outside address": test.#ComponentStatus & {
	definition: "gateway"
	observed: output: status: conditions: [
		{type: "Programmed", status: "True", reason: "Programmed", message: "", lastTransitionTime: "2026-11-30T00:00:00Z"},
	]
	expect: {
		healthy: true
		message: "The proxy is running. It has no outside address yet; reach it through its Service inside the cluster"
	}
}

"by default the gateway can be reached only from inside the cluster": test.#ComponentRender & {
	definition: "gateway"
	context: name: "ai-gateway"
	expect: {
		output: spec: infrastructure: parametersRef: {group: "agentgateway.dev", kind: "AgentgatewayParameters", name: "ai-gateway"}
		outputs: parameters: {
			apiVersion: "agentgateway.dev/v1alpha1"
			kind:       "AgentgatewayParameters"
			metadata: name: "ai-gateway"
			spec: service: spec: type: "ClusterIP"
		}
	}
}

"exposure: External asks the cluster for an outside address": test.#ComponentRender & {
	definition: "gateway"
	context: name: "ai-gateway"
	parameter: exposure: "External"
	expect: outputs: parameters: spec: service: spec: type: "LoadBalancer"
}

"allowNamespaces lets only the named namespaces attach endpoints": test.#ComponentRender & {
	definition: "gateway"
	context: name: "ai-gateway"
	parameter: allowNamespaces: ["payments", "support"]
	expect: output: spec: listeners: [{
		allowedRoutes: namespaces: {
			from: "Selector"
			selector: matchExpressions: [{key: "kubernetes.io/metadata.name", operator: "In", values: ["payments", "support"]}]
		}
	}]
}

"replicas, resources and log level reach the proxy": test.#ComponentRender & {
	definition: "gateway"
	context: name: "ai-gateway"
	parameter: {
		replicas: 3
		resources: requests: {cpu: "200m", memory: "256Mi"}
		logLevel: "debug"
	}
	expect: outputs: parameters: spec: {
		deployment: spec: replicas: 3
		resources: requests: {cpu: "200m", memory: "256Mi"}
		logging: level: "debug"
	}
}

"without them the proxy keeps agentgateway's defaults": test.#ComponentRender & {
	definition: "gateway"
	context: name: "ai-gateway"
	expect: outputs: parameters: spec: {
		deployment?: _|_
		resources?:  _|_
		logging?:    _|_
	}
}

"the listener is named after what it speaks": test.#ComponentRender & {
	definition: "gateway"
	parameter: tlsSecret: "gateway-cert"
	expect: output: spec: listeners: [{name: "https"}]
}

"spiffe adds a listener whose certificate comes from SPIRE, and registers the gateway's names": test.#ComponentRender & {
	definition: "gateway"
	context: {name: "ai-gateway", namespace: "platform"}
	parameter: {
		allowNamespaces: ["payments"]
		spiffe: {}
	}
	expect: {
		output: spec: listeners: [
			{name: "http", port: 8080, protocol: "HTTP"},
			{
				name:     "spiffe"
				port:     8443
				protocol: "HTTPS"
				tls: {
					mode: "Terminate"
					options: "agentgateway.dev/tls-certificate-source": "SPIFFE"
				}
				allowedRoutes: namespaces: from: "Selector"
			},
		]
		outputs: {
			parameters: spec: spiffe: {}
			"spiffe-id": {
				apiVersion: "spire.spiffe.io/v1alpha1"
				kind:       "ClusterSPIFFEID"
				metadata: name: "platform.gateway.ai-gateway"
				spec: {
					className: "vela-spire"
					namespaceSelector: matchExpressions: [{key: "kubernetes.io/metadata.name", operator: "In", values: ["platform"]}]
					podSelector: matchLabels: "gateway.networking.k8s.io/gateway-name": "ai-gateway"
					spiffeIDTemplate: "spiffe://{{ .TrustDomain }}/ns/{{ .PodMeta.Namespace }}/sa/{{ .PodSpec.ServiceAccountName }}"
					dnsNameTemplates: ["ai-gateway.platform", "ai-gateway.platform.svc", "ai-gateway.platform.svc.cluster.local"]
				}
			}
		}
	}
}

"spiffe knobs: another port and class, and no names in the certificate": test.#ComponentRender & {
	definition: "gateway"
	context: {name: "ai-gateway", namespace: "platform"}
	parameter: spiffe: {port: 9443, className: "spire-system-spire", dnsNames: false}
	expect: {
		output: spec: listeners: [{name: "http"}, {name: "spiffe", port: 9443}]
		outputs: "spiffe-id"?: _|_
	}
}

"without spiffe there is one listener and nothing from SPIRE": test.#ComponentRender & {
	definition: "gateway"
	context: {name: "ai-gateway", namespace: "platform"}
	expect: {
		output: spec: listeners: [{name: "http"}]
		outputs: {
			parameters: spec: spiffe?: _|_
			"spiffe-id"?: _|_
		}
	}
}

"the SPIFFE listener cannot share the main listener's port": test.#ComponentRender & {
	definition: "gateway"
	context: {name: "ai-gateway", namespace: "platform"}
	parameter: {port: 8443, spiffe: {}}
	expect: error: _
}
