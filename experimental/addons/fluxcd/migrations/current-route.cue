import (
	"regexp"
	"vela/kube"
)

parameter: {}

_release: [if context.releaseName != _|_ {context.releaseName}, "fluxcd"][0]

// The helmchart component records the chart it installed in <release>-helm-release, which no migration changes.
_record: kube.#Read & {$params: value: {apiVersion: "v1", kind: "ConfigMap", metadata: {name: "\(_release)-helm-release", namespace: context.namespace}}}
// $returns is filled only once the read has run; before then, a missing err means nothing.
_data: [if _record.$returns != _|_ if _record.$returns.err == _|_ if _record.$returns.value.data != _|_ {_record.$returns.value.data}, {}][0]
_chart: [if _data.chartVersion != _|_ {_data.chartVersion}, ""][0]

// The version as given, which may be a range such as ^2: its first version, padded to major.minor.patch. The
// entries read its major alone.
version: [
	if _chart =~ "[0-9]" {
		let M = regexp.FindSubmatch("^[^0-9]*([0-9]+)(?:\\.([0-9]+))?(?:\\.([0-9]+))?", _chart)
		"\(M[1]).\([if M[2] != "" {M[2]}, "0"][0]).\([if M[3] != "" {M[3]}, "0"][0])"
	},
	"",
][0]
