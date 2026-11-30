"gateway": {
	type:        "component"
	description: "An agentgateway proxy: a Gateway that listens for LLM, MCP and agent traffic and sends it to the backends routed to it."
	attributes: {
		workload: type: "autodetects.core.oam.dev"
		status: {
			healthPolicy: #"""
				programmed: *false | bool
				if context.output.status != _|_ if context.output.status.conditions != _|_ {
					for c in context.output.status.conditions if c.type == "Programmed" && c.status == "True" {
						programmed: true
					}
				}
				isHealth: programmed
				"""#
			customStatus: #"""
				address: *"" | string
				if context.output.status != _|_ if context.output.status.addresses != _|_ if len(context.output.status.addresses) > 0 {
					address: context.output.status.addresses[0].value
				}
				if address != "" {
					message: "Listening on \(address):\(context.output.spec.listeners[0].port)"
				}
				if address == "" {
					message: "Waiting for the agentgateway controller to start the proxy"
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
			listeners: [{
				name: "http"
				port: parameter.port
				if parameter.tlsSecret == _|_ {
					protocol: "HTTP"
				}
				if parameter.tlsSecret != _|_ {
					protocol: "HTTPS"
					tls: certificateRefs: [{name: parameter.tlsSecret}]
				}
				allowedRoutes: namespaces: from: parameter.allowRoutesFrom
			}]
		}
	}

	parameter: {
		// +usage=Port the gateway listens on
		port: *8080 | int
		// +usage=Name of a TLS Secret in the application's namespace. The listener serves HTTPS with it; without it the listener serves HTTP
		tlsSecret?: string
		// +usage=Namespaces whose routes may attach to this gateway: Same for only the application's namespace, All for every namespace
		allowRoutesFrom: *"Same" | "All"
		// +usage=GatewayClass to use. The addon installs agentgateway
		gatewayClassName: *"agentgateway" | string
	}
}
