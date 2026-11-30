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
