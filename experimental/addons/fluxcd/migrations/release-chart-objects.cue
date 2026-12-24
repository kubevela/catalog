import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

// The objects the flux2 chart installs, by name; the FluxInstance installs most of them under the same names.
_objects: [
	for n in ["helm-controller", "image-automation-controller", "image-reflector-controller", "kustomize-controller", "notification-controller", "source-controller", "source-watcher"] {
		{apiVersion: "apps/v1", kind: "Deployment", name: n, namespaced: true}
	},
	for n in ["helm-controller", "image-automation-controller", "image-reflector-controller", "kustomize-controller", "notification-controller", "source-controller", "source-watcher-controller"] {
		{apiVersion: "v1", kind: "ServiceAccount", name: n, namespaced: true}
	},
	for n in ["notification-controller", "source-controller", "source-watcher", "webhook-receiver"] {
		{apiVersion: "v1", kind: "Service", name: n, namespaced: true}
	},
	for n in ["allow-egress", "allow-scraping", "allow-webhooks"] {
		{apiVersion: "networking.k8s.io/v1", kind: "NetworkPolicy", name: n, namespaced: true}
	},
	for n in ["crd-controller", "flux-edit", "flux-view"] {
		{apiVersion: "rbac.authorization.k8s.io/v1", kind: "ClusterRole", name: n, namespaced: false}
	},
	for n in ["cluster-reconciler", "crd-controller"] {
		{apiVersion: "rbac.authorization.k8s.io/v1", kind: "ClusterRoleBinding", name: n, namespaced: false}
	},
	for n in [
		"alerts.notification.toolkit.fluxcd.io",
		"artifactgenerators.source.extensions.fluxcd.io",
		for n in ["buckets", "externalartifacts", "gitrepositories", "helmcharts"] {"\(n).source.toolkit.fluxcd.io"},
		"helmreleases.helm.toolkit.fluxcd.io",
		"helmrepositories.source.toolkit.fluxcd.io",
		for n in ["imagepolicies", "imagerepositories", "imageupdateautomations"] {"\(n).image.toolkit.fluxcd.io"},
		"kustomizations.kustomize.toolkit.fluxcd.io",
		"ocirepositories.source.toolkit.fluxcd.io",
		for n in ["providers", "receivers"] {"\(n).notification.toolkit.fluxcd.io"},
	] {
		{apiVersion: "apiextensions.k8s.io/v1", kind: "CustomResourceDefinition", name: n, namespaced: false}
	},
]

_reads: {
	for o in _objects {
		"\(o.kind) \(o.name)": kube.#Read & {$params: value: {
			apiVersion: o.apiVersion
			kind:       o.kind
			metadata: {
				name: o.name
				if o.namespaced {namespace: context.namespace}
			}
		}}
	}
}

_instance: kube.#Read & {$params: value: {apiVersion: "fluxcd.controlplane.io/v1", kind: "FluxInstance", metadata: {name: "flux", namespace: context.namespace}}}
// What the FluxInstance applied, as <namespace>_<name>_<group>_<kind>.
_inventory: {
	if _instance.$returns != _|_ if _instance.$returns.err == _|_ if _instance.$returns.value.status != _|_ if _instance.$returns.value.status.inventory != _|_ if _instance.$returns.value.status.inventory.entries != _|_ {
		for e in _instance.$returns.value.status.inventory.entries {(e.id): true}
	}
}
_id: {
	for o in _objects {
		let G = [if strings.Contains(o.apiVersion, "/") {strings.Split(o.apiVersion, "/")[0]}, ""][0]
		"\(o.kind) \(o.name)": "\([if o.namespaced {context.namespace}, ""][0])_\(o.name)_\(G)_\(o.kind)"
	}
}

// Read before anything changes: an inventory without the source controller is one the operator hasn't written yet.
if _instance.$returns != _|_ {
	if _inventory["\(context.namespace)_source-controller_apps_Deployment"] == _|_ {
		wait: builtin.#ConditionalWait & {$params: {continue: false, message: "waiting for FluxInstance flux in \(context.namespace) to list the source controller in its inventory, which says what it took over"}}
	}
	if _inventory["\(context.namespace)_source-controller_apps_Deployment"] != _|_ {
		release: {
			for o in _objects {
				let K = "\(o.kind) \(o.name)"
				let R = _reads[K]
				// The providers default an unset namespace to default, which no cluster-scoped kind has.
				let Target = {
					apiVersion: o.apiVersion
					kind:       o.kind
					metadata: {name: o.name, namespace: [if o.namespaced {context.namespace}, ""][0]}
				}
				if R.$returns != _|_ if R.$returns.err == _|_ {
					let A = [if R.$returns.value.metadata.annotations != _|_ {R.$returns.value.metadata.annotations}, {}][0]
					if (A["addons.oam.dev/kept-for"] & "flux-operator") != _|_ {
						if _inventory[_id[K]] != _|_ {
							(K): kube.#Patch & {$params: {
								value: Target
								patch: metadata: {
									// +patchStrategy=retainKeys
									annotations: {for k, v in A if k != "helm.sh/resource-policy" && k != "addons.oam.dev/kept-for" {(k): v}}
								}
							}}
						}
						if _inventory[_id[K]] == _|_ {
							(K): kube.#Delete & {$params: value: Target}
						}
					}
				}
			}
		}
	}
}
