import "vela/test"

// No component installs the chart.
_noChart: spec: components: [{type: "helmchart"}] @contains() @not()

// The crate's install: an Application holding the v1alpha1 line's steps, which Applications name in full, as
// gitea/v1alpha1/<name>.
_crateStep: {
	_name: string
	kind:  "WorkflowStepDefinition"
	metadata: {
		name: "gitea-v1alpha1-\(_name)"
		labels: {
			"definition.oam.dev/crate":             "gitea"
			"definition.oam.dev/crate-api-version": "v1alpha1"
			"definition.oam.dev/name":              _name
		}
	}
	spec: {crate: "gitea", apiVersion: "v1alpha1"}
}

_crateSteps: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-gitea"
	spec: components: [{
		name: "gitea-v1alpha1-defs"
		properties: objects: [
			_crateStep & {_name: "repository"},
			_crateStep & {_name: "webhook"},
			_crateStep & {_name: "deploy-key"},
		] @contains()
	}]
}]

_inCluster: "http://gitea-http.gitea.svc.cluster.local:3000/"

"installs the pinned gitea chart into gitea on the hub: one pod, SQLite, the admin from its Secret, registration and SSH off": test.#AddonRender & {
	addon: ".."
	expect: {
		components: gitea: {
			type: "helmchart"
			properties: {
				chart: {source: "gitea", repoURL: "https://dl.gitea.com/charts", version: "12.7.0"}
				release: {name: "gitea", namespace: "gitea"}
				values: {
					image: tag: "1.27.3"
					strategy: {type: "Recreate", rollingUpdate?: _|_}
					test: enabled: false
					"postgresql-ha": enabled:  false
					"valkey-cluster": enabled: false
					postgresql: enabled:       false
					valkey: enabled:           false
					gitea: {
						// The chart's published default password is blanked, so it can never apply.
						admin: {existingSecret: "gitea-admin", password: "", email: "gitea@local.domain", passwordMode: "keepUpdated"}
						config: {
							database: {DB_TYPE: "sqlite3", HOST?: _|_, PASSWD?: _|_}
							session: PROVIDER: "memory"
							cache: ADAPTER:    "memory"
							queue: TYPE:       "level"
							server: {
								DOMAIN:           "gitea-http.gitea.svc.cluster.local"
								ROOT_URL:         _inCluster
								SSH_DOMAIN:       "gitea-http.gitea.svc.cluster.local"
								DISABLE_SSH:      true
								START_SSH_SERVER: false
							}
							service: DISABLE_REGISTRATION: true
							repository: {ENABLE_PUSH_CREATE_USER: false, ENABLE_PUSH_CREATE_ORG: false}
							log: LEVEL: "Info"
							webhook?: _|_
						}
						additionalConfigFromEnvs?: _|_
						metrics?:                  _|_
					}
					persistence: {
						enabled: true
						size:    "10Gi"
						annotations: {"helm.sh/resource-policy": "keep", "argocd.argoproj.io/sync-options": "Delete=false"}
						claimName?:    _|_
						storageClass?: _|_
					}
					service: http: {type: "ClusterIP", clusterIP?: _|_, nodePort?: _|_}
					service: ssh: {type: "ClusterIP", clusterIP?: _|_}
					ingress: enabled: false
					gatewayAPI?:        _|_
					resources?:         _|_
					nodeSelector?:      _|_
					tolerations?:       _|_
					affinity?:          _|_
					priorityClassName?: _|_
					global?:            _|_
					replicaCount?:      _|_
				}
			}
		}
		components: "crate-gitea": _crateSteps
		application: spec: policies: [
			{type: "topology", name: "deploy-gitea", properties: {clusters: ["local"], clusterLabelSelector?: _|_}},
		] @contains()
	}
}

"no policy keeps CRDs: the chart ships none": test.#AddonRender & {
	addon: ".."
	expect: application: spec: policies: [{name: "gitea-keep-crds"}] @contains() @not()
}

// KubeVela's installer deletes what its ResourceTracker holds, whatever Helm's keep annotation says.
"keepData keeps the volume claim when the vela installer uninstalls": test.#AddonRender & {
	addon: ".."
	expect: application: spec: policies: [{
		name: "gitea-keep-data"
		type: "garbage-collect"
		properties: rules: [{selector: {componentNames: ["gitea"], resourceTypes: ["PersistentVolumeClaim"]}, strategy: "never"}]
	}] @contains()
}

"keepData false lets the vela installer delete the volume claim": test.#AddonRender & {
	addon: ".."
	parameter: keepData: false
	expect: application: spec: policies: [{name: "gitea-keep-data"}] @contains() @not()
}

// Flux uninstalls through Helm, which honours the keep annotation, and Argo CD honours Delete=false.
"Flux and Argo CD keep the claim by its annotations, with no policy": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: application: spec: policies: [{name: "gitea-keep-data"}] @contains() @not()
}

"ships the gitea-admin and gitea-access config templates": test.#AddonRender & {
	addon: ".."
	expect: configTemplates: {
		"config-template-gitea-admin": {
			metadata: {
				namespace: "vela-system"
				labels: "config.oam.dev/scope": "system"
				annotations: "config.oam.dev/sensitive": "true"
			}
			data: template: =~"password"
		}
		"config-template-gitea-access": {
			metadata: {
				namespace: "vela-system"
				labels: "config.oam.dev/scope": "project"
				annotations: "config.oam.dev/sensitive": "false"
			}
			data: template: =~"authorization"
		}
	}
}

"chartInstall false installs the steps alone": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		application: _noChart
		components: gitea?:        _|_
		components: "crate-gitea": _crateSteps
	}
}

"clusters puts Gitea on the clusters it names instead of the hub": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["prod-a"]
	expect: application: spec: policies: [{type: "topology", name: "deploy-gitea", properties: clusters: ["prod-a"]}] @contains()
}

"installWith flux writes a HelmRelease with the same values": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		application: _noChart
		components: gitea: {
			type: "k8s-objects"
			properties: objects: [{
				kind: "HelmRepository"
				spec: url: "https://dl.gitea.com/charts"
			}, {
				kind: "HelmRelease"
				spec: {
					releaseName:     "gitea"
					targetNamespace: "gitea"
					chart: spec: {chart: "gitea", version: "12.7.0"}
					values: {
						gitea: admin: {existingSecret: "gitea-admin", password: ""}
						strategy: type: "Recreate"
					}
					postRenderers?: _|_
				}
			}]
		}
		plan: {
			scenarios: flux: true
			dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()
		}
	}
}

"installWith argo writes an Argo CD Application": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		application: _noChart
		components: gitea: properties: objects: [{
			kind: "Application"
			metadata: {name: "gitea", namespace: "argocd"}
			spec: source: {repoURL: "https://dl.gitea.com/charts", chart: "gitea", targetRevision: "12.7.0", helm: values: =~"existingSecret: gitea-admin"}
		}]
		plan: {
			scenarios: argo: true
			dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
		}
	}
}

"a range within major 12 is accepted": test.#AddonRender & {
	addon: ".."
	parameter: version: "^12.7.0"
	expect: components: gitea: properties: chart: version: "^12.7.0"
}

"refuses a chart older than 12.7.0": test.#AddonRender & {
	addon: ".."
	parameter: version: "12.6.0"
	expect: error: =~"version 12.6.0 is older than 12.7.0, the oldest this addon supports"
}

"refuses chart 13, whose values the addon doesn't map": test.#AddonRender & {
	addon: ".."
	parameter: version: "^13.0.0"
	expect: error: =~"13"
}

"giteaVersion sets the image tag": test.#AddonRender & {
	addon: ".."
	parameter: giteaVersion: "1.27.2"
	expect: components: gitea: properties: values: image: tag: "1.27.2"
}

"refuses a giteaVersion that isn't a version": test.#AddonRender & {
	addon: ".."
	parameter: giteaVersion: "latest"
	expect: error: =~"latest"
}

// The admin Secret: made in vela-system, by hand or as a Config, and copied into gitea by a Job, so the credentials
// never pass through KubeVela. With none, the Job generates one from what its init container writes.
_adminCopyJob: {
	#secret: *"gitea-admin" | string
	name:    =~"^gitea-admin-copy-[0-9a-f]{10}$"
	type:    "task"
	dependsOn: ["gitea-admin-copy-access"]
	properties: {
		image:   =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
		restart: "OnFailure"
		cmd: ["sh", "-c", =~"get secret .{1,3}SECRET.{1,3} -n vela-system" & =~"addons.oam.dev/copied-from" & !~"stringData"]
		env: [
			{name: "HOME", value: "/tmp"},
			{name: "SECRET", value: #secret},
			{name: "NAMESPACE", value: "gitea"},
			{name: "ROLE", value: "gitea-admin-copy"},
			{name: "KEYS", value: "username password"},
			{name: "OUT", value: "/generated"},
		] @exact()
	}
	traits: [{type: "service-account", properties: name: "gitea-admin-copy"}, {
		type: "json-patch"
		properties: operations: [{
			path: "/spec/template/spec/initContainers"
			value: [{
				name:  "generate"
				image: =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
				command: ["sh", "-c", =~"printf gitea_admin >\"\\$OUT/username\"" & =~"/dev/urandom .*>\"\\$OUT/password\""]
			}]
		}] @contains()
	}]
}

// The chart's Role and RoleBinding, in gitea, letting the Job write that one Secret.
_adminCopyChartObjects: [{
	kind: "Role"
	metadata: name: "gitea-admin-copy"
	rules: [
		{apiGroups: [""], resources: ["secrets"], resourceNames: ["gitea-admin", "gitea-admin-generated"], verbs: ["get", "update", "patch"]},
		{apiGroups: [""], resources: ["secrets"], verbs: ["create"]},
		{apiGroups: ["rbac.authorization.k8s.io"], resources: ["roles"], resourceNames: ["gitea-admin-copy"], verbs: ["get"]},
	] @exact()
}, {
	kind: "RoleBinding"
	roleRef: {kind: "Role", name: "gitea-admin-copy"}
	subjects: [{kind: "ServiceAccount", name: "gitea-admin-copy", namespace: "vela-system"}] @exact()
}]

"a Job copies the admin Config's Secret from vela-system into gitea": test.#AddonRender & {
	addon: ".."
	expect: {
		components: gitea: properties: values: extraDeploy: _adminCopyChartObjects
		components: "gitea-admin-copy-access": {
			type: "k8s-objects"
			properties: objects: [{
				kind: "ServiceAccount"
				metadata: {name: "gitea-admin-copy", namespace: "vela-system"}
			}, {
				kind: "Role"
				metadata: {name: "gitea-admin-copy", namespace: "vela-system"}
				rules: [{apiGroups: [""], resources: ["secrets"], resourceNames: ["gitea-admin"], verbs: ["get"]}] @exact()
			}, {
				kind: "RoleBinding"
				metadata: {name: "gitea-admin-copy", namespace: "vela-system"}
				subjects: [{kind: "ServiceAccount", name: "gitea-admin-copy", namespace: "vela-system"}] @exact()
			}] @exact()
		}
		application: spec: {
			components: [_adminCopyJob] @contains()
			policies: [{name: "gitea-admin-copy-clean-up", type: "garbage-collect", properties: rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}]}] @contains()
		}
	}
}

"another adminSecret is another copy Job, with access to that Secret and its generated one alone": test.#AddonRender & {
	addon: ".."
	parameter: adminSecret: "gitea-admin-2"
	expect: {
		components: gitea: properties: values: extraDeploy: [{rules: [{resourceNames: ["gitea-admin-2", "gitea-admin-2-generated"]}, _, _]}, _]
		components: "gitea-admin-copy-access": properties: objects: [_, {rules: [{resourceNames: ["gitea-admin-2"]}]}, _]
		application: spec: components: [_adminCopyJob & {#secret: "gitea-admin-2"}] @contains()
	}
}

"flux carries the copy's Role in the chart's values": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: gitea: properties: objects: [_, {kind: "HelmRelease", spec: values: extraDeploy: _adminCopyChartObjects}]
		components: "gitea-admin-copy-access": type: "k8s-objects"
	}
}

"chartInstall false copies nothing": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		components: "gitea-admin-copy-access"?: _|_
		application: spec: components: [{type: "task"}] @contains() @not()
	}
}

"adminSecret, adminEmail and adminPasswordMode reach the chart's admin": test.#AddonRender & {
	addon: ".."
	parameter: {adminSecret: "gitea-admin-2", adminEmail: "ops@example.com", adminPasswordMode: "initialOnlyNoReset"}
	expect: components: gitea: properties: values: gitea: admin: {
		existingSecret: "gitea-admin-2"
		email:          "ops@example.com"
		passwordMode:   "initialOnlyNoReset"
		password:       ""
	}
}

"an external database takes its password from a Secret, never from values": test.#AddonRender & {
	addon: ".."
	parameter: {
		database: "external"
		externalDatabase: {
			host: "postgres.db.svc:5432"
			user: "gitea"
			passwordSecret: name: "gitea-db"
			sslMode: "require"
		}
	}
	expect: components: gitea: properties: values: {
		gitea: {
			config: database: {DB_TYPE: "postgres", HOST: "postgres.db.svc:5432", NAME: "gitea", USER: "gitea", SSL_MODE: "require", PASSWD?: _|_}
			config: session: PROVIDER: "memory"
			additionalConfigFromEnvs: [{name: "GITEA__DATABASE__PASSWD", valueFrom: secretKeyRef: {name: "gitea-db", key: "password"}}]
		}
		"postgresql-ha": enabled: false
		postgresql: enabled:      false
	}
}

"an external MySQL database": test.#AddonRender & {
	addon: ".."
	parameter: {
		database: "external"
		externalDatabase: {type: "mysql", host: "mysql.db.svc:3306", name: "git", user: "git", passwordSecret: {name: "db", key: "pw"}}
	}
	expect: components: gitea: properties: values: gitea: {
		config: database: {DB_TYPE: "mysql", NAME: "git", SSL_MODE?: _|_}
		additionalConfigFromEnvs: [{valueFrom: secretKeyRef: {name: "db", key: "pw"}}]
	}
}

"refuses externalDatabase with the sqlite database": test.#AddonRender & {
	addon: ".."
	parameter: externalDatabase: {host: "postgres.db.svc:5432", user: "gitea", passwordSecret: name: "gitea-db"}
	expect: error: =~"externalDatabase is for database external"
}

"refuses the external database without its connection": test.#AddonRender & {
	addon: ".."
	parameter: database: "external"
	expect: error: =~"database external needs externalDatabase"
}

"persistence switched on with only a storage class keeps the 10Gi size": test.#AddonRender & {
	addon: ".."
	parameter: persistence: storageClass: "fast"
	expect: components: gitea: properties: values: persistence: {enabled: true, size: "10Gi", storageClass: "fast"}
}

"persistence takes its size and storage class": test.#AddonRender & {
	addon: ".."
	parameter: persistence: {size: "50Gi", storageClass: "fast"}
	expect: components: gitea: properties: values: persistence: {enabled: true, size: "50Gi", storageClass: "fast", create?: _|_}
}

"persistence.existingClaim mounts a claim the chart doesn't create": test.#AddonRender & {
	addon: ".."
	parameter: persistence: existingClaim: "gitea-data"
	expect: components: gitea: properties: values: persistence: {claimName: "gitea-data", create: false}
}

"persistence off keeps the data in an emptyDir": test.#AddonRender & {
	addon: ".."
	parameter: persistence: enabled: false
	expect: components: gitea: properties: values: persistence: enabled: false
}

"keepData false lets an uninstall delete the volume": test.#AddonRender & {
	addon: ".."
	parameter: keepData: false
	expect: components: gitea: properties: values: persistence: annotations: {
		"helm.sh/resource-policy":          null
		"argocd.argoproj.io/sync-options"?: _|_
	}
}

"node-port exposes the HTTP Service on a node port": test.#AddonRender & {
	addon: ".."
	parameter: {expose: "node-port", nodePort: 30300, host: "192.168.1.20"}
	expect: components: gitea: properties: values: {
		service: http: {type: "NodePort", clusterIP: null, nodePort: 30300}
		ingress: enabled: false
		gitea: config: server: {DOMAIN: "192.168.1.20", ROOT_URL: "http://192.168.1.20:30300/"}
	}
}

"node-port without a host keeps the in-cluster URL": test.#AddonRender & {
	addon: ".."
	parameter: expose: "node-port"
	expect: components: gitea: properties: values: {
		service: http: {type: "NodePort", nodePort?: _|_}
		gitea: config: server: ROOT_URL: _inCluster
	}
}

"load-balancer exposes the HTTP Service through a load balancer": test.#AddonRender & {
	addon: ".."
	parameter: {expose: "load-balancer", host: "git.example.com"}
	expect: components: gitea: properties: values: {
		service: http: {type: "LoadBalancer", clusterIP: null}
		gitea: config: server: {DOMAIN: "git.example.com", ROOT_URL: "http://git.example.com:3000/"}
	}
}

"ingress routes the host to Gitea, and ROOT_URL follows it": test.#AddonRender & {
	addon: ".."
	parameter: {expose: "ingress", host: "git.example.com", ingress: {className: "traefik", annotations: "a": "b"}}
	expect: components: gitea: properties: values: {
		service: http: {type: "ClusterIP", clusterIP: null}
		ingress: {
			enabled:     true
			className:   "traefik"
			annotations: "a": "b"
			hosts: [{host: "git.example.com", paths: [{path: "/", pathType: "Prefix"}]}]
			tls?: _|_
		}
		gatewayAPI?: _|_
		gitea: config: server: {DOMAIN: "git.example.com", SSH_DOMAIN: "git.example.com", ROOT_URL: "http://git.example.com/"}
	}
}

"ingress with a TLS Secret serves https": test.#AddonRender & {
	addon: ".."
	parameter: {expose: "ingress", host: "git.example.com", ingress: tlsSecret: "gitea-tls"}
	expect: components: gitea: properties: values: {
		ingress: tls: [{secretName: "gitea-tls", hosts: ["git.example.com"]}]
		gitea: config: server: ROOT_URL: "https://git.example.com/"
	}
}

"gateway writes an HTTPRoute to the named Gateway": test.#AddonRender & {
	addon: ".."
	parameter: {expose: "gateway", host: "git.example.com", gateway: {parentRefs: [{name: "public", namespace: "gateways", sectionName: "https"}], tls: true}}
	expect: components: gitea: properties: values: {
		service: http: {type: "ClusterIP", clusterIP: null}
		ingress: enabled: false
		gatewayAPI: {
			enabled: true
			core: httpRoute: {
				enabled: true
				parentRefs: [{name: "public", namespace: "gateways", sectionName: "https"}]
				hostnames: ["git.example.com"]
				tls: true
			}
		}
		gitea: config: server: ROOT_URL: "https://git.example.com/"
	}
}

"refuses ingress without a host": test.#AddonRender & {
	addon: ".."
	parameter: expose: "ingress"
	expect: error: =~"expose ingress needs host"
}

"refuses gateway without a host": test.#AddonRender & {
	addon: ".."
	parameter: {expose: "gateway", gateway: parentRefs: [{name: "public"}]}
	expect: error: =~"expose gateway needs host"
}

"refuses ingress settings with another expose": test.#AddonRender & {
	addon: ".."
	parameter: ingress: className: "traefik"
	expect: error: =~"ingress is for expose ingress"
}

"refuses gateway settings with another expose": test.#AddonRender & {
	addon: ".."
	parameter: {expose: "ingress", host: "git.example.com", gateway: parentRefs: [{name: "public"}]}
	expect: error: =~"gateway is for expose gateway"
}

"refuses nodePort with another expose": test.#AddonRender & {
	addon: ".."
	parameter: nodePort: 30300
	expect: error: =~"nodePort is for expose node-port"
}

"rootURL wins over the one the addon works out": test.#AddonRender & {
	addon: ".."
	parameter: rootURL: "http://localhost:3000/"
	expect: components: gitea: properties: values: gitea: config: server: ROOT_URL: "http://localhost:3000/"
}

"releaseName moves the in-cluster URL with the Service names": test.#AddonRender & {
	addon: ".."
	parameter: releaseName: "git"
	expect: components: gitea: properties: {
		release: name: "git"
		values: gitea: config: server: {DOMAIN: "git-gitea-http.gitea.svc.cluster.local", ROOT_URL: "http://git-gitea-http.gitea.svc.cluster.local:3000/"}
	}
}

"a releaseName holding gitea is the Services' prefix as it is": test.#AddonRender & {
	addon: ".."
	parameter: releaseName: "team-gitea"
	expect: components: gitea: properties: values: gitea: config: server: ROOT_URL: "http://team-gitea-http.gitea.svc.cluster.local:3000/"
}

"ssh turns Gitea's SSH server on, on its own Service type": test.#AddonRender & {
	addon: ".."
	parameter: ssh: {enabled: true, serviceType: "NodePort", nodePort: 30022}
	expect: components: gitea: properties: values: {
		gitea: config: server: {DISABLE_SSH: false, START_SSH_SERVER: true}
		service: ssh: {type: "NodePort", clusterIP: null, nodePort: 30022}
	}
}

"ssh set without enabled turns Gitea's SSH server on": test.#AddonRender & {
	addon: ".."
	parameter: ssh: serviceType: "LoadBalancer"
	expect: components: gitea: properties: values: {
		gitea: config: server: {DISABLE_SSH: false, START_SSH_SERVER: true}
		service: ssh: {type: "LoadBalancer", clusterIP: null}
	}
}

"ssh with enabled false keeps Gitea's SSH server off": test.#AddonRender & {
	addon: ".."
	parameter: ssh: enabled: false
	expect: components: gitea: properties: values: {
		gitea: config: server: {DISABLE_SSH: true, START_SSH_SERVER: false}
		service: ssh: {type: "ClusterIP", clusterIP?: _|_}
	}
}

"registration opens sign-up": test.#AddonRender & {
	addon: ".."
	parameter: registration: true
	expect: components: gitea: properties: values: gitea: config: service: DISABLE_REGISTRATION: false
}

"pushToCreate lets a push make the repository": test.#AddonRender & {
	addon: ".."
	parameter: pushToCreate: true
	expect: components: gitea: properties: values: gitea: config: repository: {ENABLE_PUSH_CREATE_USER: true, ENABLE_PUSH_CREATE_ORG: true}
}

"webhookAllowedHosts joins into ALLOWED_HOST_LIST": test.#AddonRender & {
	addon: ".."
	parameter: webhookAllowedHosts: ["private", "*.example.com"]
	expect: components: gitea: properties: values: gitea: config: webhook: ALLOWED_HOST_LIST: "private,*.example.com"
}

"monitoring turns on the metrics endpoint and a ServiceMonitor": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: gitea: properties: values: gitea: metrics: {enabled: true, serviceMonitor: enabled: true}
}

"logLevel sets Gitea's log level": test.#AddonRender & {
	addon: ".."
	parameter: logLevel: "Debug"
	expect: components: gitea: properties: values: gitea: config: log: LEVEL: "Debug"
}

"the pod parameters reach the chart's top-level keys": test.#AddonRender & {
	addon: ".."
	parameter: {
		resources: requests: {cpu: "200m", memory: "256Mi"}
		nodeSelector: disk: "ssd"
		tolerations: [{key: "git", operator: "Exists", effect: "NoSchedule"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "zone", operator: "In", values: ["a"]}]}]
		priorityClassName: "important"
	}
	expect: components: gitea: properties: values: {
		resources: requests: {cpu: "200m", memory: "256Mi"}
		nodeSelector: disk: "ssd"
		tolerations: [{key: "git", operator: "Exists", effect: "NoSchedule"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "zone"}]}]
		priorityClassName: "important"
	}
}

"imageRegistry and imagePullSecrets reach the chart's globals": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com/mirror/", imagePullSecrets: ["pull"]}
	expect: components: gitea: properties: values: global: {imageRegistry: "registry.example.com/mirror", imagePullSecrets: ["pull"]}
}

"values win over the parameters": test.#AddonRender & {
	addon: ".."
	parameter: {
		logLevel: "Debug"
		values: {
			strategy: type: "RollingUpdate"
			image: tag:     "1.27.1"
			gitea: config: {
				log: LEVEL: "Trace"
				server: ROOT_URL: "https://git.internal/"
				service: DISABLE_REGISTRATION: false
			}
			persistence: size: "1Gi"
			test: enabled:     true
		}
	}
	expect: components: gitea: properties: values: {
		strategy: type: "RollingUpdate"
		image: tag:     "1.27.1"
		gitea: config: {
			log: LEVEL: "Trace"
			server: ROOT_URL: "https://git.internal/"
			service: DISABLE_REGISTRATION: false
		}
		persistence: size: "1Gi"
		test: enabled:     true
	}
}

// Each secret the chart would write into an object KubeVela records in the ResourceTracker.
"refuses the admin password in values, naming the gitea-admin Config": test.#AddonRender & {
	addon: ".."
	parameter: values: gitea: admin: password: "hunter2hunter2"
	expect: error: =~"values.gitea.admin.password .*gitea-admin"
}

"refuses the database password in values, naming externalDatabase.passwordSecret": test.#AddonRender & {
	addon: ".."
	parameter: values: gitea: config: database: PASSWD: "x"
	expect: error: =~"values.gitea.config.database.PASSWD .*externalDatabase.passwordSecret"
}

"refuses Gitea's own keys in values, naming the Secret route": test.#AddonRender & {
	addon: ".."
	parameter: values: gitea: config: security: SECRET_KEY: "x"
	expect: error: =~"values.gitea.config.security.SECRET_KEY .*additionalConfigFromEnvs"
}

"refuses the internal token in values": test.#AddonRender & {
	addon: ".."
	parameter: values: gitea: config: security: INTERNAL_TOKEN: "x"
	expect: error: =~"values.gitea.config.security.INTERNAL_TOKEN"
}

"refuses the JWT secret in values": test.#AddonRender & {
	addon: ".."
	parameter: values: gitea: config: oauth2: JWT_SECRET: "x"
	expect: error: =~"values.gitea.config.oauth2.JWT_SECRET"
}

"refuses the mailer password in values": test.#AddonRender & {
	addon: ".."
	parameter: values: gitea: config: mailer: PASSWD: "x"
	expect: error: =~"values.gitea.config.mailer.PASSWD .*additionalConfigFromEnvs"
}

"refuses the metrics token in values": test.#AddonRender & {
	addon: ".."
	parameter: values: gitea: metrics: token: "x"
	expect: error: =~"values.gitea.metrics.token .*additionalConfigFromEnvs"
}

"refuses the signing key in values, naming signing.existingSecret": test.#AddonRender & {
	addon: ".."
	parameter: values: signing: privateKey: "-----BEGIN PGP PRIVATE KEY BLOCK-----"
	expect: error: =~"values.signing.privateKey .*signing.existingSecret"
}

"refuses an LDAP bind password in values, naming the source's existingSecret": test.#AddonRender & {
	addon: ".."
	parameter: values: gitea: ldap: [{name: "corp", bindPassword: "x"}]
	expect: error: =~"values.gitea.ldap.*bindPassword .*existingSecret"
}

"refuses an OAuth secret in values, naming the source's existingSecret": test.#AddonRender & {
	addon: ".."
	parameter: values: gitea: oauth: [{name: "github", key: "id", secret: "x"}]
	expect: error: =~"values.gitea.oauth.*secret .*existingSecret"
}

"refuses an admin Secret blanked in values": test.#AddonRender & {
	addon: ".."
	parameter: values: gitea: admin: existingSecret: ""
	expect: error: =~"adminSecret"
}
