package main

import "strings"

_certManager: parameter.certificates == "cert-manager"
_identities: [for k in ["aws", "azureWorkload", "gcp"] if parameter.podIdentity[k] != _|_ {k}]
_identity: *parameter.podIdentity | {}

_install: {
	name:      "external-secrets"
	namespace: "external-secrets"
	chart: {
		source:  "external-secrets"
		repoURL: "https://charts.external-secrets.io"
		version: parameter.version
		// syncWindows on ExternalSecrets and the openBao provider arrive in 2.7.0.
		minVersion: "2.7.0"
		majors: [2]
	}
	keepCRDs: true
	// The CRDs are 2 MiB, two of them over 700 KiB, so they come from the release's CRD-only manifest, not the chart.
	crdJob: urls: ["\(strings.TrimSuffix(parameter.crdsURL, "/"))/v\(parameter.version)/deploy/crds/bundle.yaml"]
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		// The chart keeps its CRDs in templates/, behind this switch, so skipping crds/ alone would install them.
		installCRDs:  false
		replicaCount: *parameter.replicas | _
		// Two replicas without it both reconcile.
		leaderElect: *(parameter.replicas > 1) | _
		concurrent:  *parameter.concurrent | _
		log: level: *parameter.logLevel | _
		webhook: {
			replicaCount:  *parameter.replicas | _
			failurePolicy: *parameter.webhookFailurePolicy | _
			log: level: *parameter.logLevel | _
			if _certManager {
				certManager: {
					enabled: *true | _
					cert: issuerRef: {
						group: *"cert-manager.io" | _
						kind:  *parameter.issuer.kind | _
						name:  *parameter.issuer.name | _
					}
				}
			}
			if parameter.highAvailability {podDisruptionBudget: enabled: *true | _}
			if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
			if parameter.imageFlavour != "distroless" {image: flavour: *parameter.imageFlavour | _}
		}
		certController: {
			// cert-manager's Certificate replaces the cert-controller, which would otherwise fight it over the Secret.
			create:       *!_certManager | _
			replicaCount: *parameter.replicas | _
			log: level: *parameter.logLevel | _
			if parameter.highAvailability {podDisruptionBudget: enabled: *true | _}
			if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
			if parameter.imageFlavour != "distroless" {image: flavour: *parameter.imageFlavour | _}
		}
		if parameter.highAvailability {podDisruptionBudget: enabled: *true | _}
		if parameter.monitoring {serviceMonitor: enabled: *true | _}
		if _identity.aws != _|_ {
			serviceAccount: annotations: "eks.amazonaws.com/role-arn": *_identity.aws.roleArn | _
		}
		if _identity.gcp != _|_ {
			serviceAccount: annotations: "iam.gke.io/gcp-service-account": *_identity.gcp.serviceAccount | _
		}
		if _identity.azureWorkload != _|_ {
			serviceAccount: annotations: "azure.workload.identity/client-id": *_identity.azureWorkload.clientId | _
			podLabels: "azure.workload.identity/use": *"true" | _
		}
		if parameter.resources != _|_ {resources: *parameter.resources | _}
		if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
		if parameter.imageFlavour != "distroless" {image: flavour: *parameter.imageFlavour | _}
		let Global = parameter.nodeSelector != _|_ || parameter.tolerations != _|_ || parameter.affinity != _|_ || parameter.imageRegistry != _|_ || parameter.imagePullSecrets != _|_
		if Global {
			global: {
				if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
				if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
				if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
				if parameter.imageRegistry != _|_ {
					repository: *"\(strings.TrimSuffix(parameter.imageRegistry, "/"))/external-secrets/external-secrets" | _
				}
				if parameter.imagePullSecrets != _|_ {
					imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _
				}
			}
		}
	}
}

if parameter.highAvailability if parameter.replicas < 2 {
	_refuseHA: "highAvailability needs replicas of 2 or more: a PodDisruptionBudget over one replica never lets a node drain": true & false
}
if len(_identities) > 1 {
	_refuseIdentity: "podIdentity takes one of aws, azureWorkload or gcp, and has \(strings.Join(_identities, " and "))": true & false
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}]
		policies: [for p in _install.policies {p}, {
			type: "topology"
			name: "deploy-external-secrets"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}]
	}
}
