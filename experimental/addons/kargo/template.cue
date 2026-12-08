package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"strings"
)

// The chart's workloads, each of which takes the pod parameters.
_workloads: ["api", "controller", "managementController", "webhooksServer", "externalWebhooksServer", "garbageCollector"]
// The namespaces the chart makes for credentials shared across Projects and for Kargo's own.
_sharedNamespaces: ["kargo-shared-resources", "kargo-system-resources"]

_ownSecrets: parameter.certificates == "own-secrets"
_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, ""][0]

_copy: _adminCopy & {
	#name:      "kargo"
	#namespace: "kargo"
	#secret: [if parameter.adminAccount {parameter.adminSecret}, ""][0]
	#on: parameter.chartInstall && parameter.adminAccount && parameter.secretSource == "config"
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

// _adminCopy copies the admin Config's Secret from vela-system, where VelaUX and vela config create put a system
// Config, into the namespace the chart reads it from. A Job does the copy so the credentials never pass through
// KubeVela, which records what it applies in the ResourceTracker. Its access: get on that one Secret in vela-system,
// from the addon; get, update and patch on it in the chart's namespace, and create there, as RBAC can't narrow create
// to a name, from a Role the chart makes, since the namespace is the chart's. The copy is owned by that Role, so it goes
// when the chart does. A Secret of that name already there that the Job didn't make is left alone.
_adminCopy: {
	#name:      string
	#namespace: string
	#secret:    string
	#on:        bool

	let N = "\(#name)-admin-copy"
	let Script = """
		set -eu
		while :; do
			if label=$(kubectl get secret "$SECRET" -n "$NAMESPACE" -o jsonpath='{.metadata.labels.addons\\.oam\\.dev/copied-from}' 2>/dev/null); then
				if [ "$label" != vela-system ]; then
					echo "$NAMESPACE/$SECRET was made by hand: left as it is"
					exit 0
				fi
			fi
			if data=$(kubectl get secret "$SECRET" -n vela-system -o jsonpath='{.data}' 2>/dev/null) && [ -n "$data" ]; then
				if uid=$(kubectl get role "$ROLE" -n "$NAMESPACE" -o jsonpath='{.metadata.uid}' 2>/dev/null) && [ -n "$uid" ]; then
					printf '{"apiVersion":"v1","kind":"Secret","type":"Opaque","metadata":{"name":"%s","namespace":"%s","labels":{"addons.oam.dev/copied-from":"vela-system"},"ownerReferences":[{"apiVersion":"rbac.authorization.k8s.io/v1","kind":"Role","name":"%s","uid":"%s"}]},"data":%s}' \\
						"$SECRET" "$NAMESPACE" "$ROLE" "$uid" "$data" |
						kubectl apply --server-side --force-conflicts --field-manager=kubevela-addon -f - >/dev/null
					echo "copied vela-system/$SECRET to $NAMESPACE"
					exit 0
				fi
			fi
			echo "waiting for the Secret $SECRET in vela-system, or in $NAMESPACE, and for the chart's Role $ROLE"
			sleep 10
		done
		"""
	let Spec = {
		type: "task"
		dependsOn: ["\(N)-access"]
		properties: {
			// Pinned by digest: kubectl.
			image:   "alpine/k8s:1.35.10@sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5"
			restart: "OnFailure"
			cmd: ["sh", "-c", Script]
			env: [
				{name: "HOME", value: "/tmp"},
				{name: "SECRET", value: #secret},
				{name: "NAMESPACE", value: #namespace},
				{name: "ROLE", value: N},
			]
		}
		traits: [{type: "service-account", properties: name: N}, {
			type: "json-patch"
			properties: operations: [
				{op: "add", path: "/spec/backoffLimit", value: 1000},
				{op: "add", path: "/spec/template/spec/securityContext", value: {runAsNonRoot: true, runAsUser: 65534, seccompProfile: type: "RuntimeDefault"}},
				{op: "add", path: "/spec/template/spec/containers/0/securityContext", value: {
					allowPrivilegeEscalation: false
					readOnlyRootFilesystem:   true
					capabilities: drop: ["ALL"]
				}},
				{op: "add", path: "/spec/template/spec/volumes", value: [{name: "tmp", emptyDir: {}}]},
				{op: "add", path: "/spec/template/spec/containers/0/volumeMounts", value: [{name: "tmp", mountPath: "/tmp"}]},
			]
		}]
	}

	// The chart's objects: the Role and RoleBinding in its namespace.
	chartObjects: [...{...}]
	components: [...{...}]
	policies: [...{...}]
	if #on {
		chartObjects: [{
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "Role"
			metadata: name: N
			rules: [
				{apiGroups: [""], resources: ["secrets"], resourceNames: [#secret], verbs: ["get", "update", "patch"]},
				{apiGroups: [""], resources: ["secrets"], verbs: ["create"]},
				{apiGroups: ["rbac.authorization.k8s.io"], resources: ["roles"], resourceNames: [N], verbs: ["get"]},
			]
		}, {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "RoleBinding"
			metadata: name: N
			roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: N}
			subjects: [{kind: "ServiceAccount", name: N, namespace: "vela-system"}]
		}]
		components: [{
			name: "\(N)-access"
			type: "k8s-objects"
			properties: objects: [{
				apiVersion: "v1"
				kind:       "ServiceAccount"
				metadata: {name: N, namespace: "vela-system"}
			}, {
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind:       "Role"
				metadata: {name: N, namespace: "vela-system"}
				rules: [{apiGroups: [""], resources: ["secrets"], resourceNames: [#secret], verbs: ["get"]}]
			}, {
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind:       "RoleBinding"
				metadata: {name: N, namespace: "vela-system"}
				roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: N}
				subjects: [{kind: "ServiceAccount", name: N, namespace: "vela-system"}]
			}]
		},
			// A Job's pod template can't change, so another Secret is another Job.
			Spec & {name: "\(N)-\(strings.SliceRunes(hex.Encode(sha256.Sum256(json.Marshal(Spec))), 0, 10))"},
		]
		policies: [{
			// Deleting a Job orphans its pods unless told otherwise.
			name: "\(N)-clean-up"
			type: "garbage-collect"
			properties: rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}]
		}]
	}
}
