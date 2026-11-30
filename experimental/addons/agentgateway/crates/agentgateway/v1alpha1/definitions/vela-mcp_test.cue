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
