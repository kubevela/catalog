import (
	"list"
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

// Trigger settings KEDA removed between 2.8 and 2.21, by scaler ("*" for every scaler), with what replaces each.
_removed: {
	"*": metricName:                            "removed in 2.12, KEDA names the metric itself"
	cpu: type:                                  "removed in 2.18: write metricType on the trigger"
	memory: type:                               "removed in 2.18: write metricType on the trigger"
	prometheus: cortexOrgID:                    "removed in 2.15: send the X-Scope-OrgID header with customHeaders"
	external: tlsCertFile:                      "removed in 2.17: give the certificate through a TriggerAuthentication"
	pulsar: msgBacklog:                         "removed in 2.16: use msgBacklogThreshold"
	ibmmq: tls:                                 "removed in 2.20: use unsafeSsl"
	"gcp-pubsub": subscriptionSize:             "removed in 2.20: use mode and value"
	"huawei-cloudeye": minMetricValue:          "removed in 2.20: use activationTargetMetricValue"
	influxdb: authToken:                        "removed from metadata in 2.20: read it from a TriggerAuthentication"
	"azure-data-explorer": clientSecretFromEnv: "removed in 2.20: read the secret from a TriggerAuthentication"
	temporal: {
		buildId:           "removed in 2.21: use workerDeploymentName and workerDeploymentBuildId"
		selectAllActive:   "removed in 2.21: use workerDeploymentName and workerDeploymentBuildId"
		selectUnversioned: "removed in 2.21: remove it for unversioned workers"
	}
}
// Scalers KEDA removed altogether.
_removedScalers: stan: "NATS Streaming, removed in 2.19: move to nats-jetstream"
// Pod identity providers KEDA removed.
_removedProviders: {
	azure:      "AAD Pod Identity, removed in 2.15: use azure-workload"
	"aws-kiam": "KIAM, removed in 2.15: use aws"
}

_kinds: ["ScaledObject", "ScaledJob", "TriggerAuthentication", "ClusterTriggerAuthentication"]
lists: {
	for k in _kinds {
		(k): kube.#List & {$params: resource: {apiVersion: "keda.sh/v1alpha1", kind: k}}
	}
}
// $returns is filled only once a list has run; a kind KEDA doesn't serve lists as an error, so nothing of it.
_done: len([for k in _kinds if lists[k].$returns != _|_ {k}]) == len(_kinds)
_items: {
	for k in _kinds {
		(k): [if lists[k].$returns != _|_ if lists[k].$returns.err == _|_ for o in *lists[k].$returns.values.items | [] {o}]
	}
}
#Name: {
	o: {...}
	out: [if o.metadata.namespace != _|_ {"\(o.metadata.namespace)/\(o.metadata.name)"}, o.metadata.name][0]
}

_found: [
	for k in ["ScaledObject", "ScaledJob"] for o in _items[k] for i, t in *o.spec.triggers | [] {
		let W = "\(k) \((#Name & {"o": o}).out) trigger \([if t.name != _|_ {t.name}, "\(i)"][0]) (\(t.type))"
		let M = *t.metadata | {}
		[
			if _removedScalers[t.type] != _|_ {"\(W): \(_removedScalers[t.type])"},
			for key, why in _removed["*"] if M[key] != _|_ {"\(W): \(key), \(why)"},
			if _removed[t.type] != _|_ for key, why in _removed[t.type] if M[key] != _|_ {"\(W): \(key), \(why)"},
		]
	},
	for k in ["TriggerAuthentication", "ClusterTriggerAuthentication"] for o in _items[k]
	if o.spec.podIdentity.provider != _|_ if _removedProviders[o.spec.podIdentity.provider] != _|_ {
		["\(k) \((#Name & {"o": o}).out): podIdentity provider \(o.spec.podIdentity.provider), \(_removedProviders[o.spec.podIdentity.provider])"]
	},
]
_problems: list.FlattenN(_found, 1)

if _done if len(_problems) > 0 {
	stop: builtin.#Fail & {$params: message: "KEDA no longer reads settings these objects carry, so they would stop scaling after the upgrade: \(strings.Join(_problems, "; ")). Change each where it is written (for keda-auto-scaler, in the Application's trait), and the upgrade carries on"}
}
