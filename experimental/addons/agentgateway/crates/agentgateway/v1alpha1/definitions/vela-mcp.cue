import "encoding/json"

"vela-mcp": {
	type:        "component"
	description: "KubeVela's own MCP server, running in the cluster and served over HTTP, so agents can inspect Applications through a gateway. Add the mcp-route trait to serve it and tool-access to limit its tools."
	attributes: {
		workload: definition: {
			apiVersion: "apps/v1"
			kind:       "Deployment"
		}
		status: {
			healthPolicy: #"""
				ready: *0 | int
				if context.output.status != _|_ if context.output.status.readyReplicas != _|_ {
					ready: context.output.status.readyReplicas
				}
				isHealth: ready > 0
				"""#
			customStatus: #"""
				ready: *0 | int
				if context.output.status != _|_ if context.output.status.readyReplicas != _|_ {
					ready: context.output.status.readyReplicas
				}
				if ready > 0 {
					message: "vela mcp is served by Service \(context.name) on port \(context.outputs.service.spec.ports[0].port)"
				}
				if ready == 0 {
					message: "Waiting for the vela mcp pod to be ready"
				}
				"""#
		}
	}
}

template: {
	// vela mcp speaks MCP over stdio only. A standalone agentgateway in the same
	// container starts it and serves it over HTTP.
	_bridge: {
		mcp: {
			port: parameter.port
			targets: [{
				name: "vela"
				stdio: {
					cmd: "/vela/vela"
					args: ["mcp", for n in parameter.namespaces {"--namespace=\(n)"}]
				}
			}]
		}
	}

	output: {
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: name: context.name
		spec: {
			replicas: 1
			selector: matchLabels: "app.oam.dev/component": context.name
			template: {
				metadata: labels: "app.oam.dev/component": context.name
				spec: {
					serviceAccountName: parameter.serviceAccount
					initContainers: [{
						name:  "copy-vela"
						image: "\(parameter.velaImage):\(parameter.velaVersion)"
						command: ["/bin/sh", "-c", "cp /bin/vela /vela/vela"]
						volumeMounts: [{name: "vela", mountPath: "/vela"}]
					}]
					containers: [{
						name:  "vela-mcp"
						image: parameter.bridgeImage
						args: ["-c", json.Marshal(_bridge)]
						env: [{name: "HOME", value: "/tmp"}]
						ports: [{name: "mcp", containerPort: parameter.port}]
						readinessProbe: {
							tcpSocket: port: parameter.port
							periodSeconds: 5
						}
						securityContext: {
							allowPrivilegeEscalation: false
							capabilities: drop: ["ALL"]
						}
						resources: requests: {cpu: "50m", memory: "128Mi"}
						volumeMounts: [
							{name: "vela", mountPath: "/vela"},
							{name: "tmp", mountPath: "/tmp"},
						]
					}]
					volumes: [
						{name: "vela", emptyDir: {}},
						{name: "tmp", emptyDir: {}},
					]
				}
			}
		}
	}

	outputs: service: {
		apiVersion: "v1"
		kind:       "Service"
		metadata: name: context.name
		spec: {
			selector: "app.oam.dev/component": context.name
			ports: [{name: "mcp", port: parameter.port, targetPort: parameter.port}]
		}
	}

	// The server has no sign-in of its own and reads the cluster as its
	// ServiceAccount, so only gateway proxies may connect to it. Everything else
	// must come through a gateway, where sign-in and tool-access apply.
	if parameter.networkPolicy {
		outputs: "network-policy": {
			apiVersion: "networking.k8s.io/v1"
			kind:       "NetworkPolicy"
			metadata: name: context.name
			spec: {
				podSelector: matchLabels: "app.oam.dev/component": context.name
				policyTypes: ["Ingress"]
				ingress: [{
					from: [
						if len(parameter.allowGateways) == 0 {
							{
								namespaceSelector: {}
								podSelector: matchExpressions: [{key: "gateway.networking.k8s.io/gateway-name", operator: "Exists"}]
							}
						},
						for g in parameter.allowGateways {
							{
								if g.namespace != _|_ {
									namespaceSelector: matchLabels: "kubernetes.io/metadata.name": g.namespace
								}
								podSelector: matchLabels: "gateway.networking.k8s.io/gateway-name": g.name
							}
						},
					]
					ports: [{port: parameter.port}]
				}]
			}
		}
	}

	parameter: {
		// +usage=Let only gateway proxies connect to the server, with a NetworkPolicy. The server has no sign-in of its own, so with false any pod in the cluster can use every tool. Needs a cluster network that enforces NetworkPolicy
		networkPolicy: *true | bool
		// +usage=The gateways whose proxies may connect. Any gateway proxy in the cluster when empty
		allowGateways: *[] | [...{
			// +usage=Name of the Gateway
			name: string
			// +usage=Namespace of the Gateway, when it is not the application's own
			namespace?: string
		}]
		// +usage=ServiceAccount the server runs as. Its RBAC decides what agents can read, so give it only what they should see. The component does not create it
		serviceAccount: string
		// +usage=Version of the vela CLI to run. Use the version of KubeVela on the cluster
		velaVersion: *"v1.12.0-alpha.3" | string
		// +usage=Namespaces the server may read Applications, resources and logs from. Every namespace the ServiceAccount can read when empty
		namespaces: *[] | [...string]
		// +usage=Port the server listens on
		port: *3000 | int
		// +usage=Image that holds the vela CLI
		velaImage: *"oamdev/vela-cli" | string
		// +usage=Image of the agentgateway proxy that turns the server's stdio into HTTP
		bridgeImage: *"cr.agentgateway.dev/agentgateway:v1.7.0" | string
	}
}
