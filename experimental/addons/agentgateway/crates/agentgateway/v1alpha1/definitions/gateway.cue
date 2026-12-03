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
				programmed: *false | bool
				if context.output.status != _|_ if context.output.status.conditions != _|_ {
					for c in context.output.status.conditions if c.type == "Programmed" && c.status == "True" {
						programmed: true
					}
				}
				if address == "" && programmed {
					message: "The proxy is running. It has no outside address yet; reach it through its Service inside the cluster"
				}
				if address == "" && !programmed {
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
			infrastructure: parametersRef: {
				group: "agentgateway.dev"
				kind:  "AgentgatewayParameters"
				name:  context.name
			}
			listeners: [{
				port: parameter.port
				if parameter.tlsSecret == _|_ {
					name:     "http"
					protocol: "HTTP"
				}
				if parameter.tlsSecret != _|_ {
					name:     "https"
					protocol: "HTTPS"
					tls: certificateRefs: [{name: parameter.tlsSecret}]
				}
				allowedRoutes: {
					if parameter.allowNamespaces == _|_ {
						namespaces: from: parameter.allowRoutesFrom
					}
					if parameter.allowNamespaces != _|_ {
						namespaces: {
							from: "Selector"
							// Kubernetes sets this label on every namespace to the namespace's own
							// name, and nobody can change it, so it is a safe way to name namespaces.
							selector: matchExpressions: [{
								key:      "kubernetes.io/metadata.name"
								operator: "In"
								values:   parameter.allowNamespaces
							}]
						}
					}
					if parameter.models {
						kinds: [
							{group: "gateway.networking.k8s.io", kind: "HTTPRoute"},
							{group: "agentgateway.dev", kind:       "AgentgatewayModel"},
						]
					}
				}
			}]
		}
	}

	// Settings for the proxy that agentgateway starts for this gateway.
	outputs: parameters: {
		apiVersion: "agentgateway.dev/v1alpha1"
		kind:       "AgentgatewayParameters"
		metadata: name: context.name
		spec: {
			service: spec: {
				if parameter.exposure == "Cluster" {
					type: "ClusterIP"
				}
				if parameter.exposure == "External" {
					type: "LoadBalancer"
				}
			}
			if parameter.replicas != _|_ {
				deployment: spec: replicas: parameter.replicas
			}
			if parameter.resources != _|_ {
				resources: parameter.resources
			}
			if parameter.logLevel != _|_ {
				logging: level: parameter.logLevel
			}
		}
	}

	parameter: {
		// +usage=Where the gateway can be reached from: Cluster for only inside the cluster, External to ask the cluster for an outside address (a LoadBalancer). Add sign-in or api-keys before choosing External
		exposure: *"Cluster" | "External"
		// +usage=Port the gateway listens on
		port: *8080 | int
		// +usage=Name of a TLS Secret in the application's namespace. The listener serves HTTPS with it; without it the listener serves HTTP
		tlsSecret?: string
		// +usage=Namespaces whose routes may attach to this gateway: Same for only the application's namespace, All for every namespace
		allowRoutesFrom: *"Same" | "All"
		// +usage=Names of the namespaces whose routes may attach, for a gateway shared with chosen teams. Used instead of allowRoutesFrom. Include the gateway's own namespace if it has endpoints too
		allowNamespaces?: [...string]
		// +usage=Serve models by name on the gateway's /v1 API, so that model and model-router components can attach to it. Endpoints made with routes keep working
		models: *false | bool
		// +usage=Number of proxy pods. One when not set. Limits from usage-limit are counted by each pod on its own
		replicas?: int
		// +usage=CPU and memory for each proxy pod, as Kubernetes requests and limits
		resources?: {
			requests?: [string]: string
			limits?: [string]: string
		}
		// +usage=How much the proxy logs, such as info or debug. Every request is logged at info
		logLevel?: string
		// +usage=GatewayClass to use. The addon installs agentgateway
		gatewayClassName: *"agentgateway" | string
	}
}
