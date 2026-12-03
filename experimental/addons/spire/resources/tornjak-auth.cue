package main

// Tornjak's backend enforces no access control of its own, so signing in is
// done in front of it: oauth2-proxy serves the frontend and the backend on
// one host and lets only signed-in users through, and a NetworkPolicy keeps
// everything but the proxy away from the backend.

_tornjakAuth: parameter.tornjak.enabled && parameter.tornjak.auth != _|_

_authName: "tornjak-auth"
_authLabels: "app.kubernetes.io/name": _authName
_authPort: 4180

// The ports the Tornjak backend listens on in the SPIRE server pod.
_backendPorts: [10000, 10443]

tornjakAuth: {
	name: _authName
	type: "k8s-objects"
	dependsOn: ["spire"]
	properties: objects: [
		{
			apiVersion: "apps/v1"
			kind:       "Deployment"
			metadata: {
				name:      _authName
				namespace: parameter.serverNamespace
				labels:    _authLabels
			}
			spec: {
				replicas: 1
				selector: matchLabels: _authLabels
				template: {
					metadata: labels: _authLabels
					spec: {
						automountServiceAccountToken: false
						securityContext: {
							runAsNonRoot: true
							seccompProfile: type: "RuntimeDefault"
						}
						containers: [{
							name:  "oauth2-proxy"
							image: parameter.tornjak.auth.image
							args: [
								"--provider=oidc",
								"--oidc-issuer-url=\(parameter.tornjak.auth.issuerURL)",
								"--client-id=\(parameter.tornjak.auth.clientID)",
								"--redirect-url=https://\(parameter.tornjak.auth.host)/oauth2/callback",
								"--scope=\(parameter.tornjak.auth.scope)",
								if parameter.tornjak.auth.emailDomains != _|_ for d in parameter.tornjak.auth.emailDomains {
									"--email-domain=\(d)"
								},
								// With groups alone, any address in one of them.
								if parameter.tornjak.auth.emailDomains == _|_ && parameter.tornjak.auth.allowedGroups != _|_ {
									"--email-domain=*"
								},
								// Neither: refuse to render, by referring to
								// the missing field, and so admit nobody by
								// accident or everybody by default.
								if parameter.tornjak.auth.emailDomains == _|_ && parameter.tornjak.auth.allowedGroups == _|_ {
									"--email-domain=\(parameter.tornjak.auth.emailDomains[0])"
								},
								if parameter.tornjak.auth.allowedGroups != _|_ for g in parameter.tornjak.auth.allowedGroups {
									"--allowed-group=\(g)"
								},
								"--http-address=0.0.0.0:\(_authPort)",
								"--reverse-proxy=true",
								"--skip-provider-button=true",
								"--cookie-secure=true",
								// The backend's API is under /api/, everything else is the frontend.
								"--upstream=http://spire-tornjak-backend:10000/api/",
								"--upstream=http://spire-tornjak-frontend:3000/",
								if parameter.tornjak.auth.extraArgs != _|_ for a in parameter.tornjak.auth.extraArgs {
									a
								},
							]
							env: [
								{
									name: "OAUTH2_PROXY_CLIENT_SECRET"
									valueFrom: secretKeyRef: {
										name: parameter.tornjak.auth.secretName
										key:  "client-secret"
									}
								},
								{
									name: "OAUTH2_PROXY_COOKIE_SECRET"
									valueFrom: secretKeyRef: {
										name: parameter.tornjak.auth.secretName
										key:  "cookie-secret"
									}
								},
							]
							ports: [{name: "http", containerPort: _authPort}]
							readinessProbe: httpGet: {
								path: "/ping"
								port: "http"
							}
							securityContext: {
								allowPrivilegeEscalation: false
								readOnlyRootFilesystem:   true
								capabilities: drop: ["ALL"]
							}
						}]
					}
				}
			}
		},
		{
			apiVersion: "v1"
			kind:       "Service"
			metadata: {
				name:      _authName
				namespace: parameter.serverNamespace
				labels:    _authLabels
			}
			spec: {
				selector: _authLabels
				ports: [{name: "http", port: 80, targetPort: "http"}]
			}
		},
		{
			apiVersion: "networking.k8s.io/v1"
			kind:       "Ingress"
			metadata: {
				name:      _authName
				namespace: parameter.serverNamespace
				labels:    _authLabels
			}
			spec: {
				if parameter.tornjak.auth.ingressClassName != _|_ {
					ingressClassName: parameter.tornjak.auth.ingressClassName
				}
				if parameter.tornjak.auth.tlsSecretName != _|_ {
					tls: [{
						hosts: [parameter.tornjak.auth.host]
						secretName: parameter.tornjak.auth.tlsSecretName
					}]
				}
				rules: [{
					host: parameter.tornjak.auth.host
					http: paths: [{
						path:     "/"
						pathType: "Prefix"
						backend: service: {
							name: _authName
							port: name: "http"
						}
					}]
				}]
			}
		},
	]
}

// Applied before the chart, so that the backend is never reachable without
// it: a NetworkPolicy takes effect on pods created after it.
tornjakPolicy: {
	name: "tornjak-policy"
	type: "k8s-objects"
	if parameter.createNamespace {
		dependsOn: ["spire-ns"]
	}
	properties: objects: [
		{
			// Applied whenever Tornjak is installed. A NetworkPolicy can
			// only allow, so this allows every port of the SPIRE server pod
			// to everyone except the backend's. Those it allows to the
			// sign-in proxy alone, or, without a sign-in, to no pod at all:
			// a port-forward still reaches them, since it does not come
			// through the pod network.
			apiVersion: "networking.k8s.io/v1"
			kind:       "NetworkPolicy"
			metadata: {
				name:      "tornjak-backend"
				namespace: parameter.serverNamespace
			}
			spec: {
				podSelector: matchLabels: {
					"app.kubernetes.io/name":     "server"
					"app.kubernetes.io/instance": "spire"
				}
				policyTypes: ["Ingress"]
				ingress: [
					{
						ports: [
							{protocol: "TCP", port: 1, endPort: 9999},
							{protocol: "TCP", port: 10001, endPort: 10442},
							{protocol: "TCP", port: 10444, endPort: 65535},
						]
					},
					if _tornjakAuth {
						{
							from: [{podSelector: matchLabels: _authLabels}]
							ports: [for p in _backendPorts {
								{protocol: "TCP", port: p}
							}]
						}
					},
				]
			}
		},
	]
}
