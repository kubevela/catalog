"spiffe-id": {
	type: "trait"
	annotations: {
		"definition.oam.dev/example-url": "https://raw.githubusercontent.com/kubevela/catalog/master/examples/spire/mtls.yaml"
	}
	labels: {}
	description: "Give the component's pods a SPIFFE ID of their own, in place of the cluster-wide default, with optional DNS names, lifetimes and federation."
	attributes: {
		podDisruptive: false
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "daemonsets.apps", "jobs.batch", "cronjobs.batch"]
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
	}
}
template: {
	outputs: "spiffe-id": {
		apiVersion: "spire.spiffe.io/v1alpha1"
		kind:       "ClusterSPIFFEID"
		// ClusterSPIFFEID is cluster-scoped, so its name carries the
		// namespace and application to stay unique. The parts are joined
		// with dots, which none of them can contain, so that two different
		// components can never render the same name.
		metadata: name: "\(context.namespace).\(context.appName).\(context.name)"
		spec: {
			className: parameter.className
			if parameter.spiffeIDTemplate != _|_ {
				spiffeIDTemplate: parameter.spiffeIDTemplate
			}
			if parameter.spiffeIDTemplate == _|_ {
				spiffeIDTemplate: "spiffe://{{ .TrustDomain }}/ns/{{ .PodMeta.Namespace }}/app/\(context.appName)/component/\(context.name)"
			}
			podSelector: matchLabels: {
				"app.oam.dev/name":      context.appName
				"app.oam.dev/component": context.name
			}
			namespaceSelector: matchExpressions: [{
				key:      "kubernetes.io/metadata.name"
				operator: "In"
				if parameter.namespaces != _|_ {
					values: parameter.namespaces
				}
				if parameter.namespaces == _|_ {
					values: [context.namespace]
				}
			}]
			if parameter.dnsNames != _|_ {
				dnsNameTemplates: parameter.dnsNames
			}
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
		// +usage=Template of the SPIFFE ID. Go template syntax, with .TrustDomain, .ClusterName, .ClusterDomain, .PodMeta, .PodSpec, .NodeMeta and .NodeSpec. Defaults to spiffe://<trustDomain>/ns/<namespace>/app/<application>/component/<component>.
		spiffeIDTemplate?: string
		// +usage=DNS names added to the X.509 SVID, as Go templates with the same variables. A server whose clients verify its hostname needs its service names here. The first is also the certificate's common name.
		dnsNames?: [...string]
		// +usage=Add the DNS names of the Services that select the pod to the X.509 SVID.
		autoPopulateDNSNames: *false | bool
		// +usage=Longest lifetime of the X.509 SVID, such as 1h. Defaults to the SPIRE server's.
		ttl?: string
		// +usage=Longest lifetime of JWT SVIDs, such as 5m. Defaults to the SPIRE server's.
		jwtTTL?: string
		// +usage=Trust domains whose bundles the workload also receives, so that it can verify peers from them. Each needs a spire-federation component, or the equivalent ClusterFederatedTrustDomain.
		federatesWith?: [...string]
		// +usage=Extra SPIRE selectors a workload must match, as Go templates, such as k8s:container-name:app. They narrow the identity to some of the pod's containers.
		workloadSelectors?: [...string]
		// +usage=Namespaces the component's pods run in. Defaults to the application's; name them when a topology policy deploys the component to another.
		namespaces?: [...string]
		// +usage=Class of the SPIRE controller manager that handles the identity. The default is the one this addon installs.
		className: *"vela-spire" | string
	}
}
