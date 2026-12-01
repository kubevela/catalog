package main

_chartRepo: "https://spiffe.github.io/helm-charts-hardened/"

// The class the controller manager answers to. The definitions this addon
// ships put the same name on the resources they create, so it is fixed here
// rather than left to the chart, which derives it from the release.
_className: "vela-spire"

spireNamespace: {
	name: "spire-ns"
	type: "k8s-objects"
	properties: objects: [{
		apiVersion: "v1"
		kind:       "Namespace"
		metadata: {
			name: parameter.namespace
			labels: {
				"pod-security.kubernetes.io/enforce": "privileged"
				"pod-security.kubernetes.io/audit":   "privileged"
				"pod-security.kubernetes.io/warn":    "privileged"
			}
		}
	}]
}

_crdsVersion:  "0.6.1"
_chartVersion: "0.31.1"

_values: {
	global: spire: {
		trustDomain: parameter.trustDomain
		clusterName: parameter.clusterName
		if parameter.jwtIssuer != _|_ {
			jwtIssuer: parameter.jwtIssuer
		}
	}
	"spire-server": controllerManager: {
		className: _className
		identities: clusterSPIFFEIDs: default: {
			enabled: parameter.defaultIdentity
			if parameter.identityTemplate != _|_ {
				spiffeIDTemplate: parameter.identityTemplate
			}
		}
	}
	"spiffe-oidc-discovery-provider": enabled: parameter.oidcDiscoveryProvider
	if parameter.tornjak.enabled {
		"spire-server": tornjak: enabled: true
		"tornjak-frontend": {
			enabled: true
			// Behind the sign-in proxy the backend is on the frontend's host.
			if parameter.tornjak.auth != _|_ {
				apiServerURL: "https://\(parameter.tornjak.auth.host)"
			}
			if parameter.tornjak.auth == _|_ {
				apiServerURL: parameter.tornjak.apiServerURL
			}
		}
	}
	if _tornjakAuth {
		// The NetworkPolicy that guards the Tornjak backend finds the server's
		// pods by this name, so an extra value must not give them another.
		"spire-server": nameOverride: "server"
	}
	if parameter.values != _|_ {
		parameter.values
	}
}

// The charts are installed by KubeVela's helmchart component, so the addon
// needs nothing but KubeVela itself.
spireCRDs: {
	name: "spire-crds"
	type: "helmchart"
	// The namespace component exists only when the addon creates the namespace.
	if parameter.createNamespace {
		dependsOn: ["spire-ns"]
	}
	properties: {
		chart: {
			source:  "spire-crds"
			repoURL: _chartRepo
			version: _crdsVersion
		}
		release: {
			name:      "spire-crds"
			namespace: parameter.namespace
		}
		options: createNamespace: false
	}
}

spire: {
	name: "spire"
	type: "helmchart"
	if _tornjakAuth {
		dependsOn: ["spire-crds", "tornjak-policy"]
	}
	if !_tornjakAuth {
		dependsOn: ["spire-crds"]
	}
	properties: {
		chart: {
			source:  "spire"
			repoURL: _chartRepo
			version: _chartVersion
		}
		release: {
			name:      "spire"
			namespace: parameter.namespace
		}
		options: createNamespace: false
		values: _values
	}
}

_federates: len(parameter.federation) > 0

// Federation is set when the addon is enabled, not by applications: a trust
// domain added here is trusted by the whole SPIRE server.
spireFederation: {
	name: "spire-federation"
	type: "k8s-objects"
	// The controller manager validates these, so it has to be running.
	dependsOn: ["spire"]
	properties: objects: [for name, f in parameter.federation {
		apiVersion: "spire.spiffe.io/v1alpha1"
		kind:       "ClusterFederatedTrustDomain"
		metadata: "name": name
		spec: {
			className:         _className
			trustDomain:       f.trustDomain
			bundleEndpointURL: f.bundleEndpointURL
			bundleEndpointProfile: {
				type: f.profile
				// Required with https_spiffe: referring to it unguarded makes
				// the render fail when it is missing.
				if f.profile == "https_spiffe" {
					endpointSPIFFEID: f.endpointSPIFFEID
				}
				if f.profile != "https_spiffe" && f.endpointSPIFFEID != _|_ {
					endpointSPIFFEID: f.endpointSPIFFEID
				}
			}
			if f.trustDomainBundle != _|_ {
				trustDomainBundle: f.trustDomainBundle
			}
		}
	}]
}
