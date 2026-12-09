import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

// What 0.1.0 applied that the chart takes over, and the two workloads the takeover recreates.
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
	{apiVersion: "apps/v1", kind: "Deployment", name: "argocd-repo-server", namespaced: true},
	{apiVersion: "apps/v1", kind: "StatefulSet", name: "argocd-application-controller", namespaced: true},
]

_release: [if context.releaseName != _|_ {context.releaseName}, "argocd"][0]

_reads: {
	for o in _objects {
		"\(o.kind) \(o.name)": kube.#Read & {$params: value: {
			apiVersion: o.apiVersion
			kind:       o.kind
			metadata: {
				name: o.name
				if o.namespaced != _|_ {namespace: context.namespace}
			}
		}}
	}
}

// $returns is filled only once a read has run; before then, a missing err means nothing.
_read: [for k, r in _reads if r.$returns != _|_ {k}]
_found: {for k, r in _reads if r.$returns != _|_ if r.$returns.err == _|_ {(k): r.$returns.value.metadata}}
_missing: [for k, r in _reads if r.$returns != _|_ if r.$returns.err != _|_ {"\(k) is missing"}]
_label: {
	for k, m in _found {
		(k): [if m.labels != _|_ if m.labels["app.oam.dev/name"] != _|_ {m.labels["app.oam.dev/name"]}, ""][0]
	}
}
_foreign: [for k, n in _label if n != "addon-argocd" {"\(k) is not the 0.1.0 addon's"}]
// A takeover already under way stamped these for the release and recreates two of them, so a retry checks nothing.
_started: len([for k, m in _found if m.annotations != _|_ if m.annotations["meta.helm.sh/release-name"] != _|_ if m.annotations["meta.helm.sh/release-name"] == _release {k}]) > 0

if len(_read) == len(_objects) if !_started {
	_problems: [for p in _missing {p}, for p in _foreign {p}]
	if len(_problems) > 0 {
		stop: builtin.#Fail & {$params: message: "argocd 0.1.0's install in \(context.namespace) isn't as the addon made it, so the chart can't take it over safely: \(strings.Join(_problems, "; ")). Re-enable 0.1.0 to put them back and upgrade again, or disable 0.1.0 and enable this version fresh"}
	}
}
