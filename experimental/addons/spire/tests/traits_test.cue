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

// spiffe-id

_id: _deployment & {definition: "../definitions/spiffe-id"}

"spiffe-id: defaults to an ID per component, for the application's namespace": test.#TraitRender & _id & {
	expect: {
		// The workload is left alone.
		output: spec: template: spec: containers: [{name: "api", volumeMounts?: _|_}, {name: "proxy"}]
		outputs: "spiffe-id": {
			apiVersion: "spire.spiffe.io/v1alpha1"
			kind:       "ClusterSPIFFEID"
			metadata: name: "prod.shop.api"
			spec: {
				className:        "vela-spire"
				spiffeIDTemplate: "spiffe://{{ .TrustDomain }}/ns/{{ .PodMeta.Namespace }}/app/shop/component/api"
				podSelector: matchLabels: {
					"app.oam.dev/name":      "shop"
					"app.oam.dev/component": "api"
				}
				namespaceSelector: matchExpressions: [{
					key:      "kubernetes.io/metadata.name"
					operator: "In"
					values: ["prod"]
				}]
				autoPopulateDNSNames:       false
				dnsNameTemplates?:          _|_
				ttl?:                       _|_
				jwtTtl?:                    _|_
				federatesWith?:             _|_
				workloadSelectorTemplates?: _|_
			}
		}
	}
}

"spiffe-id: every parameter reaches the ClusterSPIFFEID": test.#TraitRender & _id & {
	parameter: {
		spiffeIDTemplate: "spiffe://{{ .TrustDomain }}/shop/api"
		dnsNames: ["api", "api.{{ .PodMeta.Namespace }}.svc.cluster.local"]
		autoPopulateDNSNames: true
		ttl:                  "1h"
		jwtTTL:               "5m"
		federatesWith: ["partner.example"]
		workloadSelectors: ["k8s:container-name:api"]
		namespaces: ["prod-eu", "prod-us"]
		className: "other"
	}
	expect: outputs: "spiffe-id": spec: {
		className:        "other"
		spiffeIDTemplate: "spiffe://{{ .TrustDomain }}/shop/api"
		dnsNameTemplates: ["api", "api.{{ .PodMeta.Namespace }}.svc.cluster.local"]
		autoPopulateDNSNames: true
		ttl:                  "1h"
		jwtTtl:               "5m"
		federatesWith: ["partner.example"]
		workloadSelectorTemplates: ["k8s:container-name:api"]
		namespaceSelector: matchExpressions: [{values: ["prod-eu", "prod-us"]}]
	}
}

"spiffe-id: healthy before the controller has reported": test.#TraitStatus & _id & {
	expect: {
		healthy: true
		message: "0 pods selected, 0 entry failures, 0 render failures"
	}
}

"spiffe-id: reports the pods it selected": test.#TraitStatus & _id & {
	observed: outputs: "spiffe-id": status: stats: {podsSelected: 3, entryFailures: 0, podEntryRenderFailures: 0}
	expect: {
		healthy: true
		message: "3 pods selected, 0 entry failures, 0 render failures"
	}
}

"spiffe-id: unhealthy when SPIRE rejects an entry": test.#TraitStatus & _id & {
	observed: outputs: "spiffe-id": status: stats: {podsSelected: 3, entryFailures: 2}
	expect: {
		healthy: false
		message: "3 pods selected, 2 entry failures, 0 render failures"
	}
}

"spiffe-id: unhealthy when a template does not render": test.#TraitStatus & _id & {
	observed: outputs: "spiffe-id": status: stats: {podsSelected: 1, podEntryRenderFailures: 1}
	expect: {
		healthy: false
		message: "1 pods selected, 0 entry failures, 1 render failures"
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
