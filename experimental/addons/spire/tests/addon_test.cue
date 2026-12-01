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
					release: {name: "spire-crds", namespace: "spire-system"}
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
					release: {name: "spire", namespace: "spire-system"}
					values: {
						global: spire: {
							trustDomain: "example.org"
							clusterName: "example-cluster"
							jwtIssuer?:  _|_
						}
						"spire-server": controllerManager: {
							className: "vela-spire"
							identities: clusterSPIFFEIDs: default: enabled: true
						}
						"spiffe-oidc-discovery-provider": enabled: false
						"tornjak-frontend"?: _|_
					}
				}
			}
		}
		definitions: {
			TraitDefinition: {
				"spiffe-id": kind:           "TraitDefinition"
				"spiffe-workload-api": kind: "TraitDefinition"
				"spiffe-helper": kind:       "TraitDefinition"
			}
			ComponentDefinition: "spire-federation": kind: "ComponentDefinition"
		}
	}
}

"parameters reach the chart": test.#AddonRender & {
	addon: ".."
	parameter: {
		namespace:             "identity"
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
			"spire-ns": properties: objects: [{metadata: name: "identity"}]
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
		"spire-server": replicaCount: 3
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

"tornjak's backend URL can be one the browser reaches another way": test.#AddonRender & {
	addon: ".."
	parameter: tornjak: {enabled: true, apiServerURL: "https://tornjak-api.acme.io"}
	expect: components: spire: properties: values: "tornjak-frontend": apiServerURL: "https://tornjak-api.acme.io"
}

"a backend URL alone does not install tornjak": test.#AddonRender & {
	addon: ".."
	parameter: tornjak: apiServerURL: "https://tornjak-api.acme.io"
	expect: components: spire: properties: values: {
		"spire-server": tornjak?: _|_
		"tornjak-frontend"?: _|_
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

"tornjak without auth gets no proxy and no policy": test.#AddonRender & {
	addon: ".."
	parameter: tornjak: enabled: true
	expect: components: {
		"tornjak-auth"?:   _|_
		"tornjak-policy"?: _|_
		spire: dependsOn: ["spire-crds"]
	}
}

"auth settings alone install nothing": test.#AddonRender & {
	addon: ".."
	parameter: tornjak: auth: _okta.tornjak.auth
	expect: components: {
		"tornjak-auth"?: _|_
		spire: properties: values: "tornjak-frontend"?: _|_
	}
}

"tornjak with auth is served by a sign-in proxy on one host": test.#AddonRender & {
	addon: ".."
	parameter: _okta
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
				{kind: "Service", metadata: namespace: "spire-system", spec: ports: [{port: 80, targetPort: "http"}]},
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
	parameter: {namespace: "identity", createNamespace: false}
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
	parameter: _okta & {tornjak: auth: image: "registry.acme.io/oauth2-proxy:v7.15.6"}
	expect: components: "tornjak-auth": properties: objects: [
		{spec: template: spec: containers: [{image: "registry.acme.io/oauth2-proxy:v7.15.6"}]},
		{}, {},
	]
}

"auth in an existing namespace: the policy waits for nothing": test.#AddonRender & {
	addon: ".."
	parameter: _okta & {createNamespace: false}
	expect: components: {
		"tornjak-policy": dependsOn?: _|_
		spire: dependsOn: ["spire-crds", "tornjak-policy"]
	}
}
