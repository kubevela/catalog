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
				allowedRoutes: _allowedRoutes
			}, if parameter.spiffe != _|_ {
				{
					// Callers must present a certificate from the same SPIRE trust domain.
					// The gateway's own certificate comes from SPIRE too.
					name:     "spiffe"
					port:     parameter.spiffe.port
					protocol: "HTTPS"
					tls: {
						mode: "Terminate"
						options: "agentgateway.dev/tls-certificate-source": "SPIFFE"
					}
					allowedRoutes: _allowedRoutes
				}
			}]
		}
	}

	// Who may attach endpoints. The same for every listener.
	_allowedRoutes: {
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

	_errorTheSpiffeListenerNeedsItsOwnPort: true
	_errorTheSpiffeListenerNeedsItsOwnPort: parameter.spiffe == _|_ || parameter.spiffe.port != parameter.port

	// Registers the gateway's proxy with SPIRE so that its certificate carries the
	// names of its Service, and ordinary TLS clients can check them. The ID itself
	// is fixed: the namespace and service account the proxy runs as.
	if parameter.spiffe != _|_ if parameter.spiffe.dnsNames {
		outputs: "spiffe-id": {
			apiVersion: "spire.spiffe.io/v1alpha1"
			kind:       "ClusterSPIFFEID"
			metadata: name: "\(context.namespace).gateway.\(context.name)"
			spec: {
				className: parameter.spiffe.className
				namespaceSelector: matchExpressions: [{
					key:      "kubernetes.io/metadata.name"
					operator: "In"
					values: [context.namespace]
				}]
				podSelector: matchLabels: "gateway.networking.k8s.io/gateway-name": context.name
				spiffeIDTemplate: "spiffe://{{ .TrustDomain }}/ns/{{ .PodMeta.Namespace }}/sa/{{ .PodSpec.ServiceAccountName }}"
				dnsNameTemplates: [
					"\(context.name).\(context.namespace)",
					"\(context.name).\(context.namespace).svc",
					"\(context.name).\(context.namespace).svc.cluster.local",
				]
			}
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
			if parameter.spiffe != _|_ {
				// Mounts the SPIRE socket into the proxy, from the SPIFFE CSI driver.
				spiffe: {}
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
		// +usage=Add a second listener for workloads that prove who they are with a SPIFFE certificate from SPIRE (mutual TLS), with no token or key. Needs SPIRE and its CSI driver on the cluster, such as from the spire addon. Write spiffe: {} to turn it on with the defaults
		spiffe?: {
			// +usage=Port of the SPIFFE listener
			port: *8443 | int
			// +usage=Put the names of the gateway's Service in its certificate, so that ordinary TLS clients can check it by name. Creates a ClusterSPIFFEID for the gateway's proxy
			dnsNames: *true | bool
			// +usage=Class of the SPIRE controller manager that registers identities, used with dnsNames. vela-spire is the spire addon's
			className: *"vela-spire" | string
		}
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
