"spire-federation": {
	type: "component"
	annotations: {
		"definition.oam.dev/example-url": "https://raw.githubusercontent.com/kubevela/catalog/master/examples/spire/federation.yaml"
	}
	labels: {}
	description: "Federate SPIRE with another trust domain: the server fetches that domain's bundle and keeps it current, for workloads whose spiffe-id trait lists the domain in federatesWith."
	attributes: {
		// Not the kind itself: KubeVela refuses a definition whose kind the
		// cluster does not have, and the chart installs this one's CRD only
		// after the definitions are applied.
		workload: type: "autodetects.core.oam.dev"
	}
}
template: {
	output: {
		apiVersion: "spire.spiffe.io/v1alpha1"
		kind:       "ClusterFederatedTrustDomain"
		// Cluster-scoped: named as spiffe-id names its ClusterSPIFFEID, so
		// that applications with a component of the same name do not share it.
		metadata: name: "\(context.namespace).\(context.appName).\(context.name)"
		spec: {
			className:         parameter.className
			trustDomain:       parameter.trustDomain
			bundleEndpointURL: parameter.bundleEndpointURL
			bundleEndpointProfile: {
				type: parameter.profile
				// Required with https_spiffe: referring to it unguarded makes
				// the render fail when it is missing.
				if parameter.profile == "https_spiffe" {
					endpointSPIFFEID: parameter.endpointSPIFFEID
				}
				if parameter.profile != "https_spiffe" && parameter.endpointSPIFFEID != _|_ {
					endpointSPIFFEID: parameter.endpointSPIFFEID
				}
			}
			if parameter.trustDomainBundle != _|_ {
				trustDomainBundle: parameter.trustDomainBundle
			}
		}
	}

	parameter: {
		// +usage=The trust domain to federate with, such as partner.example.
		trustDomain: string
		// +usage=HTTPS URL of that trust domain's bundle endpoint.
		bundleEndpointURL: string & =~"^https://"
		// +usage=How the endpoint is authenticated: https_spiffe by its SVID, https_web by a certificate from a public CA.
		profile: *"https_spiffe" | "https_web"
		// +usage=SPIFFE ID the endpoint presents. Required with https_spiffe, usually spiffe://<trustDomain>/spire/server.
		endpointSPIFFEID?: string
		// +usage=That trust domain's bundle, as SPIFFE bundle JSON, to verify the endpoint the first time. Needed with https_spiffe unless the bundle is loaded another way.
		trustDomainBundle?: string
		// +usage=Class of the SPIRE controller manager that handles the federation. The default is the one this addon installs.
		className: *"vela-spire" | string
	}
}
