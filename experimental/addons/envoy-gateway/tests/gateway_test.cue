import "vela/test"

_gw: {
	definition: "../crates/envoy-gateway/v1alpha1/definitions/gateway"
	context: {name: "public", namespace: "web"}
}

"HTTP on port 80 by default, routes from its own namespace": test.#ComponentRender & _gw & {
	expect: output: {
		apiVersion: "gateway.networking.k8s.io/v1"
		kind:       "Gateway"
		metadata: name: "public"
		spec: {
			gatewayClassName: "envoy-gateway"
			listeners: [{name: "http", port: 80, protocol: "HTTP", allowedRoutes: namespaces: from: "Same", tls?: _|_}] @exact()
		}
	}
}

"an HTTPS listener ends TLS with the named Secret": test.#ComponentRender & _gw & {
	parameter: {
		gatewayClassName: "public"
		listeners: [{name: "https", port: 443, protocol: "HTTPS", hostname: "*.example.com", tlsSecret: "wildcard", allowedNamespaces: "All"}]
	}
	expect: output: spec: {
		gatewayClassName: "public"
		listeners: [{
			name:     "https"
			hostname: "*.example.com"
			tls: {mode: "Terminate", certificateRefs: [{kind: "Secret", name: "wildcard"}]}
			allowedRoutes: namespaces: from: "All"
		}]
	}
}

"refuses HTTPS without a Secret": test.#ComponentRender & _gw & {
	parameter: listeners: [{name: "https", port: 443, protocol: "HTTPS"}]
	expect: error: =~"listener https is HTTPS: give it a tlsSecret"
}

"refuses a Secret on HTTP": test.#ComponentRender & _gw & {
	parameter: listeners: [{name: "web", port: 80, tlsSecret: "x"}]
	expect: error: =~"listener web is HTTP, which takes no tlsSecret"
}

"healthy once Programmed, with its address and routes per listener": test.#ComponentStatus & _gw & {
	observed: output: status: {
		addresses: [{type: "IPAddress", value: "172.18.0.3"}]
		conditions: [{type: "Accepted", status: "True"}, {type: "Programmed", status: "True"}]
		listeners: [{name: "http", attachedRoutes: 2}]
	}
	expect: {healthy: true, message: "Programmed", details: {addresses: "172.18.0.3", "routes.http": "2"}}
}

"not healthy while no proxy has an address": test.#ComponentStatus & _gw & {
	observed: output: status: conditions: [{type: "Accepted", status: "True"}, {type: "Programmed", status: "False", reason: "AddressNotAssigned", message: "No addresses have been assigned to the Gateway"}]
	expect: {healthy: false, message: "Programmed: No addresses have been assigned to the Gateway"}
}

"a class no controller runs": test.#ComponentStatus & _gw & {
	observed: output: status: conditions: [{type: "Accepted", status: "Unknown", reason: "Pending", message: ""}]
	expect: {healthy: false, message: "Accepted: Pending"}
}

"waiting before Envoy Gateway reports": test.#ComponentStatus & _gw & {
	observed: output: status: {}
	expect: {healthy: false, message: "Waiting for Envoy Gateway"}
}
