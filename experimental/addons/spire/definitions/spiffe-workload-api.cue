"spiffe-workload-api": {
	type: "trait"
	annotations: {
		"definition.oam.dev/example-url": "https://raw.githubusercontent.com/kubevela/catalog/master/examples/spire/workload-api.yaml"
	}
	labels: {}
	description: "Mount the SPIFFE Workload API socket into the component's containers, for software that fetches its own SVIDs with a SPIFFE library, Envoy SDS or the spire-agent CLI."
	attributes: {
		podDisruptive: true
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "daemonsets.apps", "jobs.batch"]
	}
}
template: {
	targetContainers: [...string]
	if parameter.containers != _|_ {
		targetContainers: parameter.containers
	}
	if parameter.containers == _|_ {
		targetContainers: [context.output.spec.template.spec.containers[0].name]
	}

	patch: spec: template: spec: {
		// +patchKey=name
		volumes: [{
			name: "spiffe-workload-api"
			csi: {
				driver:   "csi.spiffe.io"
				readOnly: true
			}
		}]
		// +patchKey=name
		containers: [for t in targetContainers {
			name: t
			// +patchKey=name
			volumeMounts: [{
				name:      "spiffe-workload-api"
				mountPath: parameter.mountPath
				readOnly:  true
			}]
			if parameter.env {
				// +patchKey=name
				env: [{
					name:  "SPIFFE_ENDPOINT_SOCKET"
					value: "unix://\(parameter.mountPath)/spire-agent.sock"
				}]
			}
		}]
	}

	parameter: {
		// +usage=Directory the socket is mounted in. The socket is the file spire-agent.sock in it.
		mountPath: *"/spiffe-workload-api" | (string & =~"^/.+")
		// +usage=Names of the containers that get the socket. Each has to be a container of the component. Defaults to the component's first container.
		containers?: [...string]
		// +usage=Set SPIFFE_ENDPOINT_SOCKET in those containers, which the SPIFFE libraries read to find the socket.
		env: *true | bool
	}
}
