import (
	"vela/builtin"
	"vela/kube"
)

parameter: {}

// 1.0.0's HelmRelease, as the fluxcd addon served it: v2beta1 on fluxcd 3.x and earlier, v2 from 4.0.
_beta: kube.#Read & {$params: value: {apiVersion: "helm.toolkit.fluxcd.io/v2beta1", kind: "HelmRelease", metadata: {name: "dapr", namespace: "vela-system"}}}
// $returns is filled only once a read has run; before then, a missing err means nothing.
_betaFound: [if _beta.$returns != _|_ if _beta.$returns.err == _|_ {true}, false][0]
then: {
	if _beta.$returns != _|_ if _beta.$returns.err != _|_ {
		ga: kube.#Read & {$params: value: {apiVersion: "helm.toolkit.fluxcd.io/v2", kind: "HelmRelease", metadata: {name: "dapr", namespace: "vela-system"}}}
	}
}
_gaFound: [if then.ga != _|_ if then.ga.$returns != _|_ if then.ga.$returns.err == _|_ {true}, false][0]
if _betaFound || _gaFound {
	stop: builtin.#Fail & {$params: message: "the dapr 1.0.0 addon's HelmRelease vela-system/dapr still runs Dapr 1.6, which holds the cluster-wide objects this version's chart installs, and Dapr upgrades only one minor at a time. Reinstall instead: disable the addon (vela addon disable dapr), which uninstalls Dapr 1.6 and keeps its CRDs and your Components, then enable this version. Apps get the new sidecar as their pods restart"}
}
