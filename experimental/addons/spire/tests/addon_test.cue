import "vela/test"

"enables with defaults": test.#AddonRender & {
	addon: ".."
	expect: {
		application: {
			kind: "Application"
			metadata: name: "addon-spire"
			spec: policies: [
				// No namespace override: helmchart places its release itself.
				{type: "topology", properties: {namespace?: _|_, clusterLabelSelector: {}}},
				{type: "take-over"},
				{type: "shared-resource"},
				{type: "garbage-collect", properties: rules: [{strategy: "never"}]},
			]
		}
		components: {
			"spire-ns": {
				type: "k8s-objects"
				properties: objects: [{
					kind: "Namespace"
					metadata: {
						name: "spire-system"
						labels: "pod-security.kubernetes.io/enforce": "privileged"
					}
				}, {
					kind: "Namespace"
					metadata: name: "spire-server"
				}]
			}
			"spire-crds": {
				type: "helmchart"
				dependsOn: ["spire-ns"]
				properties: {
					chart: {
						source:  "spire-crds"
						repoURL: "https://spiffe.github.io/helm-charts-hardened/"
						version: "0.6.1"
					}
					release: {name: "spire-crds", namespace: "spire-server"}
				}
			}
			spire: {
				type: "helmchart"
				dependsOn: ["spire-crds"]
				properties: {
					chart: {
						source:  "spire"
						repoURL: "https://spiffe.github.io/helm-charts-hardened/"
						version: "0.31.1"
					}
					release: {name: "spire", namespace: "spire-server"}
					values: {
						global: spire: {
							trustDomain: "example.org"
							clusterName: "example-cluster"
							jwtIssuer?:  _|_
						}
						"spire-server": controllerManager: {
							className: "vela-spire"
							identities: clusterSPIFFEIDs: default: {
								enabled:          true
								spiffeIDTemplate: "spiffe://{{ .TrustDomain }}/ns/{{ .PodMeta.Namespace }}/sa/{{ .PodSpec.ServiceAccountName }}"
							}
						}
						"spiffe-oidc-discovery-provider": enabled: false
						"spire-server": tornjak: enabled: false
						"tornjak-frontend": enabled:      false
					}
				}
			}
		}
		definitions: {
			TraitDefinition: {
				"spiffe-workload-api": kind: "TraitDefinition"
				"spiffe-helper": kind:       "TraitDefinition"
				// Generated from the parameters: see the auxiliaries.
				"spiffe-id"?: _|_
			}
			// Federation is an addon parameter, not something an application adds.
			ComponentDefinition?: _|_
		}
	}
}

"parameters reach the chart": test.#AddonRender & {
	addon: ".."
	parameter: {
		namespace:             "identity-nodes"
		serverNamespace:       "identity"
		trustDomain:           "prod.acme.io"
		clusterName:           "prod-eu"
		defaultIdentity:       false
		oidcDiscoveryProvider: true
		jwtIssuer:             "https://oidc.acme.io"
		clusters: ["local", "edge"]
	}
	expect: {
		application: spec: policies: [
			{type: "topology", properties: {
				namespace?: _|_
				clusters: ["local", "edge"]
				clusterLabelSelector?: _|_
			}},
			{}, {}, {},
		]
		components: {
			"spire-ns": properties: objects: [{metadata: name: "identity-nodes"}, {metadata: name: "identity"}]
			"spire-crds": properties: release: namespace: "identity"
			spire: properties: {
				release: namespace: "identity"
				values: {
					global: spire: {
						trustDomain: "prod.acme.io"
						clusterName: "prod-eu"
						jwtIssuer:   "https://oidc.acme.io"
					}
					"spire-server": controllerManager: identities: clusterSPIFFEIDs: default: enabled: false
					"spiffe-oidc-discovery-provider": enabled: true
				}
			}
		}
	}
}

"extra values are added to the chart's": test.#AddonRender & {
	addon: ".."
	parameter: values: {
		global: spire: caSubject: organization: "Acme"
		"spire-server": {
			replicaCount: 3
			dataStore: sql: databaseType: "postgres"
		}
	}
	expect: components: spire: properties: values: {
		global: spire: {
			trustDomain: "example.org"
			caSubject: organization: "Acme"
		}
		"spire-server": {
			replicaCount: 3
			controllerManager: className: "vela-spire"
		}
	}
}

"an extra value overrides a parameter left at its default": test.#AddonRender & {
	addon: ".."
	parameter: values: global: spire: trustDomain: "other.org"
	expect: components: spire: properties: values: global: spire: trustDomain: "other.org"
}

"an extra value cannot contradict a parameter that was set": test.#AddonRender & {
	addon: ".."
	parameter: {
		trustDomain: "prod.acme.io"
		values: global: spire: trustDomain: "other.org"
	}
	expect: error: =~"trustDomain"
}

"an extra value cannot change the controller manager's class": test.#AddonRender & {
	addon: ".."
	parameter: values: "spire-server": controllerManager: className: "mine"
	expect: error: =~"className"
}

"tornjak installs its backend and frontend": test.#AddonRender & {
	addon: ".."
	parameter: tornjak: enabled: true
	expect: components: spire: properties: values: {
		"spire-server": tornjak: enabled: true
		"tornjak-frontend": {
			enabled:      true
			apiServerURL: "http://localhost:10000"
		}
	}
}

"tornjak's backend URL can be another port-forward of the browser's": test.#AddonRender & {
	addon: ".."
	parameter: tornjak: {enabled: true, apiServerURL: "http://localhost:18000"}
	expect: components: spire: properties: values: "tornjak-frontend": apiServerURL: "http://localhost:18000"
}

"a backend URL alone does not install tornjak": test.#AddonRender & {
	addon: ".."
	parameter: tornjak: apiServerURL: "https://tornjak-api.acme.io"
	expect: components: spire: properties: values: {
		"spire-server": tornjak: enabled: false
		"tornjak-frontend": enabled:      false
	}
}

_okta: tornjak: {
	enabled: true
	auth: {
		issuerURL:  "https://acme.okta.com/oauth2/default"
		clientID:   "0oa1b2c3"
		secretName: "tornjak-oidc"
		host:       "tornjak.acme.io"
		...
	}
}

// The same, admitting every user the provider authenticates: who may sign in
// has to be said.
_oktaAny: _okta & {tornjak: auth: emailDomains: ["*"]}

// Without a sign-in nothing is exposed, and the backend's ports are still
// closed to every pod: a port-forward does not come through the pod network.
"tornjak without auth gets no proxy, and a policy that lets no pod reach the backend": test.#AddonRender & {
	addon: ".."
	parameter: tornjak: enabled: true
	expect: components: {
		"tornjak-auth"?: _|_
		"tornjak-policy": properties: objects: [{
			kind: "NetworkPolicy"
			spec: {
				podSelector: matchLabels: "app.kubernetes.io/name": "server"
				ingress: [{
					ports: [
						{port: 1, endPort:     9999},
						{port: 10001, endPort: 10442},
						{port: 10444, endPort: 65535},
					]
				}]
			}
		}]
		spire: {
			dependsOn: ["spire-crds", "tornjak-policy"]
			properties: values: "spire-server": nameOverride: "server"
		}
	}
}

"auth: who may sign in has to be said": test.#AddonRender & {
	addon: ".."
	parameter: _okta
	expect: error: =~"tornjak.auth needs emailDomains or allowedGroups"
}

// An empty list names nobody, and must not turn into everybody.
"auth: an empty list of groups is not a list of groups": test.#AddonRender & {
	addon: ".."
	parameter: _okta & {tornjak: auth: allowedGroups: []}
	expect: error: =~"tornjak.auth needs emailDomains or allowedGroups"
}

"auth: nor an empty list of domains": test.#AddonRender & {
	addon: ".."
	parameter: _okta & {tornjak: auth: {emailDomains: [], allowedGroups: []}}
	expect: error: =~"tornjak.auth needs emailDomains or allowedGroups"
}

"auth: with groups alone, any address in one of them": test.#AddonRender & {
	addon: ".."
	parameter: _okta & {tornjak: auth: allowedGroups: ["spire-admins"]}
	expect: components: "tornjak-auth": properties: objects: [{spec: template: spec: containers: [{args: [
		_, _, _, _, _,
		"--email-domain=*",
		"--allowed-group=spire-admins",
		...,
	]}]}, ...]
}

// Tornjak comes with its policy or not at all.
"an extra value cannot install tornjak behind the parameter's back": test.#AddonRender & {
	addon: ".."
	parameter: values: "spire-server": tornjak: enabled: true
	expect: error: =~"tornjak"
}

"an extra value cannot install tornjak's frontend either": test.#AddonRender & {
	addon: ".."
	parameter: values: "tornjak-frontend": enabled: true
	expect: error: =~"tornjak-frontend"
}

// The parameter refuses a format without the pod's namespace; an extra value
// must not be a way round that.
"an extra value cannot change the default identity's format": test.#AddonRender & {
	addon: ".."
	parameter: values: "spire-server": controllerManager: identities: clusterSPIFFEIDs: default: spiffeIDTemplate: "spiffe://x/{{ index .PodMeta.Labels \"app\" }}"
	expect: error: =~"spiffeIDTemplate"
}

"chart values can come from a Secret on the control plane": test.#AddonRender & {
	addon: ".."
	parameter: {
		restartOnUpgrade: false
		valuesFrom: [{kind: "Secret", name: "spire-values"}, {kind: "ConfigMap", name: "spire-more", key: "extra.yaml", optional: true}]
	}
	expect: components: spire: properties: valuesFrom: [
		{kind: "Secret", name:    "spire-values"},
		{kind: "ConfigMap", name: "spire-more", key: "extra.yaml", optional: true},
	]
}

"without valuesFrom the chart reads none": test.#AddonRender & {
	addon: ".."
	expect: components: spire: properties: valuesFrom?: _|_
}

"the trust domain has to be one SPIFFE accepts": test.#AddonRender & {
	addon: ".."
	parameter: trustDomain: "Not A Domain!"
	expect: error: =~"trustDomain"
}

"SPIRE cannot be installed into a namespace Kubernetes or KubeVela owns": test.#AddonRender & {
	addon: ".."
	parameter: serverNamespace: "default"
	expect: error: =~"serverNamespace cannot be one Kubernetes or KubeVela owns"
}

"nor its node parts": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "kube-system"
	expect: error: =~"undefined field: \"namespace cannot be one Kubernetes or KubeVela owns"
}

// It used to install nothing and say nothing.
"auth settings without tornjak.enabled are refused": test.#AddonRender & {
	addon: ".."
	parameter: tornjak: auth: _oktaAny.tornjak.auth
	expect: error: =~"tornjak.auth is set but tornjak.enabled is not"
}

"auth: a backend URL of the browser's own is not used behind the sign-in": test.#AddonRender & {
	addon: ".."
	parameter: _oktaAny & {tornjak: apiServerURL: "https://tornjak-api.acme.io"}
	expect: error: =~"tornjak.apiServerURL is not used with tornjak.auth"
}

// Every combination that cannot work is reported at once, each with its reason.
"several wrong combinations are reported together": test.#AddonRender & {
	addon: ".."
	parameter: {
		namespace: "kube-system"
		tornjak: auth: _oktaAny.tornjak.auth
	}
	expect: error: =~"(namespace cannot be one Kubernetes.* \\| .*tornjak.auth is set but tornjak.enabled is not|tornjak.auth is set but tornjak.enabled is not.* \\| .*namespace cannot be one Kubernetes)"
}

"tornjak with auth is served by a sign-in proxy on one host": test.#AddonRender & {
	addon: ".."
	parameter: _oktaAny
	expect: components: {
		spire: properties: values: {
			"spire-server": tornjak: enabled: true
			// The browser calls the backend on the host it loaded the frontend from.
			"tornjak-frontend": apiServerURL: "https://tornjak.acme.io"
		}
		// The policy is in place before the chart creates the backend.
		spire: dependsOn: ["spire-crds", "tornjak-policy"]
		"tornjak-policy": {
			type: "k8s-objects"
			dependsOn: ["spire-ns"]
			properties: objects: [
				{
					kind: "NetworkPolicy"
					spec: {
						podSelector: matchLabels: {"app.kubernetes.io/name": "server", "app.kubernetes.io/instance": "spire"}
						ingress: [
							// Everything but the backend's ports, from anywhere.
							{
								from?: _|_
								ports: [{port: 1, endPort: 9999}, {port: 10001, endPort: 10442}, {port: 10444, endPort: 65535}]
							},
							// The backend's ports, from the proxy only.
							{
								from: [{podSelector: matchLabels: "app.kubernetes.io/name": "tornjak-auth"}]
								ports: [{port: 10000}, {port: 10443}]
							},
						]
					}
				},
			]
		}
		"tornjak-auth": {
			type: "k8s-objects"
			dependsOn: ["spire"]
			properties: objects: [
				{
					kind: "Deployment"
					spec: template: spec: containers: [{
						image: "quay.io/oauth2-proxy/oauth2-proxy:v7.15.6"
						args: [
							"--provider=oidc",
							"--oidc-issuer-url=https://acme.okta.com/oauth2/default",
							"--client-id=0oa1b2c3",
							"--redirect-url=https://tornjak.acme.io/oauth2/callback",
							"--scope=openid email profile",
							"--email-domain=*",
							"--http-address=0.0.0.0:4180",
							"--reverse-proxy=true",
							"--skip-provider-button=true",
							"--cookie-secure=true",
							"--upstream=http://spire-tornjak-backend:10000/api/",
							"--upstream=http://spire-tornjak-frontend:3000/",
						]
						// Secrets come from the Secret, never from a parameter.
						env: [
							{name: "OAUTH2_PROXY_CLIENT_SECRET", valueFrom: secretKeyRef: {name: "tornjak-oidc", key: "client-secret"}},
							{name: "OAUTH2_PROXY_COOKIE_SECRET", valueFrom: secretKeyRef: {name: "tornjak-oidc", key: "cookie-secret"}},
						]
					}]
				},
				{kind: "Service", metadata: namespace: "spire-server", spec: ports: [{port: 80, targetPort: "http"}]},
				{
					kind: "Ingress"
					spec: {
						ingressClassName?: _|_
						tls?:              _|_
						rules: [{host: "tornjak.acme.io", http: paths: [{backend: service: name: "tornjak-auth"}]}]
					}
				},
			]
		}
	}
}

"auth: groups, domains, class, certificate and extra flags": test.#AddonRender & {
	addon: ".."
	parameter: _okta & {tornjak: auth: {
		emailDomains: ["acme.io", "acme.com"]
		allowedGroups: ["spire-admins"]
		scope:            "openid email profile groups"
		ingressClassName: "nginx"
		tlsSecretName:    "tornjak-tls"
		extraArgs: ["--oidc-groups-claim=roles"]
	}}
	expect: components: "tornjak-auth": properties: objects: [
		{spec: template: spec: containers: [{args: [
			"--provider=oidc",
			"--oidc-issuer-url=https://acme.okta.com/oauth2/default",
			"--client-id=0oa1b2c3",
			"--redirect-url=https://tornjak.acme.io/oauth2/callback",
			"--scope=openid email profile groups",
			"--email-domain=acme.io",
			"--email-domain=acme.com",
			"--allowed-group=spire-admins",
			"--http-address=0.0.0.0:4180",
			"--reverse-proxy=true",
			"--skip-provider-button=true",
			"--cookie-secure=true",
			"--upstream=http://spire-tornjak-backend:10000/api/",
			"--upstream=http://spire-tornjak-frontend:3000/",
			"--oidc-groups-claim=roles",
		]}]},
		{},
		{spec: {
			ingressClassName: "nginx"
			tls: [{hosts: ["tornjak.acme.io"], secretName: "tornjak-tls"}]
		}},
	]
}

"auth needs the issuer, client, secret and host": test.#AddonRender & {
	addon: ".."
	parameter: tornjak: {enabled: true, auth: host: "tornjak.acme.io"}
	expect: error: _
}

"an existing namespace is left alone": test.#AddonRender & {
	addon: ".."
	parameter: {namespace: "identity-nodes", serverNamespace: "identity", createNamespace: false}
	expect: components: {
		"spire-ns"?: _|_
		"spire-crds": {
			dependsOn?: _|_
			properties: {
				release: namespace: "identity"
				// Helm must not create it either.
				options: createNamespace: false
			}
		}
		spire: properties: options: createNamespace: false
	}
}

"auth: the proxy image can come from another registry": test.#AddonRender & {
	addon: ".."
	parameter: _oktaAny & {tornjak: auth: image: "registry.acme.io/oauth2-proxy:v7.15.6"}
	expect: components: "tornjak-auth": properties: objects: [
		{spec: template: spec: containers: [{image: "registry.acme.io/oauth2-proxy:v7.15.6"}]},
		{}, {},
	]
}

"auth in an existing namespace: the policy waits for nothing": test.#AddonRender & {
	addon: ".."
	parameter: _oktaAny & {createNamespace: false}
	expect: components: {
		"tornjak-policy": dependsOn?: _|_
		spire: dependsOn: ["spire-crds", "tornjak-policy"]
	}
}

// The spiffe-id trait is generated, so that it hands out IDs in the format
// the addon was enabled with.
"spiffe-id: without a format of the platform's, an ID per component in the pod's namespace": test.#AddonRender & {
	addon: ".."
	expect: auxiliaries: [{
		apiVersion: "core.oam.dev/v1beta1"
		kind:       "TraitDefinition"
		metadata: {name: "spiffe-id", namespace: "vela-system"}
		spec: {
			appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "daemonsets.apps", "jobs.batch", "cronjobs.batch"]
			podDisruptive: false
			schematic: cue: template: =~#"spiffeIDTemplate: "spiffe://\{\{ \.TrustDomain \}\}/ns/\{\{ \.PodMeta\.Namespace \}\}/app/\\\(context\.appName\)/component/\\\(context\.name\)"\n"#
			status: {
				customStatus: =~"pods selected"
				healthPolicy: =~"isHealth"
			}
		}
	}]
}

_format: #"spiffe://{{ .TrustDomain }}/ns/{{ .PodMeta.Namespace }}/app/{{ or (index .PodMeta.Labels "identity.acme.io/app") (index .PodMeta.Labels "acme.io/app-name") }}"#

"one format, set by the platform, for the default identity and the trait": test.#AddonRender & {
	addon: ".."
	parameter: identityTemplate: _format
	expect: {
		components: spire: properties: values: "spire-server": controllerManager: identities: clusterSPIFFEIDs: default: {
			enabled:          true
			spiffeIDTemplate: _format
		}
		auxiliaries: [{
			kind: "TraitDefinition"
			metadata: name: "spiffe-id"
			// The format, quoted as a string: nothing of the application's is in it.
			spec: schematic: cue: template: =~#"spiffeIDTemplate: "spiffe://\{\{ \.TrustDomain \}\}/ns/\{\{ \.PodMeta\.Namespace \}\}/app/\{\{ or \(index \.PodMeta\.Labels \\"identity\.acme\.io/app\\"\) \(index \.PodMeta\.Labels \\"acme\.io/app-name\\"\) \}\}"\n"#
		}]
	}
}

// Whoever writes the application does not get to say what its workload is
// called, which pods the identity reaches, or which names its certificate
// carries: the trait has no parameter for any of them.
"spiffe-id: the ID, its reach, its class and its DNS names are not parameters": test.#AddonRender & {
	addon: ".."
	expect: auxiliaries: [{spec: schematic: cue: template: {
		!~"parameter\\.spiffeIDTemplate"
		!~"parameter\\.namespaces"
		!~"parameter\\.className"
		!~"parameter\\.dnsNames"
		=~#"className: "vela-spire""#
		=~#"values: \[context\.namespace\]"#
	}}]
}

"without federation nothing is federated": test.#AddonRender & {
	addon: ".."
	expect: components: "spire-federation"?: _|_
}

_partner: {
	trustDomain:       "partner.example"
	bundleEndpointURL: "https://spire.partner.example:8443"
	...
}

"federation: https_spiffe carries the endpoint's ID and the first bundle": test.#AddonRender & {
	addon: ".."
	parameter: federation: partner: _partner & {
		endpointSPIFFEID:  "spiffe://partner.example/spire/server"
		trustDomainBundle: "{\"keys\":[]}"
	}
	expect: components: "spire-federation": {
		type: "k8s-objects"
		dependsOn: ["spire"]
		properties: objects: [{
			apiVersion: "spire.spiffe.io/v1alpha1"
			kind:       "ClusterFederatedTrustDomain"
			metadata: name: "partner"
			spec: {
				className:         "vela-spire"
				trustDomain:       "partner.example"
				bundleEndpointURL: "https://spire.partner.example:8443"
				bundleEndpointProfile: {
					type:             "https_spiffe"
					endpointSPIFFEID: "spiffe://partner.example/spire/server"
				}
				trustDomainBundle: "{\"keys\":[]}"
			}
		}]
	}
}

"federation: https_web needs neither": test.#AddonRender & {
	addon: ".."
	parameter: federation: partner: _partner & {profile: "https_web"}
	expect: components: "spire-federation": properties: objects: [{spec: {
		bundleEndpointProfile: {
			type:              "https_web"
			endpointSPIFFEID?: _|_
		}
		trustDomainBundle?: _|_
	}}]
}

"federation: each trust domain gets a resource": test.#AddonRender & {
	addon: ".."
	parameter: federation: {
		partner: _partner & {profile: "https_web"}
		supplier: {
			trustDomain:       "supplier.example"
			bundleEndpointURL: "https://spire.supplier.example/bundle"
			profile:           "https_web"
		}
	}
	expect: components: "spire-federation": properties: objects: [
		{metadata: name: "partner", spec: trustDomain:  "partner.example"},
		{metadata: name: "supplier", spec: trustDomain: "supplier.example"},
	]
}

"federation: rejects an unknown profile": test.#AddonRender & {
	addon: ".."
	parameter: federation: partner: _partner & {profile: "http"}
	expect: error: =~"profile"
}

"federation: https_spiffe without the endpoint's ID is rejected": test.#AddonRender & {
	addon: ".."
	parameter: federation: partner: _partner
	expect: error: =~"federation.partner: the https_spiffe profile needs endpointSPIFFEID"
}

"federation: the bundle endpoint has to be HTTPS": test.#AddonRender & {
	addon: ".."
	parameter: federation: partner: {
		trustDomain:       "partner.example"
		profile:           "https_web"
		bundleEndpointURL: "http://spire.partner.example/bundle"
	}
	expect: error: =~"bundleEndpointURL"
}

// The policy that keeps everything but the proxy from the backend selects the
// server's pods by name; renaming them would leave it selecting nothing.
"auth: an extra value cannot rename the server's pods": test.#AddonRender & {
	addon: ".."
	parameter: _oktaAny & {
		values: "spire-server": nameOverride: "identity-server"
	}
	expect: error: =~"nameOverride"
}

"auth: the server's pods keep the name the policy selects": test.#AddonRender & {
	addon: ".."
	parameter: _oktaAny
	expect: components: {
		spire: properties: values: "spire-server": nameOverride: "server"
		"tornjak-policy": properties: objects: [{spec: podSelector: matchLabels: "app.kubernetes.io/name": "server"}]
	}
}

"without auth the server can be renamed": test.#AddonRender & {
	addon: ".."
	parameter: values: "spire-server": nameOverride: "identity-server"
	expect: components: spire: properties: values: "spire-server": nameOverride: "identity-server"
}

// Only the agent and the CSI driver need the node, so the server and its
// keys stay out of the namespace that has to allow privileged pods.
"the server is kept out of the privileged namespace": test.#AddonRender & {
	addon: ".."
	expect: components: {
		"spire-ns": properties: objects: [{
			kind: "Namespace"
			metadata: {
				name: "spire-system"
				labels: {
					"pod-security.kubernetes.io/enforce": "privileged"
					"pod-security.kubernetes.io/audit":   "privileged"
					"pod-security.kubernetes.io/warn":    "privileged"
				}
			}
		}, {
			kind: "Namespace"
			metadata: {
				name: "spire-server"
				labels: {
					"pod-security.kubernetes.io/enforce": "restricted"
					"pod-security.kubernetes.io/audit":   "restricted"
					"pod-security.kubernetes.io/warn":    "restricted"
				}
			}
		}]
		spire: properties: values: global: spire: {
			recommendations: {
				enabled:           true
				namespaceLayout:   true
				namespacePSS:      false
				securityContexts:  true
				priorityClassName: false
				strictMode:        false
				prometheus:        false
			}
			namespaces: {
				system: name: "spire-system"
				server: name: "spire-server"
			}
		}
	}
}

"one namespace for everything has to be the privileged one": test.#AddonRender & {
	addon: ".."
	parameter: {namespace: "identity", serverNamespace: "identity"}
	expect: components: {
		"spire-ns": properties: objects: [{
			metadata: {
				name: "identity"
				labels: "pod-security.kubernetes.io/enforce": "privileged"
			}
		}]
		spire: properties: {
			release: namespace: "identity"
			values: global: spire: namespaces: {
				system: name: "identity"
				server: name: "identity"
			}
		}
	}
}

"the chart's other recommendations can be turned on": test.#AddonRender & {
	addon: ".."
	parameter: values: global: spire: recommendations: prometheus: true
	expect: components: spire: properties: values: global: spire: recommendations: {
		enabled:    true
		prometheus: true
	}
}

"the namespace layout cannot be turned off": test.#AddonRender & {
	addon: ".."
	parameter: values: global: spire: recommendations: enabled: false
	expect: error: =~"enabled"
}

"auth: the proxy runs where the server does, and meets the restricted level": test.#AddonRender & {
	addon: ".."
	parameter: _oktaAny
	expect: components: {
		"tornjak-policy": properties: objects: [{metadata: namespace: "spire-server"}]
		"tornjak-auth": properties: objects: [{
			kind: "Deployment"
			metadata: namespace: "spire-server"
			spec: template: spec: {
				securityContext: {
					runAsNonRoot: true
					seccompProfile: type: "RuntimeDefault"
				}
				containers: [{securityContext: {
					allowPrivilegeEscalation: false
					capabilities: drop: ["ALL"]
				}}]
			}
		}, ...]
	}
}

// Without the pod's namespace in it, pods in different namespaces could be
// given the same ID.
"the format has to keep the pod's namespace": test.#AddonRender & {
	addon: ".."
	parameter: identityTemplate: #"spiffe://{{ .TrustDomain }}/app/{{ index .PodMeta.Labels "acme.io/app" }}"#
	expect: error: =~"identityTemplate"
}

"the format has to be a SPIFFE ID": test.#AddonRender & {
	addon: ".."
	parameter: identityTemplate: "{{ .PodMeta.Namespace }}"
	expect: error: =~"identityTemplate"
}

// The name becomes the name of a cluster-scoped resource.
"federation: a name Kubernetes would refuse is refused at enable time": test.#AddonRender & {
	addon: ".."
	parameter: federation: Partner_1: _partner & {profile: "https_web"}
	expect: error: =~"Partner_1|federation"
}

// Helm returns as soon as the API server has the manifests unless told to
// wait, and the component would then count as healthy whatever became of
// the pods.
"the charts can be told to wait until what they install is ready": test.#AddonRender & {
	addon: ".."
	parameter: waitForReady: true
	expect: components: {
		"spire-crds": properties: options: {createNamespace: false, wait: true}
		spire: properties: options: {createNamespace: false, wait: true}
	}
}

"by default the charts do not wait": test.#AddonRender & {
	addon: ".."
	expect: components: {
		"spire-crds": properties: options: wait: false
		spire: properties: options: wait:        false
	}
}

// Only the template's text can be checked here; that an Application setting
// an unknown property is refused was checked on a cluster.
"spiffe-id: the trait's parameters are closed": test.#AddonRender & {
	addon: ".."
	expect: auxiliaries: [{spec: schematic: cue: template: =~#"parameter: close\(\{"#}]
}

"spiffe-id: no count from SPIRE is not reported as no pods": test.#AddonRender & {
	addon: ".."
	expect: auxiliaries: [{spec: status: customStatus: {
		=~"selected: \\*stats.podsSelected \\| -1"
		=~"SPIRE has not reported on this identity yet"
	}}]
}

"spiffe-id: without federation there is no federatesWith to set": test.#AddonRender & {
	addon: ".."
	expect: auxiliaries: [{spec: schematic: cue: template: !~"federatesWith"}]
}

"spiffe-id: only the trust domains the addon federates with can be asked for": test.#AddonRender & {
	addon: ".."
	parameter: federation: {
		partner: _partner & {profile: "https_web"}
		supplier: {
			trustDomain:       "supplier.example"
			bundleEndpointURL: "https://spire.supplier.example/bundle"
			profile:           "https_web"
		}
	}
	expect: auxiliaries: [{spec: schematic: cue: template: {
		=~#"federatesWith\?: \[\.\.\.\("partner\.example" \| "supplier\.example"\)\]"#
		=~"federatesWith: parameter.federatesWith"
	}}]
}

// The Tornjak policy and proxy are in the server's namespace: an extra value
// that moved the chart's server would leave the policy selecting nothing.
"an extra value cannot move the server to another namespace": test.#AddonRender & {
	addon: ".."
	parameter: values: global: spire: namespaces: server: name: "other"
	expect: error: =~"namespaces"
}

"an extra value cannot move the agent to another namespace": test.#AddonRender & {
	addon: ".."
	parameter: values: global: spire: namespaces: system: name: "other"
	expect: error: =~"namespaces"
}

"a namespace has to be a name Kubernetes accepts": test.#AddonRender & {
	addon: ".."
	parameter: serverNamespace: "identity/team"
	// CUE reports a value that fits neither the default nor the pattern as
	// an empty disjunction, where the namespace is first used.
	expect: error: =~"empty disjunction"
}

// A server pod that could not start is not replaced by its StatefulSet once
// the setting is corrected, so the chart's pods are restarted at each upgrade.
"SPIRE's pods are restarted at each upgrade of the chart": test.#AddonRender & {
	addon: ".."
	expect: components: spire: properties: options: recreatePods: true
}

"restarting at each upgrade can be turned off": test.#AddonRender & {
	addon: ".."
	parameter: restartOnUpgrade: false
	expect: components: spire: properties: options: recreatePods: false
}

// Restarting would stop every replica at once, where an upgrade otherwise
// replaces them one at a time.
"with several server replicas the pods are not restarted at an upgrade": test.#AddonRender & {
	addon: ".."
	parameter: values: "spire-server": {
		replicaCount: 3
		dataStore: sql: databaseType: "postgres"
	}
	expect: components: spire: properties: {
		options: recreatePods: false
		values: "spire-server": replicaCount: 3
	}
}

"with several replicas restarting can still be asked for": test.#AddonRender & {
	addon: ".."
	parameter: {
		restartOnUpgrade: true
		values: "spire-server": {
			replicaCount: 3
			dataStore: sql: databaseType: "postgres"
		}
	}
	expect: components: spire: properties: options: recreatePods: true
}

"several server replicas need a database of their own to share": test.#AddonRender & {
	addon: ".."
	parameter: values: "spire-server": replicaCount: 3
	expect: error: =~"replicaCount is above 1 with the server's embedded database"
}

"federation: https_web takes no endpoint ID": test.#AddonRender & {
	addon: ".."
	parameter: federation: partner: _partner & {profile: "https_web", endpointSPIFFEID: "spiffe://partner.example/spire/server"}
	expect: error: =~"federation.partner: endpointSPIFFEID is not used with the https_web profile"
}

"federation: not with this cluster's own trust domain": test.#AddonRender & {
	addon: ".."
	parameter: {
		trustDomain: "partner.example"
		federation: partner: _partner & {profile: "https_web"}
	}
	expect: error: =~"federation.partner: trustDomain is this cluster's own trust domain"
}

"federation: a trust domain is federated with once": test.#AddonRender & {
	addon: ".."
	parameter: federation: {
		one: _partner & {profile: "https_web"}
		two: _partner & {profile: "https_web"}
	}
	expect: error: =~"federation: each trust domain can be federated with once"
}

// KubeVela gives Helm a timeout only when the component names one, and Helm
// reads none as no limit for a hook and no time at all for a wait.
"both charts are given a timeout": test.#AddonRender & {
	addon: ".."
	expect: components: {
		"spire-crds": properties: options: timeout: "5m"
		spire: properties: options: timeout:        "5m"
	}
}

// A wait that fails is tried again, and each try would restart the pods it
// is waiting for.
"with the wait, the pods are not restarted at an upgrade": test.#AddonRender & {
	addon: ".."
	parameter: waitForReady: true
	expect: components: spire: properties: options: {wait: true, recreatePods: false, timeout: "5m"}
}

"with the wait, restarting can still be asked for": test.#AddonRender & {
	addon: ".."
	parameter: {waitForReady: true, restartOnUpgrade: true}
	expect: components: spire: properties: options: recreatePods: true
}

// The addon cannot count replicas that come from a Secret or an autoscaler.
"with valuesFrom, restarting at an upgrade has to be decided": test.#AddonRender & {
	addon: ".."
	parameter: valuesFrom: [{kind: "Secret", name: "spire-values"}]
	expect: error: =~"restartOnUpgrade has to be set"
}

"with autoscaling, restarting at an upgrade has to be decided": test.#AddonRender & {
	addon: ".."
	parameter: values: "spire-server": autoscaling: enabled: true
	expect: error: =~"restartOnUpgrade has to be set"
}

// What a Secret named in valuesFrom gives cannot be read, so it is overridden.
"a part of the chart is held to its namespace against a Secret too": test.#AddonRender & {
	addon: ".."
	parameter: {
		valuesFrom: [{kind: "Secret", name: "spire-values"}]
		restartOnUpgrade: false
	}
	expect: components: spire: properties: values: {
		"spire-server": {namespaceOverride: "", tornjak: enabled: false}
		"spire-agent": {namespaceOverride: "", server: namespaceOverride: ""}
		"spiffe-csi-driver": namespaceOverride:              ""
		"spiffe-oidc-discovery-provider": namespaceOverride: ""
		"tornjak-frontend": {namespaceOverride: "", enabled: false}
	}
}

"a part of the chart cannot be given a namespace of its own": test.#AddonRender & {
	addon: ".."
	parameter: values: "spire-server": namespaceOverride: "elsewhere"
	expect: error: =~"values.spire-server.namespaceOverride is not allowed"
}

"nor the agents, nor where they look for the server": test.#AddonRender & {
	addon: ".."
	parameter: values: "spire-agent": {
		namespaceOverride: "elsewhere"
		server: namespaceOverride: "elsewhere"
	}
	expect: error: =~"values.spire-agent.namespaceOverride is not allowed.*values.spire-agent.server.namespaceOverride is not allowed|values.spire-agent.server.namespaceOverride is not allowed.*values.spire-agent.namespaceOverride is not allowed"
}

"the charts can come from a mirror": test.#AddonRender & {
	addon: ".."
	parameter: chartRepository: "https://charts.acme.io/spiffe/"
	expect: components: {
		"spire-crds": properties: chart: {source: "spire-crds", repoURL: "https://charts.acme.io/spiffe/", version: "0.6.1"}
		spire: properties: chart: {source:        "spire", repoURL:      "https://charts.acme.io/spiffe/", version: "0.31.1"}
	}
}

"the chart repository is an https or OCI address": test.#AddonRender & {
	addon: ".."
	parameter: chartRepository: "charts.acme.io"
	expect: error: =~"chartRepository"
}

// In an OCI registry a chart is its whole reference, with no repository
// beside it.
"the charts can come from an OCI registry": test.#AddonRender & {
	addon: ".."
	parameter: chartRepository: "oci://registry.acme.io/charts/"
	expect: components: {
		"spire-crds": properties: chart: {source: "oci://registry.acme.io/charts/spire-crds", repoURL?: _|_, version: "0.6.1"}
		spire: properties: chart: {source:        "oci://registry.acme.io/charts/spire", repoURL?:      _|_, version: "0.31.1"}
	}
}

"the chart repository can need a login": test.#AddonRender & {
	addon: ".."
	parameter: {
		chartRepository:       "oci://registry.acme.io/charts"
		chartRepositorySecret: "charts-login"
	}
	expect: components: {
		"spire-crds": properties: chart: auth: secretRef: name: "charts-login"
		spire: properties: chart: auth: secretRef: name:        "charts-login"
	}
}

"without a login the charts are fetched with none": test.#AddonRender & {
	addon: ".."
	expect: components: spire: properties: chart: auth?: _|_
}

"the login Secret has to be named": test.#AddonRender & {
	addon: ".."
	parameter: chartRepositorySecret: ""
	// Reported where the name is used.
	expect: error: =~"secretRef.name: invalid value"
}

"without labels or patches the charts are installed as they render": test.#AddonRender & {
	addon: ".."
	expect: components: {
		"spire-crds": properties: options: postRender?: _|_
		spire: properties: options: postRender?:        _|_
		"spire-ns": properties: objects: [{metadata: annotations?: _|_}, ...]
	}
}

"labels and annotations go on what the charts render and on the addon's own objects": test.#AddonRender & {
	addon: ".."
	parameter: {
		labels: {"acme.io/team": "identity", "acme.io/cost-center": "42"}
		annotations: "acme.io/owner": "platform"
		tornjak: {
			enabled: true
			auth: {
				issuerURL:  "https://acme.okta.com"
				clientID:   "abc"
				secretName: "tornjak-oidc"
				host:       "tornjak.acme.io"
				emailDomains: ["acme.io"]
			}
		}
		federation: partner: {
			trustDomain:       "partner.example"
			bundleEndpointURL: "https://spire.partner.example:8443"
			endpointSPIFFEID:  "spiffe://partner.example/spire/server"
		}
	}
	expect: components: {
		"spire-crds": properties: options: postRender: {
			kustomize?: _|_
			cue: template: =~"metadata: \\{\"labels\":\\{.*\"acme.io/team\":\"identity\".*\\},\"annotations\":\\{\"acme.io/owner\":\"platform\"\\}\\}"
		}
		spire: properties: options: postRender: cue: template: =~"spec: template: metadata: \\{\"labels\""
		"spire-ns": properties: objects: [{
			metadata: {
				labels: {
					"acme.io/team":                       "identity"
					"pod-security.kubernetes.io/enforce": "privileged"
				}
				annotations: "acme.io/owner": "platform"
			}
		}, {
			metadata: labels: "acme.io/cost-center": "42"
		}]
		"tornjak-policy": properties: objects: [{metadata: labels: "acme.io/team": "identity"}]
		"tornjak-auth": properties: objects: [{
			kind: "Deployment"
			metadata: labels: {"acme.io/team": "identity", "app.kubernetes.io/name": "tornjak-auth"}
			spec: template: metadata: {
				labels: {"acme.io/team": "identity", "app.kubernetes.io/name": "tornjak-auth"}
				annotations: "acme.io/owner": "platform"
			}
		}, {
			kind: "Service"
			metadata: labels: "acme.io/team": "identity"
		}, {
			kind: "Ingress"
			metadata: annotations: "acme.io/owner": "platform"
		}]
		"spire-federation": properties: objects: [{metadata: labels: "acme.io/team": "identity"}]
	}
}

"annotations alone leave the labels out of the template": test.#AddonRender & {
	addon: ".."
	parameter: annotations: "acme.io/owner": "platform"
	expect: components: spire: properties: options: postRender: cue: template: =~"metadata: \\{\"annotations\":\\{\"acme.io/owner\":\"platform\"\\}\\}"
}

"a chart's patches are handed on as they are": test.#AddonRender & {
	addon: ".."
	parameter: postRender: {
		spire: kustomize: patches: [{
			target: {kind: "DaemonSet", name: "spire-agent"}
			patch: "- op: add\n  path: /spec/template/spec/tolerations\n  value: [{operator: Exists}]"
		}]
		crds: cue: template: "patch: metadata: labels: crd: \"yes\""
	}
	expect: components: {
		spire: properties: options: postRender: {
			cue?: _|_
			kustomize: patches: [{target: {kind: "DaemonSet", name: "spire-agent"}, patch: =~"tolerations"}]
		}
		"spire-crds": properties: options: postRender: {
			kustomize?: _|_
			cue: template: "patch: metadata: labels: crd: \"yes\""
		}
	}
}

"kustomize patches and labels go together": test.#AddonRender & {
	addon: ".."
	parameter: {
		labels: "acme.io/team": "identity"
		postRender: spire: kustomize: images: [{name: "ghcr.io/spiffe/spire-server", digest: "sha256:abc"}]
	}
	expect: components: spire: properties: options: postRender: {
		kustomize: images: [{digest: "sha256:abc"}]
		cue: template: =~"acme.io/team"
	}
}

"a template of one's own and labels cannot both be given for a chart": test.#AddonRender & {
	addon: ".."
	parameter: {
		labels: "acme.io/team": "identity"
		postRender: spire: cue: template: "patch: {}"
	}
	expect: error: =~"postRender.spire.cue cannot be given with labels or annotations"
}

"a number or a boolean for a label is written as text": test.#AddonRender & {
	addon: ".."
	parameter: labels: {"acme.io/cost-center": 42, "acme.io/critical": true}
	expect: components: {
		spire: properties: options: postRender: cue: template: =~"\"acme.io/cost-center\":\"42\",\"acme.io/critical\":\"true\""
		"spire-ns": properties: objects: [{metadata: labels: {"acme.io/cost-center": "42", "acme.io/critical": "true"}}, ...]
	}
}

"a label Kubernetes would refuse is refused when enabling": test.#AddonRender & {
	addon: ".."
	parameter: labels: "acme.io/team": "identity team"
	expect: error: =~"labels.acme.io/team: 'identity team' is not a value Kubernetes accepts for a label"
}

"a label key Kubernetes would refuse is refused when enabling": test.#AddonRender & {
	addon: ".."
	parameter: labels: "acme.io/team/owner": "identity"
	expect: error: =~"labels"
}

"an annotation's value can be any text, its key not": test.#AddonRender & {
	addon: ".."
	parameter: annotations: "acme.io/note": "owned by the identity team, see the wiki"
	expect: components: spire: properties: options: postRender: cue: template: =~"see the wiki"
}

"an annotation key Kubernetes would refuse is refused when enabling": test.#AddonRender & {
	addon: ".."
	parameter: annotations: "not a key": "x"
	expect: error: =~"annotations"
}

"a Pod Security label of a namespace cannot be given another value": test.#AddonRender & {
	addon: ".."
	parameter: labels: "pod-security.kubernetes.io/enforce": "baseline"
	expect: error: =~"conflicting values"
}
