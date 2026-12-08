gateway: {
	type:        "component"
	description: "A Gateway API Gateway that Envoy Gateway runs Envoy proxies for, with the listeners routes attach to."
	attributes: {
		workload: {
			definition: {
				apiVersion: "gateway.networking.k8s.io/v1"
				kind:       "Gateway"
			}
			type: "gateways.gateway.networking.k8s.io"
		}
		status: {
			healthPolicy: #"""
				_conditions: *context.output.status.conditions | []
				isHealth: len([for c in _conditions if c.type == "Programmed" && c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				_conditions: *context.output.status.conditions | []
				_down: [for t in ["Accepted", "Programmed"] for c in _conditions if c.type == t && c.status != "True" {c}]
				message: [
					for c in _down if c.message != _|_ if c.message != "" {"\(c.type): \(c.message)"},
					for c in _down if c.reason != _|_ {"\(c.type): \(c.reason)"},
					for c in _conditions if c.type == "Programmed" && c.status == "True" {"Programmed"},
					"Waiting for Envoy Gateway",
				][0]
				"""#
			details: #"""
				import "strings"

				if context.output.status.addresses != _|_ {addresses: strings.Join([for a in context.output.status.addresses {a.value}], ",")}
				if context.output.status.listeners != _|_ for l in context.output.status.listeners {
					"routes.\(l.name)": "\(l.attachedRoutes)"
				}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "gateway.networking.k8s.io/v1"
		kind:       "Gateway"
		metadata: name: context.name
		spec: {
			gatewayClassName: parameter.gatewayClassName
			listeners: [for l in parameter.listeners {
				name:     l.name
				port:     l.port
				protocol: l.protocol
				if l.hostname != _|_ {hostname: l.hostname}
				if l.tlsSecret != _|_ {
					tls: {mode: "Terminate", certificateRefs: [{kind: "Secret", name: l.tlsSecret}]}
				}
				allowedRoutes: namespaces: from: l.allowedNamespaces
			}]
		}
	}

	errs: [
		for l in parameter.listeners if l.protocol == "HTTPS" && l.tlsSecret == _|_ {"listener \(l.name) is HTTPS: give it a tlsSecret"},
		for l in parameter.listeners if l.protocol == "HTTP" && l.tlsSecret != _|_ {"listener \(l.name) is HTTP, which takes no tlsSecret: make it HTTPS"},
	]

	parameter: {
		// +usage=GatewayClass that runs the Gateway: the one the envoy-gateway addon creates, unless it was given another name
		// +ui:label=Gateway Class
		gatewayClassName: *"envoy-gateway" | string
		// +usage=Ports the Gateway listens on, each for HTTP or HTTPS. Default: HTTP on port 80
		// +ui:label=Listeners
		// +ui:rowKey=name
		// +ui:itemLabel=name
		listeners: *[{name: "http", port: 80, protocol: "HTTP", allowedNamespaces: "Same"}] | [...{
			// +usage=Listener name, which a route's sectionName may name
			// +ui:label=Name
			name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			// +usage=Port the Envoy proxies' Service listens on
			// +ui:label=Port
			port: int & >=1 & <=65535
			// +usage=HTTP, or HTTPS with TLS ended at the Gateway
			// +ui:label=Protocol
			protocol: *"HTTP" | "HTTPS"
			// +usage=Host name the listener answers for, such as *.example.com. Default: any
			// +ui:label=Hostname
			// +ui:placeholder=shop.example.com
			hostname?: string
			// +usage=Secret in the component's namespace with the TLS certificate and key, for HTTPS
			// +ui:label=TLS Secret
			// +ui:type=SecretSelect
			tlsSecret?: string
			// +usage=Namespaces whose routes may attach: Same, the Gateway's own, or All
			// +ui:advanced
			// +ui:label=Allowed Namespaces
			allowedNamespaces: *"Same" | "All"
		}]
	}
}
