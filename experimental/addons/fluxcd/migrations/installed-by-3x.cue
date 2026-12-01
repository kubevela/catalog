import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

// What every 3.x install applied, onlyHelmComponents or not, less the controllers stop-3x deletes.
_objects: [
	for n in ["buckets", "gitrepositories", "helmcharts", "helmrepositories", "ocirepositories"] {
		{apiVersion: "apiextensions.k8s.io/v1", kind: "CustomResourceDefinition", name: "\(n).source.toolkit.fluxcd.io"}
	},
	{apiVersion: "apiextensions.k8s.io/v1", kind: "CustomResourceDefinition", name: "helmreleases.helm.toolkit.fluxcd.io"},
	{apiVersion: "rbac.authorization.k8s.io/v1", kind: "ClusterRoleBinding", name: "cluster-reconciler"},
	{apiVersion: "v1", kind: "Namespace", name: context.namespace},
]

_release: [if context.releaseName != _|_ {context.releaseName}, "fluxcd"][0]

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
_foreign: [for k, n in _label if n != "addon-fluxcd" {"\(k) is not the 3.x addon's"}]
// A takeover already under way stamped these for the release, so a retry checks nothing.
_started: len([for k, m in _found if m.annotations != _|_ if m.annotations["meta.helm.sh/release-name"] != _|_ if m.annotations["meta.helm.sh/release-name"] == _release {k}]) > 0

if len(_read) == len(_objects) if !_started {
	_problems: [for p in _missing {p}, for p in _foreign {p}]
	if len(_problems) > 0 {
		stop: builtin.#Fail & {$params: message: "fluxcd 3.x's install in \(context.namespace) isn't as the addon made it, so the chart can't take it over safely: \(strings.Join(_problems, "; ")). Re-enable 3.x to put them back and upgrade again, or disable 3.x and enable this version fresh"}
	}
}
