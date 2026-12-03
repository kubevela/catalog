import "vela/test"

_kubevela: {
	definition: "vela-mcp"
	context: name: "kubevela"
	parameter: serviceAccount: "vela-mcp"
}

"a pod that copies the vela CLI in and serves it over HTTP, and a Service": test.#ComponentRender & _kubevela & {
	expect: {
		output: {
			kind: "Deployment"
			spec: template: spec: {
				serviceAccountName: "vela-mcp"
				initContainers: [{
					image: "oamdev/vela-cli:v1.12.0-alpha.3"
					command: ["/bin/sh", "-c", "cp /bin/vela /vela/vela"]
				}]
				containers: [{
					image: "cr.agentgateway.dev/agentgateway:v1.7.0"
					args: ["-c", "{\"mcp\":{\"port\":3000,\"targets\":[{\"name\":\"vela\",\"stdio\":{\"cmd\":\"/vela/vela\",\"args\":[\"mcp\"]}}]}}"]
					ports: [{containerPort: 3000}]
				}]
			}
		}
		outputs: service: {
			kind: "Service"
			metadata: name: "kubevela"
			spec: ports: [{port: 3000, targetPort: 3000}]
		}
	}
}

"namespaces become --namespace flags, and the CLI version follows the cluster": test.#ComponentRender & _kubevela & {
	parameter: {
		namespaces: ["team-a", "team-b"]
		velaVersion: "v1.12.0"
	}
	expect: output: spec: template: spec: {
		initContainers: [{image: "oamdev/vela-cli:v1.12.0"}]
		containers: [{
			args: ["-c", =~"\"args\":\\[\"mcp\",\"--namespace=team-a\",\"--namespace=team-b\"\\]"]
		}]
	}
}

"healthy when the pod is ready": test.#ComponentStatus & _kubevela & {
	observed: output: status: {replicas: 1, readyReplicas: 1}
	expect: {
		healthy: true
		message: "vela mcp is served by Service kubevela on port 3000"
	}
}

"not healthy before that": test.#ComponentStatus & _kubevela & {
	expect: {
		healthy: false
		message: "Waiting for the vela mcp pod to be ready"
	}
}

"only gateway proxies may reach the server, and it is ready only when it answers": test.#ComponentRender & _kubevela & {
	expect: {
		output: spec: template: spec: containers: [{
			readinessProbe: tcpSocket: port: 3000
			securityContext: {allowPrivilegeEscalation: false, capabilities: drop: ["ALL"]}
			resources: requests: {cpu: "50m", memory: "128Mi"}
		}]
		outputs: "network-policy": {
			apiVersion: "networking.k8s.io/v1"
			kind:       "NetworkPolicy"
			metadata: name: "kubevela"
			spec: {
				podSelector: matchLabels: "app.oam.dev/component": "kubevela"
				policyTypes: ["Ingress"]
				ingress: [{
					from: [{
						namespaceSelector: {}
						podSelector: matchExpressions: [{key: "gateway.networking.k8s.io/gateway-name", operator: "Exists"}]
					}]
					ports: [{port: 3000}]
				}]
			}
		}
	}
}

"allowGateways narrows it to the named gateways": test.#ComponentRender & _kubevela & {
	parameter: allowGateways: [{name: "ai-gateway", namespace: "platform"}]
	expect: outputs: "network-policy": spec: ingress: [{
		from: [{
			namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "platform"
			podSelector: matchLabels: "gateway.networking.k8s.io/gateway-name": "ai-gateway"
		}]
	}]
}

"networkPolicy: false leaves the server reachable by any pod": test.#ComponentRender & _kubevela & {
	parameter: networkPolicy: false
	expect: outputs: "network-policy"?: _|_
}
