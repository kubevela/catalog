import "vela/kube"

parameter: {}

// Each fails closed; the pod ones would refuse every new pod once the admission server stops serving their paths.
_webhooks: [
	for n in ["jobs", "podgroups", "pods", "queues"] {
		{kind: "MutatingWebhookConfiguration", name: "volcano-admission-service-\(n)-mutate"}
	},
	for n in ["jobs", "pods", "queues"] {
		{kind: "ValidatingWebhookConfiguration", name: "volcano-admission-service-\(n)-validate"}
	},
]

_reads: {
	for w in _webhooks {
		(w.name): kube.#Read & {$params: value: {apiVersion: "admissionregistration.k8s.io/v1", kind: w.kind, metadata: name: w.name}}
	}
}

// Only while they are still 1.0.0's: a retry after the chart made its own deletes nothing.
delete: {
	for w in _webhooks {
		let R = _reads[w.name]
		if R.$returns != _|_ if R.$returns.err == _|_ if R.$returns.value.metadata.labels != _|_ {
			let L = R.$returns.value.metadata.labels
			if L["app.oam.dev/name"] != _|_ if L["app.oam.dev/name"] == "addon-volcano" {
				(w.name): kube.#Delete & {$params: value: {apiVersion: "admissionregistration.k8s.io/v1", kind: w.kind, metadata: name: w.name}}
			}
		}
	}
}
