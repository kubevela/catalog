package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"strings"
)

// The chart names its objects <release>-gitea, or the release alone when it holds "gitea".
_release: [if parameter.releaseName != _|_ {parameter.releaseName}, "gitea"][0]
_fullname: [if strings.Contains(_release, "gitea") {_release}, "\(_release)-gitea"][0]
_inCluster: "\(_fullname)-http.gitea.svc.cluster.local"

// Gitea's domain and root URL, which every clone URL it shows is built from. The chart's own fall back to its ingress
// example, git.example.com, even with the ingress off.
_domain: [if parameter.host != _|_ {parameter.host}, _inCluster][0]
_https: [
	if parameter.expose == "ingress" if parameter.ingress.tlsSecret != _|_ {true},
	if parameter.expose == "gateway" if parameter.gateway.tls != _|_ {parameter.gateway.tls},
	false,
][0]
_rootURL: [
	if parameter.rootURL != _|_ {parameter.rootURL},
	if parameter.host != _|_ if parameter.expose == "ingress" || parameter.expose == "gateway" {
		"\([if _https {"https"}, "http"][0])://\(parameter.host)/"
	},
	if parameter.host != _|_ if parameter.expose == "node-port" if parameter.nodePort != _|_ {"http://\(parameter.host):\(parameter.nodePort)/"},
	if parameter.host != _|_ if parameter.expose == "load-balancer" {"http://\(parameter.host):3000/"},
	"http://\(_inCluster):3000/",
][0]

_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, ""][0]
_external: parameter.database == "external" && parameter.externalDatabase != _|_

// Gitea's volume is a 10Gi claim unless persistence is set.
_persistence: *parameter.persistence | {enabled: true, size: "10Gi"}

// Gitea's SSH server is off unless ssh is set.
_ssh: *parameter.ssh | {enabled: false, serviceType: "ClusterIP"}

_copy: _adminCopy & {
	#name:      "gitea"
	#namespace: "gitea"
	#secret:    parameter.adminSecret
	#on:        parameter.chartInstall && parameter.secretSource == "config"
}

// With credentials from External Secrets, an ExternalSecret keeps the admin Secret, and the database password's if its
// remote reference is set. They go in with the chart, as the namespace they are made in is the chart's.
if parameter.secretSource == "external-secrets" {
	_secretSource: secrets: {
		"\(parameter.adminSecret)": {
			namespace: "gitea"
			data: {
				username: {key: parameter.adminCredentials.key, property: parameter.adminCredentials.usernameProperty}
				password: {key: parameter.adminCredentials.key, property: parameter.adminCredentials.passwordProperty}
			}
		}
		if parameter.database == "external" if parameter.externalDatabase.passwordRemoteRef != _|_ {
			"\(parameter.externalDatabase.passwordSecret.name)": {
				namespace: "gitea"
				data: "\(parameter.externalDatabase.passwordSecret.key)": parameter.externalDatabase.passwordRemoteRef
			}
		}
	}
}
_chartObjects: [
	for o in _copy.chartObjects {o},
	if parameter.chartInstall for c in _secretSource.components for o in c.properties.objects {o},
]

_install: {
	name: "gitea"
	// Fixed, so the in-cluster URL and the namespace the admin Secret is copied into are always the same.
	namespace: "gitea"
	chart: {
		source:  "gitea"
		repoURL: "https://dl.gitea.com/charts"
		version: parameter.version
		// The only 12.x chart with Gitea 1.27 and the Gateway API values expose gateway maps onto.
		minVersion: "12.7.0"
		majors: [12]
	}
	// The chart ships no CRDs.
	keepCRDs: false
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		image: tag: *parameter.giteaVersion | _
		// One pod on a ReadWriteOnce volume holding SQLite and the queue: a surge pod beside the old one fights over both.
		strategy: type: *"Recreate" | _
		// A Helm test hook Pod, which no installer here runs.
		test: enabled: *false | _
		// The Bitnami subcharts, on by default in the chart, run frozen, unpatched images.
		"postgresql-ha": enabled:  *false | _
		"valkey-cluster": enabled: *false | _
		postgresql: enabled:       *false | _
		valkey: enabled:           *false | _
		gitea: {
			admin: {
				existingSecret: *parameter.adminSecret | _
				// The chart publishes a default password; blank, it can never apply.
				password:     *"" | _
				email:        *parameter.adminEmail | _
				passwordMode: *parameter.adminPasswordMode | _
			}
			config: {
				database: {
					if !_external {DB_TYPE: *"sqlite3" | _}
					if _external {
						DB_TYPE: *parameter.externalDatabase.type | _
						HOST:    *parameter.externalDatabase.host | _
						NAME:    *parameter.externalDatabase.name | _
						USER:    *parameter.externalDatabase.user | _
						if parameter.externalDatabase.sslMode != _|_ {SSL_MODE: *parameter.externalDatabase.sslMode | _}
					}
				}
				session: PROVIDER: *"memory" | _
				cache: ADAPTER:    *"memory" | _
				queue: TYPE:       *"level" | _
				server: {
					DOMAIN:           *_domain | _
					ROOT_URL:         *_rootURL | _
					SSH_DOMAIN:       *_domain | _
					DISABLE_SSH:      *!_ssh.enabled | _
					START_SSH_SERVER: *_ssh.enabled | _
				}
				service: DISABLE_REGISTRATION: *!parameter.registration | _
				repository: {
					ENABLE_PUSH_CREATE_USER: *parameter.pushToCreate | _
					ENABLE_PUSH_CREATE_ORG:  *parameter.pushToCreate | _
				}
				if parameter.webhookAllowedHosts != _|_ {
					webhook: ALLOWED_HOST_LIST: *strings.Join(parameter.webhookAllowedHosts, ",") | _
				}
				log: LEVEL: *parameter.logLevel | _
			}
			// The password reaches Gitea's environment from its Secret, never through the addon.
			if _external {
				additionalConfigFromEnvs: *[{
					name: "GITEA__DATABASE__PASSWD"
					valueFrom: secretKeyRef: {name: parameter.externalDatabase.passwordSecret.name, key: parameter.externalDatabase.passwordSecret.key}
				}] | _
			}
			if parameter.monitoring {
				metrics: {enabled: *true | _, serviceMonitor: enabled: *true | _}
			}
		}
		persistence: {
			enabled: *_persistence.enabled | _
			size:    *_persistence.size | _
			if _persistence.storageClass != _|_ {storageClass: *_persistence.storageClass | _}
			if _persistence.existingClaim != _|_ {
				claimName: *_persistence.existingClaim | _
				create:    *false | _
			}
			// Helm and Flux leave a resource carrying the first at uninstall, Argo CD one carrying the second. The chart sets
			// the first by default; null takes it out.
			annotations: {
				if parameter.keepData {
					"helm.sh/resource-policy":          *"keep" | _
					"argocd.argoproj.io/sync-options": *"Delete=false" | _
				}
				if !parameter.keepData {"helm.sh/resource-policy": *null | _}
			}
		}
		service: {
			http: {
				type: *{"port-forward": "ClusterIP", "node-port": "NodePort", "load-balancer": "LoadBalancer", ingress: "ClusterIP", gateway: "ClusterIP"}[parameter.expose] | _
				// The chart's Service is headless by default; anything in front of it gets a cluster IP.
				if parameter.expose != "port-forward" {clusterIP: *null | _}
				if parameter.expose == "node-port" if parameter.nodePort != _|_ {nodePort: *parameter.nodePort | _}
			}
			ssh: {
				type: *_ssh.serviceType | _
				if _ssh.serviceType != "ClusterIP" {clusterIP: *null | _}
				if _ssh.nodePort != _|_ {nodePort: *_ssh.nodePort | _}
			}
		}
		ingress: {
			enabled: *(parameter.expose == "ingress") | _
			if parameter.expose == "ingress" if parameter.host != _|_ {
				hosts: *[{host: parameter.host, paths: [{path: "/", pathType: "Prefix"}]}] | _
				if parameter.ingress.className != _|_ {className: *parameter.ingress.className | _}
				if parameter.ingress.annotations != _|_ {annotations: *parameter.ingress.annotations | _}
				if parameter.ingress.tlsSecret != _|_ {
					tls: *[{secretName: parameter.ingress.tlsSecret, hosts: [parameter.host]}] | _
				}
			}
		}
		if parameter.expose == "gateway" if parameter.host != _|_ {
			gatewayAPI: {
				enabled: *true | _
				core: httpRoute: {
					enabled:    *true | _
					parentRefs: *parameter.gateway.parentRefs | _
					hostnames:  *[parameter.host] | _
					tls:        *parameter.gateway.tls | _
				}
			}
		}
		if parameter.resources != _|_ {resources: *parameter.resources | _}
		if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
		if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
		if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
		if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
		if len(_chartObjects) > 0 {extraDeploy: *_chartObjects | _}
		if _registry != "" || parameter.imagePullSecrets != _|_ {
			global: {
				if _registry != "" {imageRegistry: *_registry | _}
				if parameter.imagePullSecrets != _|_ {imagePullSecrets: *parameter.imagePullSecrets | _}
			}
		}
	}
}

// Secrets the chart would write into objects KubeVela records, Secret data included, in the ResourceTracker, each with
// the route that keeps it in a Secret of the user's.
_envRoute: "set it from a Secret through values.gitea.additionalConfigFromEnvs"
_secretKeys: [
	{path: ["gitea", "admin", "password"], route: "put it in the Secret adminSecret names, a Config of the gitea-admin template"},
	{path: ["gitea", "config", "database", "PASSWD"], route: "use database external with externalDatabase.passwordSecret"},
	{path: ["gitea", "config", "security", "SECRET_KEY"], route: "Gitea makes its own on first start; to choose it, \(_envRoute) as GITEA__SECURITY__SECRET_KEY"},
	{path: ["gitea", "config", "security", "INTERNAL_TOKEN"], route: "Gitea makes its own on first start; to choose it, \(_envRoute) as GITEA__SECURITY__INTERNAL_TOKEN"},
	{path: ["gitea", "config", "oauth2", "JWT_SECRET"], route: "Gitea makes its own on first start; to choose it, \(_envRoute) as GITEA__OAUTH2__JWT_SECRET"},
	{path: ["gitea", "config", "mailer", "PASSWD"], route: "\(_envRoute) as GITEA__MAILER__PASSWD"},
	{path: ["gitea", "metrics", "token"], route: "\(_envRoute) as GITEA__METRICS__TOKEN"},
	{path: ["signing", "privateKey"], route: "put the key in a Secret and name it in values.signing.existingSecret"},
]
_values: [if parameter.values != _|_ {parameter.values}, {}][0]
_at: {for i, k in _secretKeys {"\(i)": [
	if len(k.path) == 2 if _values[k.path[0]][k.path[1]] != _|_ {true},
	if len(k.path) == 3 if _values[k.path[0]][k.path[1]][k.path[2]] != _|_ {true},
	if len(k.path) == 4 if _values[k.path[0]][k.path[1]][k.path[2]][k.path[3]] != _|_ {true},
	false,
][0]}}
_listSecrets: [
	for i, s in [if _values.gitea.ldap != _|_ {_values.gitea.ldap}, []][0] if s.bindPassword != _|_ {
		"values.gitea.ldap[\(i)].bindPassword would be recorded in plain text in the ResourceTracker: put bindDn and bindPassword in a Secret and name it in the source's existingSecret"
	},
	for i, s in [if _values.gitea.oauth != _|_ {_values.gitea.oauth}, []][0] if s.secret != _|_ {
		"values.gitea.oauth[\(i)].secret would be recorded in plain text in the ResourceTracker: put key and secret in a Secret and name it in the source's existingSecret"
	},
]

// Addon templates take no errs, so a refusal is a conflict whose path is the message.
_problems: [
	for i, k in _secretKeys if _at["\(i)"] {
		"values.\(strings.Join(k.path, ".")) would be recorded in plain text in the ResourceTracker: \(k.route)"
	},
	for p in _listSecrets {p},
	// A blank one would fall back to the chart's published default password.
	if _install._values.gitea.admin.existingSecret == "" {
		"values.gitea.admin.existingSecret must name a Secret: set adminSecret instead"
	},
	if parameter.externalDatabase != _|_ if parameter.database != "external" {
		"externalDatabase is for database external: set database, or leave externalDatabase unset"
	},
	if parameter.database == "external" if parameter.externalDatabase == _|_ {
		"database external needs externalDatabase: its host, user and passwordSecret"
	},
	if parameter.database == "external" if parameter.externalDatabase.passwordRemoteRef != _|_ if parameter.secretSource != "external-secrets" {
		"externalDatabase.passwordRemoteRef is for secretSource external-secrets: set secretSource, or leave passwordRemoteRef unset"
	},
	if parameter.expose == "ingress" || parameter.expose == "gateway" if parameter.host == _|_ {
		"expose \(parameter.expose) needs host, the name Gitea is reached at"
	},
	if parameter.ingress != _|_ if parameter.expose != "ingress" {
		"ingress is for expose ingress: set expose, or leave ingress unset"
	},
	if parameter.gateway != _|_ if parameter.expose != "gateway" {
		"gateway is for expose gateway: set expose, or leave gateway unset"
	},
	if parameter.nodePort != _|_ if parameter.expose != "node-port" {
		"nodePort is for expose node-port: set expose, or leave nodePort unset"
	},
]
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}, for c in _copy.components {c}]
		policies: [for p in _install.policies {p}, for p in _copy.policies {p}, {
			type: "topology"
			name: "deploy-gitea"
			properties: clusters: [if parameter.clusters != _|_ {parameter.clusters}, ["local"]][0]
		},
			// KubeVela's installer deletes what it applied, Helm's keep annotation or not; Flux and Argo CD honour theirs.
			if parameter.keepData && parameter.chartInstall && parameter.installWith == "vela" {
				name: "gitea-keep-data"
				type: "garbage-collect"
				properties: rules: [{
					selector: {componentNames: ["gitea"], resourceTypes: ["PersistentVolumeClaim"]}
					strategy: "never"
				}]
			},
		]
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
