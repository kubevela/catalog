import "vela/test"

// The crate's install: an Application holding the v1alpha1 line's definitions, which Applications name as
// external-secrets/v1alpha1/<name>.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-external-secrets"
	spec: components: [{
		properties: {
			objects: [{
				kind: "ComponentDefinition"
				metadata: name: "external-secrets-v1alpha1-store"
				spec: {crate: "external-secrets", apiVersion: "v1alpha1"}
			}, {
				kind: "ComponentDefinition"
				metadata: name: "external-secrets-v1alpha1-external-secret"
			}, {
				kind: "ComponentDefinition"
				metadata: name: "external-secrets-v1alpha1-password"
			}, {
				kind: "ComponentDefinition"
				metadata: name: "external-secrets-v1alpha1-push-secret"
			}, {
				kind: "TraitDefinition"
				metadata: name: "external-secrets-v1alpha1-secret-env"
			}, {
				kind: "WorkflowStepDefinition"
				metadata: name: "external-secrets-v1alpha1-sync-secret"
			}] @contains()
		}
	}]
}]

_bundle: "https://raw.githubusercontent.com/external-secrets/external-secrets/v2.15.0/deploy/crds/bundle.yaml"

// The Job applying ESO's CRDs, before the chart, on every install and upgrade to a new version.
_crdsJob: {
	name: =~"^external-secrets-crds-[0-9a-f]{10}$"
	type: "task"
	dependsOn: ["external-secrets-crds-access"]
	properties: {
		image:   =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
		restart: "OnFailure"
		env: [{name: "HOME", value: "/tmp"}, {name: "CRDS", value: string}, {name: "FIELD_MANAGER", value: "external-secrets-addon"}] @exact()
	}
}

"installs ESO's chart into external-secrets, without its CRDs, after a Job applies them from the release": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "external-secrets": {
			type: "helmchart"
			dependsOn: [=~"^external-secrets-crds-[0-9a-f]{10}$"] @exact()
			properties: {
				chart: {source: "external-secrets", repoURL: "https://charts.external-secrets.io", version: "2.15.0"}
				release: {name: "external-secrets", namespace: "external-secrets"}
				options: includeCRDs: false
				values: {
					installCRDs:  false
					replicaCount: 1
					leaderElect:  false
					concurrent:   1
					log: level: "info"
					webhook: {
						replicaCount:         1
						failurePolicy:        "Fail"
						log: level:           "info"
						certManager?:         _|_
						podDisruptionBudget?: _|_
						priorityClassName?:   _|_
						image?:               _|_
					}
					certController: {
						create:               true
						replicaCount:         1
						log: level:           "info"
						podDisruptionBudget?: _|_
					}
					serviceAccount?:      _|_
					podLabels?:           _|_
					podDisruptionBudget?: _|_
					serviceMonitor?:      _|_
					global?:              _|_
					resources?:           _|_
					priorityClassName?:   _|_
					image?:               _|_
				}
			}
		}
		components: "crate-external-secrets": _crateDefs
		application: spec: {
			components: [_crdsJob & {properties: env: [_, {value: _bundle}, _]}] @contains()
			policies: [
				{type: "topology", name: "deploy-external-secrets", properties: {clusterLabelSelector: {}, clusters?: _|_}},
				{name: "external-secrets-crds-clean-up", type: "garbage-collect", properties: rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}]},
			] @contains()
		}
		configTemplates: "config-template-external-secrets-credentials": metadata: {
			labels: "config.oam.dev/scope":          "project"
			annotations: "config.oam.dev/sensitive": "true"
		}
		plan: dependencies?: _|_
	}
}

"the CRDs Job's account may touch CustomResourceDefinitions only": test.#AddonRender & {
	addon: ".."
	expect: components: "external-secrets-crds-access": properties: {
		objects: [{
			kind: "ServiceAccount"
			metadata: {name: "external-secrets-crds", namespace: "vela-system"}
		}, {
			kind: "ClusterRole"
			rules: [{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], verbs: ["get", "list", "create", "patch", "update"]}] @exact()
		}, {
			kind: "ClusterRoleBinding"
		}] @exact()
	}
}

"another 2.x release fetches its own CRDs": test.#AddonRender & {
	addon: ".."
	parameter: version: "2.14.0"
	expect: {
		components: "external-secrets": properties: chart: version: "2.14.0"
		application: spec: components: [_crdsJob & {properties: env: [_, {value: "https://raw.githubusercontent.com/external-secrets/external-secrets/v2.14.0/deploy/crds/bundle.yaml"}, _]}] @contains()
	}
}

"crdsURL points the Job at a mirror of the repository": test.#AddonRender & {
	addon: ".."
	parameter: crdsURL: "https://mirror.example.com/eso/"
	expect: application: spec: components: [_crdsJob & {properties: env: [_, {value: "https://mirror.example.com/eso/v2.15.0/deploy/crds/bundle.yaml"}, _]}] @contains()
}

"refuses a version range, since the Job applies one release's CRDs": test.#AddonRender & {
	addon: ".."
	parameter: version: "^2.8"
	expect: error: =~"version \\^2.8 is a range, and the CRDs Job applies one release's CRDs: give an exact version"
}

"refuses a release older than 2.7.0": test.#AddonRender & {
	addon: ".."
	parameter: version: "2.6.0"
	expect: error: =~"version 2.6.0 is older than 2.7.0, the oldest this addon supports"
}

"refuses ESO 3, which the definitions don't know": test.#AddonRender & {
	addon: ".."
	parameter: version: "3.0.0"
	expect: error: =~"version 3.0.0 is major 3: this addon has definitions for major 2"
}

"chartInstall false installs the definitions alone, with no chart or CRDs Job": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		components: {
			"external-secrets"?:             _|_
			"external-secrets-crds-access"?: _|_
			"crate-external-secrets":        _crateDefs
		}
		application: spec: policies: [{name: "external-secrets-crds-clean-up"}] @contains() @not()
	}
}

"installWith flux renders a HelmRelease without the CRDs, after the Job": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: "external-secrets": {
			type: "k8s-objects"
			dependsOn: [=~"^external-secrets-crds-"]
			properties: objects: [{
				kind: "HelmRepository"
				spec: url: "https://charts.external-secrets.io"
			}, {
				kind: "HelmRelease"
				metadata: {name: "external-secrets", namespace: "vela-system"}
				spec: {
					targetNamespace: "external-secrets"
					chart: spec: {chart: "external-secrets", version: "2.15.0"}
					install: crds: "Skip"
					upgrade: crds: "Skip"
					values: installCRDs: false
				}
			}]
		}
		plan: dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()
	}
}

"installWith argo renders an Argo CD Application skipping the CRDs": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: "external-secrets": properties: objects: [{
			kind: "Application"
			metadata: namespace: "argocd"
			spec: {
				source: {repoURL: "https://charts.external-secrets.io", chart: "external-secrets", targetRevision: "2.15.0", helm: skipCrds: true}
				destination: namespace: "external-secrets"
			}
		}]
		plan: dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
	}
}

"replicas sets every Deployment's, and more than one elects a leader": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 2
	expect: components: "external-secrets": properties: values: {
		replicaCount: 2
		leaderElect:  true
		webhook: replicaCount:        2
		certController: replicaCount: 2
	}
}

"highAvailability gives each Deployment a PodDisruptionBudget": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, highAvailability: true}
	expect: components: "external-secrets": properties: values: {
		podDisruptionBudget: enabled:                true
		webhook: podDisruptionBudget: enabled:       true
		certController: podDisruptionBudget: enabled: true
	}
}

"refuses highAvailability with one replica, which a budget would never let drain": test.#AddonRender & {
	addon: ".."
	parameter: highAvailability: true
	expect: error: =~"highAvailability needs replicas of 2 or more"
}

"certificates cert-manager has cert-manager issue the webhook's certificate, and depends on its addon": test.#AddonRender & {
	addon: ".."
	parameter: {certificates: "cert-manager", issuer: name: "platform-ca"}
	expect: {
		components: "external-secrets": properties: values: {
			certController: create: false
			webhook: certManager: {
				enabled: true
				cert: issuerRef: {group: "cert-manager.io", kind: "ClusterIssuer", name: "platform-ca"} @exact()
			}
		}
		plan: {
			scenarios: "cert-manager": true
			dependencies: [{name: "cert-manager", version: ">=3.0.0"}] @contains()
		}
	}
}

"an Issuer in ESO's own namespace will do too": test.#AddonRender & {
	addon: ".."
	parameter: {certificates: "cert-manager", issuer: {name: "eso-ca", kind: "Issuer"}}
	expect: components: "external-secrets": properties: values: webhook: certManager: cert: issuerRef: {kind: "Issuer", name: "eso-ca"}
}

"refuses cert-manager certificates without an issuer": test.#AddonRender & {
	addon: ".."
	parameter: certificates: "cert-manager"
	expect: error: =~"issuer"
}

"the built-in certificates need no cert-manager": test.#AddonRender & {
	addon: ".."
	expect: plan: dependencies?: _|_
}

"AWS pod identity annotates the controller's account with its role": test.#AddonRender & {
	addon: ".."
	parameter: podIdentity: aws: roleArn: "arn:aws:iam::111122223333:role/eso"
	expect: components: "external-secrets": properties: values: {
		serviceAccount: annotations: {"eks.amazonaws.com/role-arn": "arn:aws:iam::111122223333:role/eso"} @exact()
		podLabels?: _|_
	}
}

"GCP pod identity names the Google service account": test.#AddonRender & {
	addon: ".."
	parameter: podIdentity: gcp: serviceAccount: "eso@shop.iam.gserviceaccount.com"
	expect: components: "external-secrets": properties: values: serviceAccount: annotations: {"iam.gke.io/gcp-service-account": "eso@shop.iam.gserviceaccount.com"} @exact()
}

"Azure workload identity annotates the account and labels the pods": test.#AddonRender & {
	addon: ".."
	parameter: podIdentity: azureWorkload: clientId: "00000000-0000-0000-0000-000000000001"
	expect: components: "external-secrets": properties: values: {
		serviceAccount: annotations: {"azure.workload.identity/client-id": "00000000-0000-0000-0000-000000000001"} @exact()
		podLabels: {"azure.workload.identity/use": "true"} @exact()
	}
}

"refuses two pod identities at once": test.#AddonRender & {
	addon: ".."
	parameter: podIdentity: {
		aws: roleArn: "arn:aws:iam::111122223333:role/eso"
		gcp: serviceAccount: "eso@shop.iam.gserviceaccount.com"
	}
	// Its branches are closed, so a second identity is a field the chosen one does not allow.
	expect: error: =~"podIdentity\\.(aws|gcp): field not allowed"
}

"logLevel reaches all three": test.#AddonRender & {
	addon: ".."
	parameter: logLevel: "debug"
	expect: components: "external-secrets": properties: values: {
		log: level: "debug"
		webhook: log: level:        "debug"
		certController: log: level: "debug"
	}
}

"monitoring turns on the ServiceMonitors": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: "external-secrets": properties: values: serviceMonitor: enabled: true
}

"webhookFailurePolicy Ignore lets objects through while the webhook is down": test.#AddonRender & {
	addon: ".."
	parameter: webhookFailurePolicy: "Ignore"
	expect: components: "external-secrets": properties: values: webhook: failurePolicy: "Ignore"
}

"concurrent reconciles more ExternalSecrets at once": test.#AddonRender & {
	addon: ".."
	parameter: concurrent: 4
	expect: components: "external-secrets": properties: values: concurrent: 4
}

"placement reaches every pod through the chart's globals": test.#AddonRender & {
	addon: ".."
	parameter: {
		nodeSelector: "kubernetes.io/os": "linux"
		tolerations: [{key: "dedicated", operator: "Equal", value: "platform", effect: "NoSchedule"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool", operator: "In", values: ["platform"]}]}]
		priorityClassName: "platform"
	}
	expect: components: "external-secrets": properties: values: {
		global: {
			nodeSelector: "kubernetes.io/os": "linux"
			tolerations: [{key: "dedicated", operator: "Equal", value: "platform", effect: "NoSchedule"}]
			affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool", operator: "In", values: ["platform"]}]}]
		}
		priorityClassName: "platform"
		webhook: priorityClassName:        "platform"
		certController: priorityClassName: "platform"
	}
}

"resources are the controller's": test.#AddonRender & {
	addon: ".."
	parameter: resources: {requests: {cpu: "100m", memory: "128Mi"}, limits: memory: "512Mi"}
	expect: components: "external-secrets": properties: values: {
		resources: {requests: {cpu: "100m", memory: "128Mi"}, limits: memory: "512Mi"}
		webhook: resources?:        _|_
		certController: resources?: _|_
	}
}

"imageRegistry, imagePullSecrets and imageFlavour reach every image": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com/mirror/", imagePullSecrets: ["mirror-creds"], imageFlavour: "ubi-boringssl"}
	expect: components: "external-secrets": properties: values: {
		global: {
			repository: "registry.example.com/mirror/external-secrets/external-secrets"
			imagePullSecrets: [{name: "mirror-creds"}]
		}
		image: flavour:                "ubi-boringssl"
		webhook: image: flavour:        "ubi-boringssl"
		certController: image: flavour: "ubi-boringssl"
	}
}

"values win over a parameter, and set what no parameter does": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, values: {replicaCount: 3, processPushSecret: false}}
	expect: components: "external-secrets": properties: values: {
		replicaCount:      3
		processPushSecret: false
		webhook: replicaCount: 2
	}
}

"clusters limits where it installs": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["local", "eu-1"]
	expect: application: spec: policies: [{type: "topology", name: "deploy-external-secrets", properties: {clusters: ["local", "eu-1"], clusterLabelSelector?: _|_}}] @contains()
}
