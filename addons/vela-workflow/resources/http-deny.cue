package main

// The default HTTP deny list, as the vela-workflow chart installs it. The controller reads every ConfigMap in its
// namespace labelled config.oam.dev/type: vela-workflow-http-deny, on top of a built-in floor with the same entries.
// To deny more destinations, add your own labelled ConfigMap in vela-system; this one is reset when the addon is
// upgraded.
httpDeny: {
	name: "vela-workflow-http-deny"
	type: "k8s-objects"
	properties: objects: [{
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {
			name:      "vela-workflow-http-deny-default"
			namespace: const.namespace
			labels: {
				"config.oam.dev/catalog": "velacore-config"
				"config.oam.dev/type":    const.httpDenyTemplate
				"config.oam.dev/scope":   "system"
			}
		}
		data: {
			denyHosts: "metadata.google.internal"
			denyCIDRs: "169.254.0.0/16\nfe80::/10\nfd00:ec2::254\n100.100.100.200"
		}
	}]
}
