import "vela/kube"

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
_hr: [if _betaFound {_beta.$returns.value}, if _gaFound {then.ga.$returns.value}, {}][0]
version: [if _betaFound || _gaFound {_hr.spec.chart.spec.version}, ""][0]
