package main

// The 2.x addon installed KEDA through the fluxcd addon as release kedacore, in kube-system.
_from2x: [if context.addon.previousVersion != _|_ if context.addon.previousVersion.major != _|_ {context.addon.previousVersion.major == 2}, false][0]

_install: {
	name:      "keda"
	namespace: parameter.namespace
	chart: {
		source:  "keda"
		repoURL: "https://kedacore.github.io/charts"
		version: parameter.version
		// The oldest of KEDA's two supported minors: its chart takes every value below.
		minVersion: "2.20.0"
		majors: [2]
	}
	keepCRDs: parameter.keepCRDs
	charts: [{
		name: "keda"
		// Each parameter becomes a default, so the same key in parameter.values.keda wins.
		values: {
			// The chart's CRDs are in templates/, so Helm upgrades them; keep leaves them on uninstall.
			if parameter.keepCRDs {
				crds: additionalAnnotations: "helm.sh/resource-policy": *"keep" | _
			}
			operator: replicaCount: *parameter.replicas | _
			webhooks: replicaCount: *parameter.replicas | _
			if parameter.highAvailability {
				podDisruptionBudget: {
					operator: minAvailable: *1 | _
					webhooks: minAvailable: *1 | _
				}
			}
			if parameter.monitoring {
				prometheus: {
					for p in ["operator", "metricServer", "webhooks"] {
						(p): {enabled: *true | _, serviceMonitor: enabled: *true | _}
					}
				}
			}
			if parameter.watchNamespace != _|_ {
				watchNamespace: *parameter.watchNamespace | _
			}
			if parameter.restrictSecretAccess {
				permissions: {
					operator: restrict: secret:     *true | _
					metricServer: restrict: secret: *true | _
				}
			}
			if parameter.tokenAudiences != _|_ {
				permissions: operator: restrict: serviceAccountTokenCreationRoles: *[for t in parameter.tokenAudiences {name: t.name, namespace: t.namespace, audience: t.audience}] | _
			}
			if parameter.podIdentity != _|_ {
				podIdentity: {
					if parameter.podIdentity.aws != _|_ {
						aws: irsa: {enabled: *true | _, roleArn: *parameter.podIdentity.aws.roleArn | _}
					}
					if parameter.podIdentity.azureWorkload != _|_ {
						azureWorkload: {
							enabled:  *true | _
							clientId: *parameter.podIdentity.azureWorkload.clientId | _
							tenantId: *parameter.podIdentity.azureWorkload.tenantId | _
						}
					}
					if parameter.podIdentity.gcp != _|_ {
						gcp: {enabled: *true | _, gcpIAMServiceAccount: *parameter.podIdentity.gcp.serviceAccount | _}
					}
				}
			}
			logging: {
				operator: level:        *parameter.logLevel | _
				webhooks: level:        *parameter.logLevel | _
				metricServer: zapLevel: *parameter.logLevel | _
			}
			if parameter.resources != _|_ {
				resources: {
					operator:     *parameter.resources | _
					metricServer: *parameter.resources | _
					webhooks:     *parameter.resources | _
				}
			}

			// The chart applies these top-level settings to all three pods.
			if parameter.nodeSelector != _|_ {
				nodeSelector: *parameter.nodeSelector | _
			}
			if parameter.tolerations != _|_ {
				tolerations: *parameter.tolerations | _
			}
			if parameter.affinity != _|_ {
				affinity: *parameter.affinity | _
			}
			if parameter.priorityClassName != _|_ {
				priorityClassName: *parameter.priorityClassName | _
			}
			if parameter.imageRegistry != _|_ {
				global: image: registry: *parameter.imageRegistry | _
			}
			if parameter.imagePullSecrets != _|_ {
				imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _
			}
		}
	}, if parameter.httpAddon {
		name: "keda-add-ons-http"
		// Released on a line of its own, numbered apart from KEDA's.
		version: parameter.httpAddonVersion
		after: ["keda"]
		values: {}
	}]

	if parameter.highAvailability && parameter.replicas < 2 {
		_refuse: "highAvailability needs replicas of 2 or more: a PodDisruptionBudget over one pod blocks every drain": true & false
	}

	// Helm can't move a release between namespaces, so the takeover upgrades kedacore where it is.
	if _from2x && parameter.chartInstall && parameter.namespace != "kube-system" {
		_refuseNamespace: "upgrading from keda 2.x: its release kedacore lives in kube-system, and Helm can't move a release to another namespace. Set namespace=kube-system and migration.enabled=true for the addon to take it over": true & false
	}
}

_migrate: {
	topology: "deploy-keda"
	// The migrations are for an upgrade from 2.x, which installed the chart through the fluxcd addon.
	from: major: 2
	// Named only where the release can be taken over, so a wrong namespace is refused once, above.
	if parameter.namespace == "kube-system" {
		takeover: {version: "2.x", helmRelease: "kube-system/kedacore", release: "kedacore"}
	}
	access: [{
		// The 2.x addon's HelmRelease, which the takeover suspends.
		apiGroups: ["helm.toolkit.fluxcd.io"]
		resources: ["helmreleases"]
		resourceNames: ["kedacore"]
		verbs: ["get", "patch"]
	}, {
		// The removed-settings check reads every object KEDA scales or authenticates by, in every namespace.
		apiGroups: ["keda.sh"]
		resources: ["scaledobjects", "scaledjobs", "triggerauthentications", "clustertriggerauthentications"]
		verbs: ["list"]
	}]
}

// The shared install renames a release from the record only when it installs one chart; with the HTTP add-on
// beside KEDA, KEDA's chart still takes the release a takeover kept.
_components: [for c in _install.components {
	c
	if c.type == "helmchart" if c.name == "keda" if len(_install._charts) > 1 if _install.releaseFrom != _|_ if parameter.releaseName == _|_ {
		inputs: [{from: _install.releaseFrom, parameterKey: "release.name"}]
	}
}]

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _components {c}, for c in _migrate.components {c}]
		if _migrate.run {
			workflow: steps: _migrate.steps
		}
		policies: [for p in _install.policies {p}, for p in _migrate.policies {p}, {
			type: "topology"
			name: "deploy-keda"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}]
	}
}
