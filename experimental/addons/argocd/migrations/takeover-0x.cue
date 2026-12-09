import "vela/kube"

parameter: {}

// What 0.1.0 applied that the chart renders under the same name, less the two workloads recreate-0x deletes.
_objects: [
	{apiVersion: "apiextensions.k8s.io/v1", kind: "CustomResourceDefinition", name: "applications.argoproj.io"},
	{apiVersion: "apiextensions.k8s.io/v1", kind: "CustomResourceDefinition", name: "appprojects.argoproj.io"},
	{apiVersion: "rbac.authorization.k8s.io/v1", kind: "ClusterRole", name: "argocd-application-controller"},
	{apiVersion: "rbac.authorization.k8s.io/v1", kind: "ClusterRoleBinding", name: "argocd-application-controller"},
	for n in ["argocd-cm", "argocd-cmd-params-cm", "argocd-gpg-keys-cm", "argocd-rbac-cm", "argocd-ssh-known-hosts-cm", "argocd-tls-certs-cm"] {
		{apiVersion: "v1", kind: "ConfigMap", name: n, namespaced: true}
	},
	{apiVersion: "v1", kind: "Secret", name: "argocd-secret", namespaced: true},
	{apiVersion: "v1", kind: "ServiceAccount", name: "argocd-application-controller", namespaced: true},
	{apiVersion: "v1", kind: "Service", name: "argocd-redis", namespaced: true},
	{apiVersion: "v1", kind: "Service", name: "argocd-repo-server", namespaced: true},
	{apiVersion: "rbac.authorization.k8s.io/v1", kind: "Role", name: "argocd-application-controller", namespaced: true},
	{apiVersion: "rbac.authorization.k8s.io/v1", kind: "RoleBinding", name: "argocd-application-controller", namespaced: true},
	{apiVersion: "apps/v1", kind: "Deployment", name: "argocd-redis", namespaced: true},
]

_release: [if context.releaseName != _|_ {context.releaseName}, "argocd"][0]

stamp: {
	for o in _objects {
		"\(o.kind) \(o.name)": kube.#Patch & {$params: {
			value: {
				apiVersion: o.apiVersion
				kind:       o.kind
				metadata: {
					name: o.name
					if o.namespaced != _|_ {namespace: context.namespace}
				}
			}
			patch: metadata: {
				labels: "app.kubernetes.io/managed-by": "Helm"
				annotations: {
					"meta.helm.sh/release-name":      _release
					"meta.helm.sh/release-namespace": context.namespace
				}
			}
		}}
	}
}
