package main

import "strings"

_chartRepo: parameter.chartRepository

// A chart in a chart repository is named by the repository and its own
// name; one in an OCI registry by its whole reference, with no repository
// beside it.
_ociCharts: strings.HasPrefix(_chartRepo, "oci://")
#chart: {
	#name:    string
	#version: string
	if _ociCharts {
		source: strings.TrimSuffix(_chartRepo, "/") + "/" + #name
	}
	if !_ociCharts {
		source:  #name
		repoURL: _chartRepo
	}
	version: #version
	if parameter.chartRepositorySecret != _|_ {
		auth: secretRef: name: parameter.chartRepositorySecret
	}
}

// KubeVela hands Helm a timeout only when the component names one, and
// Helm reads none as no limit for a hook and as no time at all for a wait.
_helmTimeout: "5m"

// The class the controller manager answers to. The definitions this addon
// ships put the same name on the resources they create, so it is fixed here
// rather than left to the chart, which derives it from the release.
_className: "vela-spire"

// Only the agent and the CSI driver need access to the node, so they get a
// namespace of their own and the server, with its signing keys, is kept out
// of the one namespace that has to allow privileged pods.
_oneNamespace: parameter.serverNamespace == parameter.namespace

#namespace: {
	#name:  string
	#level: string
	apiVersion: "v1"
	kind:       "Namespace"
	metadata: {
		name: #name
		labels: {
			"pod-security.kubernetes.io/enforce": #level
			"pod-security.kubernetes.io/audit":   #level
			"pod-security.kubernetes.io/warn":    #level
			...
		}
		...
	}
}

spireNamespace: {
	name: "spire-ns"
	type: "k8s-objects"
	properties: objects: [
		_stamped & #namespace & {#name: parameter.namespace, #level: "privileged"},
		if !_oneNamespace {
			_stamped & #namespace & {#name: parameter.serverNamespace, #level: "restricted"}
		},
	]
}

_crdsVersion:  "0.6.1"
_chartVersion: "0.31.1"

_values: {
	global: spire: {
		trustDomain: parameter.trustDomain
		clusterName: parameter.clusterName
		// The chart's layout of a namespace for the server and one for the
		// parts on the node, with the security contexts the restricted
		// level asks for. The addon creates the namespaces itself, and
		// leaves the chart's other recommendations as they are without it.
		recommendations: {
			enabled:           true
			namespaceLayout:   true
			namespacePSS:      false
			securityContexts:  *true | bool
			priorityClassName: *false | bool
			strictMode:        *false | bool
			prometheus:        *false | bool
		}
		// Written out as strings, so that an extra value cannot move the
		// chart's parts away from the namespaces the addon creates, and
		// away from the Tornjak policy and proxy that go with the server.
		namespaces: {
			system: name: "\(parameter.namespace)"
			server: name: "\(parameter.serverNamespace)"
		}
		if parameter.jwtIssuer != _|_ {
			jwtIssuer: parameter.jwtIssuer
		}
	}
	"spire-server": controllerManager: {
		className: _className
		identities: clusterSPIFFEIDs: default: {
			enabled: parameter.defaultIdentity
			// Always written out, so that an extra value cannot give the
			// default identity a format the parameter would have refused.
			if parameter.identityTemplate != _|_ {
				spiffeIDTemplate: "\(parameter.identityTemplate)"
			}
			if parameter.identityTemplate == _|_ {
				spiffeIDTemplate: "spiffe://{{ .TrustDomain }}/ns/{{ .PodMeta.Namespace }}/sa/{{ .PodSpec.ServiceAccountName }}"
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
	if parameter.tornjak.enabled {
		// The NetworkPolicy that guards the Tornjak backend finds the server's
		// pods by this name, so an extra value must not give them another.
		"spire-server": nameOverride: "server"
	}
	if !parameter.tornjak.enabled {
		// Tornjak comes with its NetworkPolicy or not at all: an extra value
		// cannot switch it on behind the parameter's back.
		"spire-server": tornjak: enabled: false
		"tornjak-frontend": enabled:      false
	}
	// values is refused a namespace for a part of the chart, in
	// validation.cue. A Secret named in valuesFrom cannot be read there, so
	// the setting is written here, empty, which the chart reads as unset:
	// what is written here overrides what a Secret gives.
	// Not beside one given in values, which validation.cue refuses with
	// its reason.
	for sub in _subcharts if _valuesGiven[sub].namespaceOverride == _|_ {
		"\(sub)": namespaceOverride: ""
	}
	if _valuesGiven["spire-agent"].server.namespaceOverride == _|_ {
		"spire-agent": server: namespaceOverride: ""
	}
	if parameter.values != _|_ {
		parameter.values
	}
}

// With one server replica a pod that could not start is all of SPIRE, and
// restarting the chart's pods at an upgrade is what brings it back. With
// several, an upgrade replaces them one at a time and a wrong setting stops
// only the first; restarting would stop them all at once.
_replicas:         *parameter.values["spire-server"].replicaCount | 1
// Not with the wait either: a wait that fails is tried again, and every try
// would restart the pods it is waiting for.
_restartOnUpgrade: *parameter.restartOnUpgrade | (_replicas == 1 && !parameter.waitForReady)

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
		chart: #chart & {#name: "spire-crds", #version: _crdsVersion}
		release: {
			name:      "spire-crds"
			namespace: parameter.serverNamespace
		}
		options: {
			createNamespace: false
			wait:            parameter.waitForReady
			timeout:         _helmTimeout
			if len(_postRender.crds) > 0 {
				postRender: _postRender.crds
			}
		}
	}
}

spire: {
	name: "spire"
	type: "helmchart"
	if parameter.tornjak.enabled {
		dependsOn: ["spire-crds", "tornjak-policy"]
	}
	if !parameter.tornjak.enabled {
		dependsOn: ["spire-crds"]
	}
	properties: {
		chart: #chart & {#name: "spire", #version: _chartVersion}
		release: {
			name:      "spire"
			namespace: parameter.serverNamespace
		}
		// Without the wait Helm returns once the API server has the
		// manifests, and the component counts as healthy whatever becomes of
		// the pods. It is a parameter because the wait has a cost: KubeVela
		// holds a corrected upgrade, and a disable, behind an install that
		// cannot become ready.
		options: {
			createNamespace: false
			wait:            parameter.waitForReady
			timeout:         _helmTimeout
			// Without this a server pod that could not start stays as it is
			// after its setting is corrected: a StatefulSet does not replace a
			// pod that never became ready, and the pod it holds back is also
			// the controller manager whose webhook every change to SPIRE's
			// resources has to pass.
			recreatePods: _restartOnUpgrade
			if len(_postRender.spire) > 0 {
				postRender: _postRender.spire
			}
		}
		if parameter.valuesFrom != _|_ {
			valuesFrom: parameter.valuesFrom
		}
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
		_stamped
		apiVersion: "spire.spiffe.io/v1alpha1"
		kind:       "ClusterFederatedTrustDomain"
		metadata: "name": name
		spec: {
			className:         _className
			trustDomain:       f.trustDomain
			bundleEndpointURL: f.bundleEndpointURL
			bundleEndpointProfile: {
				type: f.profile
				// validation.cue requires it with https_spiffe and refuses
				// it with https_web.
				if f.endpointSPIFFEID != _|_ {
					endpointSPIFFEID: f.endpointSPIFFEID
				}
			}
			if f.trustDomainBundle != _|_ {
				trustDomainBundle: f.trustDomainBundle
			}
		}
	}]
}
