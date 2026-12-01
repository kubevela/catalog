package main

import "encoding/json"

// The spiffe-id trait is generated here and not kept under definitions/,
// because a definition there cannot read the addon's parameters, and the
// trait has to hand out IDs in the format the platform chose.

// The trait's ID, as the CUE expression its template holds.
_traitID: string
if parameter.identityTemplate != _|_ {
	// The platform's format, as a string literal.
	_traitID: json.Marshal(parameter.identityTemplate)
}
if parameter.identityTemplate == _|_ {
	// The application and component are filled in when the trait renders.
	_traitID: #""spiffe://{{ .TrustDomain }}/ns/{{ .PodMeta.Namespace }}/app/\(context.appName)/component/\(context.name)""#
}

spiffeIDTrait: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "TraitDefinition"
	metadata: {
		name:      "spiffe-id"
		namespace: "vela-system"
		annotations: {
			"definition.oam.dev/description": "Give the component's pods a SPIFFE ID in the format the platform set, in place of the cluster-wide default, with optional lifetimes and federation. The ID itself is not a parameter."
			"definition.oam.dev/example-url": "https://raw.githubusercontent.com/kubevela/catalog/master/examples/spire/mtls.yaml"
		}
	}
	spec: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "daemonsets.apps", "jobs.batch", "cronjobs.batch"]
		podDisruptive: false
		status: {
			customStatus: #"""
				stats: *context.outputs["spiffe-id"].status.stats | {}
				selected: *stats.podsSelected | 0
				failures: *stats.entryFailures | 0
				renderFailures: *stats.podEntryRenderFailures | 0
				message: "\(selected) pods selected, \(failures) entry failures, \(renderFailures) render failures"
				"""#
			healthPolicy: #"""
				stats: *context.outputs["spiffe-id"].status.stats | {}
				isHealth: (*stats.entryFailures | 0) == 0 && (*stats.podEntryRenderFailures | 0) == 0
				"""#
		}
		schematic: cue: template: #"""
			outputs: "spiffe-id": {
				apiVersion: "spire.spiffe.io/v1alpha1"
				kind:       "ClusterSPIFFEID"
				// ClusterSPIFFEID is cluster-scoped, so its name carries the
				// namespace and application to stay unique. The parts are joined
				// with dots, which none of them can contain, so that two different
				// components can never render the same name.
				metadata: name: "\(context.namespace).\(context.appName).\(context.name)"
				spec: {
					// The class of the controller manager this addon installs.
					className: "vela-spire"
					// Not a parameter: whoever writes an Application must not be able
					// to take an identity from another namespace. The format is the
					// one the addon was enabled with, and the selectors below keep the
					// identity to the application's namespace. Within that namespace,
					// any pod carrying the component's labels gets it: those who may
					// deploy into a namespace share its identities.
					spiffeIDTemplate: \#(_traitID)
					podSelector: matchLabels: {
						"app.oam.dev/name":      context.appName
						"app.oam.dev/component": context.name
					}
					namespaceSelector: matchExpressions: [{
						key:      "kubernetes.io/metadata.name"
						operator: "In"
						values: [context.namespace]
					}]
					autoPopulateDNSNames: parameter.autoPopulateDNSNames
					if parameter.ttl != _|_ {
						ttl: parameter.ttl
					}
					if parameter.jwtTTL != _|_ {
						jwtTtl: parameter.jwtTTL
					}
					if parameter.federatesWith != _|_ {
						federatesWith: parameter.federatesWith
					}
					if parameter.workloadSelectors != _|_ {
						workloadSelectorTemplates: parameter.workloadSelectors
					}
				}
			}

			parameter: {
				// +usage=Add the DNS names of the Services that select the pod to the X.509 SVID. A server whose clients verify its hostname needs them.
				autoPopulateDNSNames: *false | bool
				// +usage=Longest lifetime of the X.509 SVID, such as 1h. Defaults to the SPIRE server's.
				ttl?: string
				// +usage=Longest lifetime of JWT SVIDs, such as 5m. Defaults to the SPIRE server's.
				jwtTTL?: string
				// +usage=Trust domains whose bundles the workload also receives, so that it can verify peers from them. Each has to be one the addon was enabled to federate with.
				federatesWith?: [...string]
				// +usage=Extra SPIRE selectors a workload must match, as Go templates, such as k8s:container-name:app. They narrow the identity to some of the pod's containers.
				workloadSelectors?: [...string]
			}
			"""#
	}
}
