import "vela/test"

_deployment: {
	context: {name: "api", appName: "shop", namespace: "prod"}
	workload: {
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: name: "api"
		spec: template: spec: containers: [
			{name: "api", image: "shop-api:1.0", env: [{name: "PORT", value: "8080"}]},
			{name: "proxy", image: "envoy:1.30"},
		]
	}
}

// spiffe-workload-api

_socket: _deployment & {definition: "../definitions/spiffe-workload-api"}

"workload-api: the first container gets the socket and the env var": test.#TraitRender & _socket & {
	expect: output: spec: template: spec: {
		volumes: [{
			name: "spiffe-workload-api"
			csi: {driver: "csi.spiffe.io", readOnly: true}
		}]
		containers: [
			{
				name:  "api"
				image: "shop-api:1.0"
				volumeMounts: [{name: "spiffe-workload-api", mountPath: "/spiffe-workload-api", readOnly: true}]
				env: [
					{name: "PORT", value: "8080"},
					{name: "SPIFFE_ENDPOINT_SOCKET", value: "unix:///spiffe-workload-api/spire-agent.sock"},
				]
			},
			{name: "proxy", image: "envoy:1.30", volumeMounts?: _|_, env?: _|_},
		]
	}
}

"workload-api: named containers get the socket instead": test.#TraitRender & _socket & {
	parameter: {containers: ["proxy"], mountPath: "/run/spire", env: false}
	expect: output: spec: template: spec: containers: [
		{name: "api", volumeMounts?: _|_, env: [{name: "PORT"}]},
		{
			name: "proxy"
			volumeMounts: [{name: "spiffe-workload-api", mountPath: "/run/spire"}]
			env?: _|_
		},
	]
}

"workload-api: existing volumes and mounts are kept": test.#TraitRender & _socket & {
	workload: spec: template: spec: {
		volumes: [{name: "data", emptyDir: {}}]
		containers: [{volumeMounts: [{name: "data", mountPath: "/data"}]}, {}]
	}
	expect: output: spec: template: spec: {
		volumes: [{name: "data"}, {name: "spiffe-workload-api"}]
		containers: [{volumeMounts: [{name: "data"}, {name: "spiffe-workload-api"}]}, {}]
	}
}

// spiffe-helper

_helper: _deployment & {definition: "../definitions/spiffe-helper"}

"spiffe-helper: adds the init container, the sidecar and the shared volumes": test.#TraitRender & _helper & {
	expect: {
		output: spec: template: spec: {
			volumes: [
				{name: "spiffe-workload-api", csi: driver: "csi.spiffe.io"},
				{name: "spiffe-helper-config", configMap: name: "api-spiffe-helper"},
				{name: "spiffe-certs", emptyDir: medium: "Memory"},
			]
			initContainers: [{
				name:  "spiffe-helper-init"
				image: "ghcr.io/spiffe/spiffe-helper:0.12.4"
				args: ["-config", "/etc/spiffe-helper/helper.conf", "-daemon-mode=false"]
				volumeMounts: [
					{name: "spiffe-workload-api", mountPath: "/spiffe-workload-api", readOnly: true},
					{name: "spiffe-helper-config", mountPath: "/etc/spiffe-helper", readOnly: true},
					{name: "spiffe-certs", mountPath: "/spiffe-certs", readOnly?: _|_},
				]
				securityContext: {
					allowPrivilegeEscalation: false
					readOnlyRootFilesystem:   true
				}
				resources?: _|_
			}]
			containers: [
				{
					name:  "api"
					image: "shop-api:1.0"
					volumeMounts: [{name: "spiffe-certs", mountPath: "/var/run/secrets/spiffe", readOnly: true}]
				},
				{name: "proxy", volumeMounts?: _|_},
				{
					name:  "spiffe-helper"
					image: "ghcr.io/spiffe/spiffe-helper:0.12.4"
					args: ["-config", "/etc/spiffe-helper/helper.conf"]
					volumeMounts: [{name: "spiffe-workload-api"}, {name: "spiffe-helper-config"}, {name: "spiffe-certs"}]
				},
			]
		}
		outputs: "spiffe-helper-config": {
			kind: "ConfigMap"
			metadata: name: "api-spiffe-helper"
			data: "helper.conf": """
				agent_address = "/spiffe-workload-api/spire-agent.sock"
				cmd = ""
				cert_dir = "/spiffe-certs"
				svid_file_name = "tls.crt"
				svid_key_file_name = "tls.key"
				svid_bundle_file_name = "ca.crt"
				cert_file_mode = 0644
				key_file_mode = 0644
				include_federated_domains = false

				"""
		}
	}
}

"spiffe-helper: file names, modes, JWTs and federation reach the config": test.#TraitRender & _helper & {
	parameter: {
		certFileName:            "svid.pem"
		keyFileName:             "svid_key.pem"
		bundleFileName:          "bundle.pem"
		keyFileMode:             "0600"
		includeFederatedDomains: true
		jwtBundleFileName:       "jwks.json"
		jwtSVIDs: [
			{audience: "sts.amazonaws.com", fileName: "aws.jwt"},
			{audience: "vault", fileName: "vault.jwt"},
		]
	}
	expect: outputs: "spiffe-helper-config": data: "helper.conf": """
		agent_address = "/spiffe-workload-api/spire-agent.sock"
		cmd = ""
		cert_dir = "/spiffe-certs"
		svid_file_name = "svid.pem"
		svid_key_file_name = "svid_key.pem"
		svid_bundle_file_name = "bundle.pem"
		cert_file_mode = 0644
		key_file_mode = 0600
		include_federated_domains = true
		jwt_bundle_file_name = "jwks.json"
		jwt_bundle_file_mode = 0644
		jwt_svid_file_mode = 0600
		jwt_svids = [{jwt_audience = "sts.amazonaws.com", jwt_svid_file_name = "aws.jwt"}, {jwt_audience = "vault", jwt_svid_file_name = "vault.jwt"}]

		"""
}

"spiffe-helper: named containers, mount path, image and resources": test.#TraitRender & _helper & {
	parameter: {
		containers: ["api", "proxy"]
		mountPath: "/certs"
		image:     "registry.acme.io/spiffe-helper:0.12.4"
		resources: {requests: {cpu: "10m", memory: "16Mi"}, limits: memory: "32Mi"}
	}
	expect: output: spec: template: spec: {
		initContainers: [{
			image: "registry.acme.io/spiffe-helper:0.12.4"
			resources: {requests: {cpu: "10m", memory: "16Mi"}, limits: memory: "32Mi"}
		}]
		containers: [
			{name: "api", volumeMounts: [{name: "spiffe-certs", mountPath: "/certs"}]},
			{name: "proxy", volumeMounts: [{name: "spiffe-certs", mountPath: "/certs"}]},
			{name: "spiffe-helper", image: "registry.acme.io/spiffe-helper:0.12.4", resources: requests: cpu: "10m"},
		]
	}
}

"spiffe-helper: shares the socket volume with spiffe-workload-api": test.#TraitRender & _helper & {
	workload: spec: template: spec: volumes: [{
		name: "spiffe-workload-api"
		csi: {driver: "csi.spiffe.io", readOnly: true}
	}]
	expect: output: spec: template: spec: volumes: [
		{name: "spiffe-workload-api"},
		{name: "spiffe-helper-config"},
		{name: "spiffe-certs"},
	]
}

// The image's own user is root, which a namespace held to the restricted Pod
// Security level refuses.
"spiffe-helper: its containers meet the restricted Pod Security level": test.#TraitRender & _helper & {
	expect: output: spec: template: spec: {
		initContainers: [{
			name: "spiffe-helper-init"
			securityContext: {
				allowPrivilegeEscalation: false
				readOnlyRootFilesystem:   true
				runAsNonRoot:             true
				runAsUser:                65532
				runAsGroup:               65532
				capabilities: drop: ["ALL"]
				seccompProfile: type: "RuntimeDefault"
			}
		}]
		containers: [_, _, {
			name: "spiffe-helper"
			securityContext: {
				allowPrivilegeEscalation: false
				readOnlyRootFilesystem:   true
				runAsNonRoot:             true
				runAsUser:                65532
				runAsGroup:               65532
				capabilities: drop: ["ALL"]
				seccompProfile: type: "RuntimeDefault"
			}
		}]
	}
}

"spiffe-helper: the user it runs as can be chosen, but not root": test.#TraitRender & _helper & {
	parameter: runAsUser: 0
	expect: error: =~"runAsUser"
}

// The helper reads its configuration at start, so a change has to restart
// the pods.
"spiffe-helper: the pod template carries a hash of the configuration": test.#TraitRender & _helper & {
	expect: output: spec: template: metadata: annotations: "spiffe-helper/config-hash": =~"^[0-9a-f]{64}$"
}

// What cannot work is refused when the application is deployed, with its
// reason, where it used to fail on something unrelated.
"spiffe-helper: two files cannot have one name": test.#TraitRender & _helper & {
	parameter: {
		keyFileName: "tls.crt"
	}
	expect: error: =~"the files need names of their own"
}

"spiffe-helper: a token file cannot take the certificate's name": test.#TraitRender & _helper & {
	parameter: jwtSVIDs: [{audience: "sts.amazonaws.com", fileName: "tls.crt"}]
	expect: error: =~"the files need names of their own"
}

"spiffe-helper: a file mode has to be one": test.#TraitRender & _helper & {
	parameter: keyFileMode: "rw-r--r--"
	expect: error: =~"keyFileMode"
}

"spiffe-helper: the files are mounted at an absolute path": test.#TraitRender & _helper & {
	parameter: mountPath: "certs"
	expect: error: =~"mountPath"
}

"spiffe-helper: the files are not mounted over the container's root": test.#TraitRender & _helper & {
	parameter: mountPath: "/"
	expect: error: =~"mountPath"
}

"workload-api: the socket is mounted at an absolute path": test.#TraitRender & _socket & {
	parameter: mountPath: "socket"
	expect: error: =~"mountPath"
}

"workload-api: the socket is not mounted over the container's root": test.#TraitRender & _socket & {
	parameter: mountPath: "/"
	expect: error: =~"mountPath"
}
