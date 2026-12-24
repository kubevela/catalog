import "vela/test"

// The crate's install: an Application holding the v1alpha1 line's definitions, which Applications name as
// kargo/v1alpha1/<name>.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-kargo"
	spec: components: [{
		properties: {
			objects: [
				for k, n in {
					ComponentDefinition: ["project", "warehouse", "stage", "pipeline", "promotion-task", "cluster-promotion-task"]
					TraitDefinition: ["authorized-stage"]
					SourceDefinition: ["freight"]
					WorkflowStepDefinition: ["wait-for-freight"]
				} for d in n {
					kind: k
					metadata: name: "kargo-v1alpha1-\(d)"
					spec: {crate: "kargo", apiVersion: "v1alpha1"}
				},
			] @contains()
		}
	}]
}]

// The values every parameter maps onto, at their defaults.
_defaults: {
	api: {
		host:     "localhost"
		replicas: 1
		logLevel: "INFO"
		secret: name:                 "kargo-admin"
		adminAccount: enabled:        true
		service: type:                "ClusterIP"
		ingress: enabled:             false
		tls: selfSignedCert:          true
		podDisruptionBudget: enabled: false
		rollouts: integrationEnabled: true
		oidc?:              _|_
		argocd?:            _|_
		resources?:         _|_
		priorityClassName?: _|_
	}
	controller: {
		logLevel: "INFO"
		argocd: {integrationEnabled: true, namespace: "argocd"}
		rollouts: integrationEnabled: true
		metrics: {enabled: false, serviceMonitor: enabled: false}
		allowCredentialsOverHTTP: false
		gitClient?: _|_
		resources?: _|_
	}
	managementController: {
		logLevel: "INFO"
		metrics: {enabled: false, serviceMonitor: enabled: false}
	}
	webhooksServer: {
		replicas: 1
		logLevel: "INFO"
		podDisruptionBudget: enabled: false
		metrics: {enabled: false, serviceMonitor: enabled: false}
		tls: {selfSignedCert: true, caBundle?: _|_}
	}
	externalWebhooksServer: {
		replicas: 1
		logLevel: "INFO"
		podDisruptionBudget: enabled: false
		tls: selfSignedCert:          true
	}
	garbageCollector: logLevel: "INFO"
	argocd: dataPlane: install: true
	crds: keep: true
	global: {
		sharedResources: extraNamespaceAnnotations: "helm.sh/resource-policy": "keep"
		systemResources: extraNamespaceAnnotations: "helm.sh/resource-policy": "keep"
		nodeSelector?: _|_
		tolerations?:  _|_
		affinity?:     _|_
	}
	image?: _|_
}

_hub: {type: "topology", name: "deploy-kargo", properties: {clusters: ["local"], clusterLabelSelector?: _|_}}

"installs Kargo's OCI chart into kargo on the hub, with the cert-manager addon for its certificates": test.#AddonRender & {
	addon: ".."
	expect: {
		components: kargo: {
			type: "helmchart"
			properties: {
				chart: {source: "oci://ghcr.io/akuity/kargo-charts/kargo", version: "1.12.8"}
				release: {name: "kargo", namespace: "kargo"}
				options?: _|_
				values:   _defaults
			}
		}
		components: "crate-kargo": _crateDefs
		application: spec: {
			policies: [
				_hub,
				{name: "kargo-keep-crds", type: "garbage-collect"},
				{
					name: "kargo-keep-namespaces"
					type: "garbage-collect"
					properties: rules: [{
						selector: {componentNames: ["kargo"], resourceTypes: ["Namespace"], resourceNames: ["kargo-shared-resources", "kargo-system-resources"]}
						strategy: "never"
					}]
				},
			] @contains()
		}
		plan: {
			dependencies: [{name: "cert-manager", version: ">=3.0.0"}] @contains()
		}
	}
}

"ships the admin and repository credentials config templates": test.#AddonRender & {
	addon: ".."
	expect: configTemplates: {
		"config-template-kargo-admin": {
			metadata: {
				labels: "config.oam.dev/scope":          "system"
				annotations: "config.oam.dev/sensitive": "true"
			}
			data: schema: =~"passwordHash" & =~"tokenSigningKey"
		}
		"config-template-kargo-credentials": {
			metadata: {
				labels: "config.oam.dev/scope":          "project"
				annotations: "config.oam.dev/sensitive": "true"
			}
			data: schema: =~"repoURL" & =~"password"
		}
	}
}

"chartInstall false ships the definitions and config templates alone, without cert-manager": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		components: "crate-kargo": _crateDefs
		components: kargo?:        _|_
		application: spec: {
			policies: [{type: "garbage-collect"}] @contains() @not()
		}
		plan: {
			dependencies: [{name: "cert-manager"}] @contains() @not()
		}
		configTemplates: {"config-template-kargo-admin": _, "config-template-kargo-credentials": _}
	}
}

"flux: an OCI HelmRepository and a HelmRelease, which keeps the CRDs, with the fluxcd addon": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: kargo: {
			type: "k8s-objects"
			properties: {
				objects: [{
					kind: "HelmRepository"
					spec: {url: "oci://ghcr.io/akuity/kargo-charts", type: "oci"}
				}, {
					kind: "HelmRelease"
					metadata: name: "kargo"
					spec: {
						targetNamespace: "kargo"
						chart: spec: {chart: "kargo", version: "1.12.8"}
						values: {api: secret: name: "kargo-admin", crds: keep: true}
					}
				}] @exact()
			}
		}
		application: spec: {
			policies: [{name: "kargo-keep-namespaces"}] @contains() @not()
		}
		plan: {
			dependencies: [{name: "fluxcd", version: ">=4.0.0"}, {name: "cert-manager", version: ">=3.0.0"}] @contains()
		}
	}
}

"argo: an Argo CD Application of the OCI chart, with the argocd addon": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: kargo: properties: {
			objects: [{
				kind: "Application"
				metadata: name: "kargo"
				spec: {
					source: {repoURL: "oci://ghcr.io/akuity/kargo-charts/kargo", path: ".", targetRevision: "1.12.8", helm: values: =~"name: kargo-admin"}
					destination: namespace: "kargo"
				}
			}] @exact()
		}
		plan: {
			dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
		}
	}
}

"a range on flux, which resolves it in the OCI repository": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", version: "~1.12.8"}
	expect: components: kargo: properties: objects: [_, {kind: "HelmRelease", spec: chart: spec: version: "~1.12.8"}]
}

"another 1.12 patch release": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.12.9"
	expect: components: kargo: properties: chart: version: "1.12.9"
}

"refuses a range on the vela installer, which pulls an OCI chart by its exact version": test.#AddonRender & {
	addon: ".."
	parameter: version: "^1.12.8"
	expect: error:      =~"version \\^1\\.12\\.8 is a range, and the vela installer pulls an OCI chart by its exact version"
}

"refuses a release older than 1.12.0": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.11.13"
	expect: error:      =~"version 1\\.11\\.13 is older than 1\\.12\\.0"
}

"refuses Kargo 2, which the definitions have not been checked against": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", version: "^2.0.0"}
	expect: error: =~"version \\^2\\.0\\.0 is major 2: this addon has definitions for major 1"
}

"named clusters replace the hub": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["prod-eu", "prod-us"]
	expect: application: spec: {
		policies: [{type: "topology", name: "deploy-kargo", properties: clusters: ["prod-eu", "prod-us"]}] @contains()
	}
}

// Certificates.

"existing-cert-manager uses a cert-manager already running, without the addon": test.#AddonRender & {
	addon: ".."
	parameter: certificates: "existing-cert-manager"
	expect: {
		components: kargo: properties: values: {
			api: tls: selfSignedCert:                    true
			webhooksServer: tls: selfSignedCert:         true
			externalWebhooksServer: tls: selfSignedCert: true
		}
		plan: {
			dependencies: [{name: "cert-manager"}] @contains() @not()
		}
	}
}

"own-secrets turns off every self-signed certificate and passes the CA bundle, without cert-manager": test.#AddonRender & {
	addon: ".."
	parameter: {certificates: "own-secrets", caBundle: "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n"}
	expect: {
		components: kargo: properties: values: {
			api: {tls: selfSignedCert: false, ingress: tls: selfSignedCert: false}
			webhooksServer: tls: {selfSignedCert: false, caBundle: "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n"}
			externalWebhooksServer: tls: selfSignedCert: false
		}
		plan: {
			dependencies: [{name: "cert-manager"}] @contains() @not()
		}
	}
}

"own-secrets without a CA bundle, for a certificate the API server already trusts": test.#AddonRender & {
	addon: ".."
	parameter: certificates: "own-secrets"
	expect: components: kargo: properties: values: webhooksServer: tls: {selfSignedCert: false, caBundle?: _|_}
}

"refuses a CA bundle with cert-manager, which injects its own": test.#AddonRender & {
	addon: ".."
	parameter: caBundle: "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n"
	expect: error:       =~"caBundle is for certificates own-secrets"
}

"refuses a CA bundle that is not PEM": test.#AddonRender & {
	addon: ".."
	parameter: {certificates: "own-secrets", caBundle: "MIIB"}
	expect: error: =~"MIIB"
}

"refuses a certificates choice the addon has no mapping for": test.#AddonRender & {
	addon: ".."
	parameter: certificates: "vault"
	expect: error:           =~"vault"
}

// The admin account.

"adminSecret names the Secret holding the admin account": test.#AddonRender & {
	addon: ".."
	parameter: adminSecret: "kargo-admin-2026"
	expect: components: kargo: properties: values: api: secret: name: "kargo-admin-2026"
}

"adminAccount false turns the admin off and reads no Secret": test.#AddonRender & {
	addon: ".."
	parameter: adminAccount: false
	expect: components: kargo: properties: values: api: {adminAccount: enabled: false, secret?: _|_}
}

// The admin Config's Secret: made in vela-system, where VelaUX and vela config create put a system Config, and copied
// into kargo by a Job, so the credentials never pass through KubeVela.
_adminCopyJob: {
	#secret: *"kargo-admin" | string
	name: =~"^kargo-admin-copy-[0-9a-f]{10}$"
	type: "task"
	dependsOn: ["kargo-admin-copy-access"]
	properties: {
		image:   =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
		restart: "OnFailure"
		cmd: ["sh", "-c", =~"get secret .{1,3}SECRET.{1,3} -n vela-system" & =~"addons.oam.dev/copied-from" & !~"stringData"]
		env: [
			{name: "HOME", value: "/tmp"},
			{name: "SECRET", value: #secret},
			{name: "NAMESPACE", value: "kargo"},
			{name: "ROLE", value: "kargo-admin-copy"},
			{name: "KEYS", value: "ADMIN_ACCOUNT_PASSWORD_HASH ADMIN_ACCOUNT_TOKEN_SIGNING_KEY"},
			{name: "OUT", value: "/generated"},
		] @exact()
	}
	traits: [{type: "service-account", properties: name: "kargo-admin-copy"}, {
		type: "json-patch"
		properties: operations: [{
			path: "/spec/template/spec/initContainers"
			value: [{
				name:  "generate"
				image: =~"^httpd:[0-9.]+-alpine@sha256:[0-9a-f]{64}$"
				command: ["sh", "-c", =~"htpasswd -bnBC 10 .*>\"\\$OUT/ADMIN_ACCOUNT_PASSWORD_HASH\"" & =~">\"\\$OUT/ADMIN_ACCOUNT_TOKEN_SIGNING_KEY\"" & =~">\"\\$OUT/password\""]
			}]
		}] @contains()
	}]
}

// The chart's Role and RoleBinding, in kargo, letting the Job write that one Secret.
_adminCopyChartObjects: [{
	kind: "Role"
	metadata: name: "kargo-admin-copy"
	rules: [
		{apiGroups: [""], resources: ["secrets"], resourceNames: ["kargo-admin", "kargo-admin-generated"], verbs: ["get", "update", "patch"]},
		{apiGroups: [""], resources: ["secrets"], verbs: ["create"]},
		{apiGroups: ["rbac.authorization.k8s.io"], resources: ["roles"], resourceNames: ["kargo-admin-copy"], verbs: ["get"]},
	] @exact()
}, {
	kind: "RoleBinding"
	roleRef: {kind: "Role", name: "kargo-admin-copy"}
	subjects: [{kind: "ServiceAccount", name: "kargo-admin-copy", namespace: "vela-system"}] @exact()
}]

"a Job copies the admin Secret from vela-system into kargo": test.#AddonRender & {
	addon: ".."
	expect: {
		components: kargo: properties: values: extraObjects: _adminCopyChartObjects
		components: "kargo-admin-copy-access": {
			type: "k8s-objects"
			properties: objects: [{
				kind: "ServiceAccount"
				metadata: {name: "kargo-admin-copy", namespace: "vela-system"}
			}, {
				kind: "Role"
				metadata: {name: "kargo-admin-copy", namespace: "vela-system"}
				rules: [{apiGroups: [""], resources: ["secrets"], resourceNames: ["kargo-admin"], verbs: ["get"]}] @exact()
			}, {
				kind: "RoleBinding"
				metadata: {name: "kargo-admin-copy", namespace: "vela-system"}
				subjects: [{kind: "ServiceAccount", name: "kargo-admin-copy", namespace: "vela-system"}] @exact()
			}] @exact()
		}
		application: spec: {
			components: [_adminCopyJob] @contains()
			policies: [{name: "kargo-admin-copy-clean-up", type: "garbage-collect", properties: rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}]}] @contains()
		}
	}
}

"another adminSecret is another copy Job, with access to that Secret and its generated one alone": test.#AddonRender & {
	addon: ".."
	parameter: adminSecret: "kargo-admin-2026"
	expect: {
		components: kargo: properties: values: extraObjects: [{rules: [{resourceNames: ["kargo-admin-2026", "kargo-admin-2026-generated"]}, _, _]}, _]
		components: "kargo-admin-copy-access": properties: objects: [_, {rules: [{resourceNames: ["kargo-admin-2026"]}]}, _]
		application: spec: components: [_adminCopyJob & {#secret: "kargo-admin-2026"}] @contains()
	}
}

"flux and argo carry the copy's Role in the chart's values": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: kargo: properties: objects: [_, {kind: "HelmRelease", spec: values: extraObjects: _adminCopyChartObjects}]
		components: "kargo-admin-copy-access": type: "k8s-objects"
	}
}

"adminAccount false copies nothing": test.#AddonRender & {
	addon: ".."
	parameter: adminAccount: false
	expect: {
		components: kargo: properties: values: extraObjects?: _|_
		components: "kargo-admin-copy-access"?: _|_
		application: spec: components: [{type: "task"}] @contains() @not()
	}
}

"chartInstall false copies nothing": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		components: "kargo-admin-copy-access"?: _|_
		application: spec: components: [{type: "task"}] @contains() @not()
	}
}

"refuses an adminSecret that is not a Secret name": test.#AddonRender & {
	addon: ".."
	parameter: adminSecret: "Kargo Admin"
	expect: error:          =~"Kargo Admin"
}

"refuses the admin password hash in values, naming adminSecret": test.#AddonRender & {
	addon: ".."
	parameter: values: api: adminAccount: passwordHash: "$2a$10$abcdefghijklmnopqrstuuabcdefghijklmnopqrstuvwxyz01234"
	expect: error: =~"values.api.adminAccount.passwordHash would be recorded in plain text in the ResourceTracker: put it in the Secret adminSecret names" & !~"abcdefghij"
}

"refuses the token signing key in values, naming adminSecret": test.#AddonRender & {
	addon: ".."
	parameter: values: api: adminAccount: tokenSigningKey: "s3cr3t-signing-key"
	expect: error: =~"values.api.adminAccount.tokenSigningKey would be recorded in plain text in the ResourceTracker" & !~"s3cr3t"
}

// Exposing the UI and API.

"host reaches the API server": test.#AddonRender & {
	addon: ".."
	parameter: host: "kargo.example.com"
	expect: components: kargo: properties: values: api: host: "kargo.example.com"
}

"expose node-port makes the API a NodePort Service": test.#AddonRender & {
	addon: ".."
	parameter: expose: "node-port"
	expect: components: kargo: properties: values: api: {service: type: "NodePort", ingress: enabled: false}
}

"expose load-balancer makes the API a LoadBalancer Service": test.#AddonRender & {
	addon: ".."
	parameter: expose: "load-balancer"
	expect: components: kargo: properties: values: api: {service: type: "LoadBalancer", ingress: enabled: false}
}

"expose ingress adds an Ingress with a self-signed certificate": test.#AddonRender & {
	addon: ".."
	parameter: {expose: "ingress", ingress: {className: "traefik", annotations: "traefik.ingress.kubernetes.io/router.tls": "true"}}
	expect: components: kargo: properties: values: api: {
		service: type: "ClusterIP"
		ingress: {
			enabled:          true
			ingressClassName: "traefik"
			annotations: "traefik.ingress.kubernetes.io/router.tls": "true"
			tls: {selfSignedCert: true, secretName?: _|_}
		}
	}
}

"ingress tlsSecret serves the Ingress with a certificate of your own": test.#AddonRender & {
	addon: ".."
	parameter: {expose: "ingress", ingress: tlsSecret: "kargo-tls"}
	expect: components: kargo: properties: values: api: ingress: tls: {selfSignedCert: false, secretName: "kargo-tls"}
}

"refuses ingress settings unless expose is ingress": test.#AddonRender & {
	addon: ".."
	parameter: ingress: className: "nginx"
	expect: error: =~"ingress is for expose ingress"
}

"oidc signs people in through an identity provider, with typed claims for each role": test.#AddonRender & {
	addon: ".."
	parameter: oidc: {
		issuerURL:   "https://login.example.com"
		clientID:    "kargo"
		cliClientID: "kargo-cli"
		additionalScopes: ["groups"]
		admins: groups: ["platform"]
		projectCreators: email: ["lead@example.com"]
		users: groups: ["developers"]
		viewers: sub: ["auditor"]
	}
	expect: components: kargo: properties: values: api: oidc: {
		enabled:     true
		issuerURL:   "https://login.example.com"
		clientID:    "kargo"
		cliClientID: "kargo-cli"
		additionalScopes: ["groups"]
		admins: claims: groups: ["platform"]
		projectCreators: claims: email: ["lead@example.com"]
		users: claims: groups: ["developers"]
		viewers: claims: sub: ["auditor"]
	}
}

"refuses an oidc issuer that is not https": test.#AddonRender & {
	addon: ".."
	parameter: oidc: {issuerURL: "http://login.example.com", clientID: "kargo"}
	expect: error: =~"http://login.example.com"
}

// Integrations.

"argoCD false turns the Argo CD integration and its access off": test.#AddonRender & {
	addon: ".."
	parameter: argoCD: false
	expect: components: kargo: properties: values: {
		controller: argocd: integrationEnabled: false
		argocd: dataPlane: install:             false
	}
}

"argoCDNamespace points the controller at Argo CD installed elsewhere": test.#AddonRender & {
	addon: ".."
	parameter: argoCDNamespace: "gitops"
	expect: components: kargo: properties: values: controller: argocd: namespace: "gitops"
}

"argoCDURL gives the UI its links into Argo CD": test.#AddonRender & {
	addon: ".."
	parameter: argoCDURL: "https://argocd.example.com"
	expect: components: kargo: properties: values: api: argocd: urls: "": "https://argocd.example.com"
}

"rollouts false turns the Argo Rollouts integration off": test.#AddonRender & {
	addon: ".."
	parameter: rollouts: false
	expect: components: kargo: properties: values: {
		controller: rollouts: integrationEnabled: false
		api: rollouts: integrationEnabled:        false
	}
}

"gitClient sets who Kargo commits as, and its signing key": test.#AddonRender & {
	addon: ".."
	parameter: gitClient: {name: "Release Bot", email: "release@example.com", signingKeySecret: "kargo-gpg"}
	expect: components: kargo: properties: values: controller: gitClient: {
		name:  "Release Bot"
		email: "release@example.com"
		signingKeySecret: {name: "kargo-gpg", type: "gpg"}
	}
}

"credentialsOverHTTP lets Kargo send credentials to a Git server or registry on plain HTTP, such as one in the cluster": test.#AddonRender & {
	addon: ".."
	parameter: credentialsOverHTTP: true
	expect: components: kargo: properties: values: controller: allowCredentialsOverHTTP: true
}

// Operations.

"replicas scale the API and both webhooks servers": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 3
	expect: components: kargo: properties: values: {
		api: replicas:                    3
		webhooksServer: replicas:         3
		externalWebhooksServer: replicas: 3
	}
}

"highAvailability adds a PodDisruptionBudget to the API and both webhooks servers": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, highAvailability: true}
	expect: components: kargo: properties: values: {
		api: podDisruptionBudget: enabled:                    true
		webhooksServer: podDisruptionBudget: enabled:         true
		externalWebhooksServer: podDisruptionBudget: enabled: true
	}
}

"refuses highAvailability with one replica": test.#AddonRender & {
	addon: ".."
	parameter: highAvailability: true
	expect: error:               =~"highAvailability needs replicas of 2 or more"
}

"monitoring exposes the controllers' and webhooks server's metrics with ServiceMonitors": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: kargo: properties: values: {
		controller: metrics: {enabled: true, serviceMonitor: enabled: true}
		managementController: metrics: {enabled: true, serviceMonitor: enabled: true}
		webhooksServer: metrics: {enabled: true, serviceMonitor: enabled: true}
	}
}

"keepCRDs false lets the CRDs go with the release": test.#AddonRender & {
	addon: ".."
	parameter: keepCRDs: false
	expect: {
		components: kargo: properties: values: crds: keep: false
		application: spec: {
			policies: [{name: "kargo-keep-crds"}] @contains() @not()
		}
	}
}

"keepSharedNamespaces false lets the shared and system namespaces go": test.#AddonRender & {
	addon: ".."
	parameter: keepSharedNamespaces: false
	expect: {
		components: kargo: properties: values: global: {
			sharedResources: extraNamespaceAnnotations: "helm.sh/resource-policy"?: _|_
			systemResources: extraNamespaceAnnotations: "helm.sh/resource-policy"?: _|_
		}
		application: spec: {
			policies: [{name: "kargo-keep-namespaces"}] @contains() @not()
		}
	}
}

"logLevel reaches every component": test.#AddonRender & {
	addon: ".."
	parameter: logLevel: "DEBUG"
	expect: components: kargo: properties: values: {
		api: logLevel:                    "DEBUG"
		controller: logLevel:             "DEBUG"
		managementController: logLevel:   "DEBUG"
		webhooksServer: logLevel:         "DEBUG"
		externalWebhooksServer: logLevel: "DEBUG"
		garbageCollector: logLevel:       "DEBUG"
	}
}

"refuses a logLevel Kargo has no level for": test.#AddonRender & {
	addon: ".."
	parameter: logLevel: "WARN"
	expect: error:       =~"WARN"
}

"pod settings reach every Kargo pod": test.#AddonRender & {
	addon: ".."
	parameter: {
		resources: requests: {cpu: "200m", memory: "256Mi"}
		nodeSelector: pool: "platform"
		tolerations: [{key: "platform", operator: "Exists"}]
		affinity: podAntiAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{weight: 100, podAffinityTerm: {topologyKey: "kubernetes.io/hostname"}}]
		priorityClassName: "system-cluster-critical"
	}
	expect: components: kargo: properties: values: {
		for c in ["api", "controller", "managementController", "webhooksServer", "externalWebhooksServer", "garbageCollector"] {
			(c): resources: requests: {cpu: "200m", memory: "256Mi"}
		}
		global: {
			nodeSelector: pool: "platform"
			tolerations: [{key: "platform", operator: "Exists"}]
			affinity: podAntiAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{weight: 100}]
			priorityClassName: "system-cluster-critical"
		}
	}
}

"imageRegistry and imagePullSecrets reach Kargo's image and Dex's": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com/", imagePullSecrets: ["mirror-creds"]}
	expect: components: kargo: properties: values: {
		image: {repository: "registry.example.com/akuity/kargo", pullSecrets: [{name: "mirror-creds"}]}
		api: oidc: dex: image: repository: "registry.example.com/dexidp/dex"
	}
}

"values win over a parameter's mapping": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, values: {api: replicas: 4, webhooksServer: tls: selfSignedCert: false}}
	expect: components: kargo: properties: values: {
		api: replicas: 4
		webhooksServer: {replicas: 2, tls: selfSignedCert: false}
	}
}

"values may name the admin Secret over adminSecret": test.#AddonRender & {
	addon: ".."
	parameter: values: api: secret: name: "from-values"
	expect: components: kargo: properties: values: api: secret: name: "from-values"
}
