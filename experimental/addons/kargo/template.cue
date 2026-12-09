package main

import "strings"

// The chart's workloads, each of which takes the pod parameters.
_workloads: ["api", "controller", "managementController", "webhooksServer", "externalWebhooksServer", "garbageCollector"]
// The namespaces the chart makes for credentials shared across Projects and for Kargo's own.
_sharedNamespaces: ["kargo-shared-resources", "kargo-system-resources"]

_ownSecrets: parameter.certificates == "own-secrets"
_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, ""][0]

_copy: _secretCopy & {
	#name:      "kargo"
	#namespace: "kargo"
	#secret: [if parameter.adminAccount {parameter.adminSecret}, ""][0]
	#on: parameter.chartInstall && parameter.adminAccount && parameter.secretSource == "config"
	#keys: ["ADMIN_ACCOUNT_PASSWORD_HASH", "ADMIN_ACCOUNT_TOKEN_SIGNING_KEY"]
	// With no Secret made, a random password, kept in <adminSecret>-generated as the chart reads every key of the admin
	// Secret into the API server's environment, its bcrypt hash and a signing key. Pinned by digest: htpasswd.
	#generate: {
		image: "httpd:2.4-alpine@sha256:1552368e778f980c8efecc72dbe224ce3bdb6d79fa15c622bfd1f19ee0912cbc"
		script: """
			head -c 24 /dev/urandom | base64 | tr -d '/+=\\n' >"$OUT/password"
			htpasswd -bnBC 10 "" "$(cat "$OUT/password")" | tr -d ':\\n' >"$OUT/ADMIN_ACCOUNT_PASSWORD_HASH"
			head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \\n' >"$OUT/ADMIN_ACCOUNT_TOKEN_SIGNING_KEY"
			"""
	}
}

// With credentials from External Secrets, an ExternalSecret keeps the admin Secret. It goes in with the chart, as the
// namespace it is made in is the chart's.
if parameter.secretSource == "external-secrets" if parameter.adminAccount {
	_secretSource: secrets: "\(parameter.adminSecret)": {
		namespace: "kargo"
		data: {
			ADMIN_ACCOUNT_PASSWORD_HASH: {key: parameter.adminCredentials.key, property: parameter.adminCredentials.passwordHashProperty}
			ADMIN_ACCOUNT_TOKEN_SIGNING_KEY: {key: parameter.adminCredentials.key, property: parameter.adminCredentials.tokenSigningKeyProperty}
		}
	}
}
_chartObjects: [
	for o in _copy.chartObjects {o},
	if parameter.chartInstall for c in _secretSource.components for o in c.properties.objects {o},
]

_install: {
	name:      "kargo"
	namespace: "kargo"
	chart: {
		source:  "kargo"
		repoURL: "oci://ghcr.io/akuity/kargo-charts"
		version: parameter.version
		// The oldest release whose Stage, Warehouse and ProjectConfig the definitions write, and whose chart takes the
		// values the parameters set.
		minVersion: "1.12.0"
		majors: [1]
	}
	keepCRDs: parameter.keepCRDs
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		api: {
			host:     *parameter.host | _
			replicas: *parameter.replicas | _
			logLevel: *parameter.logLevel | _
			adminAccount: enabled: *parameter.adminAccount | _
			// The chart makes no Secret of its own when one is named; with the admin off, a name would point the
			// Deployment at a Secret nobody made.
			if parameter.adminAccount {
				secret: name: *parameter.adminSecret | _
			}
			service: type: *{"cluster-ip": "ClusterIP", "node-port": "NodePort", "load-balancer": "LoadBalancer", "ingress": "ClusterIP"}[parameter.expose] | _
			ingress: {
				enabled: *(parameter.expose == "ingress") | _
				if parameter.expose == "ingress" if parameter.ingress.className != _|_ {
					ingressClassName: *parameter.ingress.className | _
				}
				if parameter.expose == "ingress" if parameter.ingress.annotations != _|_ {
					annotations: *parameter.ingress.annotations | _
				}
				if parameter.expose == "ingress" || _ownSecrets {
					tls: {
						let Own = parameter.expose == "ingress" && parameter.ingress.tlsSecret != _|_
						selfSignedCert: *!(Own || _ownSecrets) | _
						if Own {secretName: *parameter.ingress.tlsSecret | _}
					}
				}
			}
			tls: selfSignedCert:          *!_ownSecrets | _
			podDisruptionBudget: enabled: *parameter.highAvailability | _
			rollouts: integrationEnabled: *parameter.rollouts | _
			if parameter.argoCDURL != _|_ {
				argocd: urls: "": *parameter.argoCDURL | _
			}
			if parameter.oidc != _|_ || _registry != "" || parameter.imagePullSecrets != _|_ {
				oidc: {
					if parameter.oidc != _|_ {
						enabled:   *true | _
						issuerURL: *parameter.oidc.issuerURL | _
						clientID:  *parameter.oidc.clientID | _
						if parameter.oidc.cliClientID != _|_ {cliClientID: *parameter.oidc.cliClientID | _}
						if parameter.oidc.additionalScopes != _|_ {additionalScopes: *parameter.oidc.additionalScopes | _}
						for r in ["admins", "projectCreators", "users", "viewers"] if parameter.oidc[r] != _|_ {
							(r): claims: *parameter.oidc[r] | _
						}
					}
					if _registry != "" {
						dex: image: repository: *"\(_registry)/dexidp/dex" | _
					}
					if parameter.imagePullSecrets != _|_ {
						dex: image: pullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _
					}
				}
			}
		}
		controller: {
			logLevel: *parameter.logLevel | _
			argocd: {
				integrationEnabled: *parameter.argoCD | _
				namespace:          *parameter.argoCDNamespace | _
			}
			rollouts: integrationEnabled: *parameter.rollouts | _
			metrics: {enabled: *parameter.monitoring | _, serviceMonitor: enabled: *parameter.monitoring | _}
			allowCredentialsOverHTTP: *parameter.credentialsOverHTTP | _
			if parameter.gitClient != _|_ {
				gitClient: {
					if parameter.gitClient.name != _|_ {name: *parameter.gitClient.name | _}
					if parameter.gitClient.email != _|_ {email: *parameter.gitClient.email | _}
					if parameter.gitClient.signingKeySecret != _|_ {
						signingKeySecret: {name: *parameter.gitClient.signingKeySecret | _, type: *"gpg" | _}
					}
				}
			}
		}
		managementController: {
			logLevel: *parameter.logLevel | _
			metrics: {enabled: *parameter.monitoring | _, serviceMonitor: enabled: *parameter.monitoring | _}
		}
		webhooksServer: {
			replicas: *parameter.replicas | _
			logLevel: *parameter.logLevel | _
			podDisruptionBudget: enabled: *parameter.highAvailability | _
			metrics: {enabled: *parameter.monitoring | _, serviceMonitor: enabled: *parameter.monitoring | _}
			tls: {
				selfSignedCert: *!_ownSecrets | _
				if _ownSecrets if parameter.caBundle != _|_ {caBundle: *parameter.caBundle | _}
			}
		}
		externalWebhooksServer: {
			replicas: *parameter.replicas | _
			logLevel: *parameter.logLevel | _
			podDisruptionBudget: enabled: *parameter.highAvailability | _
			tls: selfSignedCert:          *!_ownSecrets | _
		}
		garbageCollector: logLevel: *parameter.logLevel | _
		// Kargo's own access to Argo CD's Applications, which only matters with the integration on.
		argocd: dataPlane: install: *parameter.argoCD | _
		crds: keep: *parameter.keepCRDs | _
		global: {
			// Helm, Flux and Argo CD all leave a resource carrying this policy when the release goes.
			for n in ["sharedResources", "systemResources"] {
				(n): extraNamespaceAnnotations: {
					if parameter.keepSharedNamespaces {"helm.sh/resource-policy": *"keep" | _}
				}
			}
			if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
			if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
			if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
			if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
		}
		if parameter.resources != _|_ {
			for w in _workloads {(w): resources: *parameter.resources | _}
		}
		if len(_chartObjects) > 0 {extraObjects: *_chartObjects | _}
		if _registry != "" || parameter.imagePullSecrets != _|_ {
			image: {
				if _registry != "" {repository: *"\(_registry)/akuity/kargo" | _}
				if parameter.imagePullSecrets != _|_ {pullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
			}
		}
	}
}

// Addon templates take no errs, so a refusal is a conflict whose path is the message.
_problems: [
	if parameter.highAvailability && parameter.replicas < 2 {
		"highAvailability needs replicas of 2 or more: a PodDisruptionBudget over one pod blocks every drain"
	},
	if parameter.caBundle != _|_ if !_ownSecrets {
		"caBundle is for certificates own-secrets: cert-manager injects its own CA into the webhooks"
	},
	if parameter.ingress != _|_ if parameter.expose != "ingress" {
		"ingress is for expose ingress: set expose, or leave ingress unset"
	},
	// The chart would write these into its own Secret, and KubeVela records what it applies in the ResourceTracker.
	for k in ["passwordHash", "tokenSigningKey"] if parameter.values.api.adminAccount[k] != _|_ {
		"values.api.adminAccount.\(k) would be recorded in plain text in the ResourceTracker: put it in the Secret adminSecret names, a Config of the kargo-admin template"
	},
]
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

// A Namespace the chart makes goes with the release unless a policy keeps it, as Helm's resource policy does not
// reach KubeVela's garbage collection.
_keepNamespaces: [if parameter.chartInstall && parameter.installWith == "vela" && parameter.keepSharedNamespaces {
	name: "kargo-keep-namespaces"
	type: "garbage-collect"
	properties: rules: [{
		selector: {componentNames: ["kargo"], resourceTypes: ["Namespace"], resourceNames: _sharedNamespaces}
		strategy: "never"
	}]
}]

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}, for c in _copy.components {c}]
		policies: [for p in _install.policies {p}, for p in _keepNamespaces {p}, for p in _copy.policies {p}, {
			type: "topology"
			name: "deploy-kargo"
			properties: clusters: [if parameter.clusters != _|_ {parameter.clusters}, ["local"]][0]
		}]
	}
}
