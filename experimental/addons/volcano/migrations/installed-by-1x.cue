import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

// What 1.0.0 applied that the chart takes over under the same names.
_objects: [
	for n in ["commands.bus.volcano.sh", "jobs.batch.volcano.sh", "numatopologies.nodeinfo.volcano.sh", "podgroups.scheduling.volcano.sh", "queues.scheduling.volcano.sh"] {
		{apiVersion: "apiextensions.k8s.io/v1", kind: "CustomResourceDefinition", name: n}
	},
	for n in ["volcano-admission", "volcano-controllers", "volcano-scheduler"] {
		{apiVersion: "rbac.authorization.k8s.io/v1", kind: "ClusterRole", name: n}
	},
	for n in ["volcano-admission-role", "volcano-controllers-role", "volcano-scheduler-role"] {
		{apiVersion: "rbac.authorization.k8s.io/v1", kind: "ClusterRoleBinding", name: n}
	},
	for n in ["volcano-admission", "volcano-controllers", "volcano-scheduler"] {
		{apiVersion: "v1", kind: "ServiceAccount", name: n, namespaced: true}
	},
	for n in ["volcano-admission", "volcano-controllers", "volcano-scheduler"] {
		{apiVersion: "apps/v1", kind: "Deployment", name: n, namespaced: true}
	},
	for n in ["volcano-admission-configmap", "volcano-scheduler-configmap"] {
		{apiVersion: "v1", kind: "ConfigMap", name: n, namespaced: true}
	},
	for n in ["volcano-admission-service", "volcano-scheduler-service"] {
		{apiVersion: "v1", kind: "Service", name: n, namespaced: true}
	},
]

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
_foreign: [for k, n in _label if n != "addon-volcano" {"\(k) is not the 1.0.0 addon's"}]
// A takeover already under way stamped these for the release, so a retry checks nothing.
_started: len([for k, m in _found if m.annotations != _|_ if m.annotations["meta.helm.sh/release-name"] != _|_ if m.annotations["meta.helm.sh/release-name"] == "volcano" {k}]) > 0

if len(_read) == len(_objects) if !_started {
	_problems: [for p in _missing {p}, for p in _foreign {p}]
	if len(_problems) > 0 {
		stop: builtin.#Fail & {$params: message: "volcano 1.0.0's install in \(context.namespace) isn't as the addon made it, so the chart can't take it over safely: \(strings.Join(_problems, "; ")). Re-enable 1.0.0 to put them back and upgrade again, or disable 1.0.0 and enable this version fresh"}
	}
}
