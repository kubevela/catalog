import (
	"vela/builtin"
	"vela/kube"
)

parameter: {}

let NS = context.namespace

_reads: {
	controller: kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: "Deployment", metadata: {name: "kueue-controller-manager", namespace: NS}}}
	visibility: kube.#Read & {$params: value: {apiVersion: "apiregistration.k8s.io/v1", kind: "APIService", metadata: name: "v1beta2.visibility.kueue.x-k8s.io"}}
	webhook: kube.#Read & {$params: value: {apiVersion: "v1", kind: "Endpoints", metadata: {name: "kueue-webhook-service", namespace: NS}}}
	for i, n in context.crds {
		"crd-\(i)": kube.#Read & {$params: value: {apiVersion: "apiextensions.k8s.io/v1", kind: "CustomResourceDefinition", metadata: name: n}}
	}
}

#True: {
	r: _
	type: string
	out: r.err == _|_ && len([for c in *r.value.status.conditions | [] if c.type == type && c.status == "True" {c}]) > 0
}

// Every read has run.
if len([for _, r in _reads if r.$returns != _|_ {r}]) == 3+len(context.crds) {
	let C = _reads.controller.$returns
	let V = _reads.visibility.$returns
	let W = _reads.webhook.$returns
	let Ready = [if W.err == _|_ for s in *W.value.subsets | [] for a in *s.addresses | [] {a}]
	let Crds = [for i, n in context.crds if !(#True & {r: _reads["crd-\(i)"].$returns, type: "Established"}).out {n}]
	let Why = [
		if C.err != _|_ {"the controller Deployment \(NS)/kueue-controller-manager isn't there yet: \(C.err)"},
		if !(#True & {r: C, type: "Available"}).out {"the controller isn't available yet: kubectl -n \(NS) describe deployment kueue-controller-manager"},
		if len(Crds) > 0 {"CRD \(Crds[0]) isn't established yet"},
		if !(#True & {r: V, type: "Available"}).out {"the visibility API v1beta2.visibility.kueue.x-k8s.io isn't available yet: kubectl get apiservice v1beta2.visibility.kueue.x-k8s.io"},
		if len(Ready) == 0 {"the webhook Service \(NS)/kueue-webhook-service has no ready endpoint yet, so Kueue's webhooks refuse new workloads"},
	]
	if len(Why) > 0 {
		notReady: builtin.#Fail & {$params: message: "Kueue isn't ready: \(Why[0]); waiting for it"}
	}
}
