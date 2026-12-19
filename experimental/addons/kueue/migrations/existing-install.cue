import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

// Every Deployment in any namespace: Kueue's manifests and chart both label the controller control-plane:
// controller-manager, which other controllers share, so its image tells.
_deployments: kube.#List & {$params: {
	resource: {apiVersion: "apps/v1", kind: "Deployment"}
	filter: matchingLabels: "control-plane": "controller-manager"
}}

if _deployments.$returns != _|_ {
	let R = _deployments.$returns
	let Items = [if R.err == _|_ if R.values != _|_ if R.values.items != _|_ {R.values.items}, []][0]
	let Foreign = [for d in Items
		let Images = [for c in *d.spec.template.spec.containers | [] if c.image != _|_ {c.image}]
		let IsKueue = len([for i in Images if i =~ "/kueue/kueue[:@]" {i}]) > 0 || d.metadata.name == "kueue-controller-manager"
		let A = [if d.metadata.annotations != _|_ {d.metadata.annotations}, {}][0]
		let L = [if d.metadata.labels != _|_ {d.metadata.labels}, {}][0]
		let Ours = [if L["app.oam.dev/name"] != _|_ {L["app.oam.dev/name"] == "addon-kueue"}, false][0]
		let Release = [if A["meta.helm.sh/release-name"] != _|_ {A["meta.helm.sh/release-name"]}, ""][0]
		if IsKueue
		if !Ours
		if d.metadata.namespace != context.namespace || Release != context.release {
			"Deployment \(d.metadata.namespace)/\(d.metadata.name)\([if Release != "" {" (Helm release \(Release))"}, " (no Helm release)"][0])"
		}]
	if R.err != _|_ {
		readFailed: builtin.#Fail & {$params: message: "can't list the Deployments here: \(R.err)"}
	}
	if R.err == _|_ if len(Foreign) > 0 {
		foreign: builtin.#Fail & {$params: message: "this cluster already runs a Kueue controller that the kueue addon can't take over: \(strings.Join(Foreign, ", ")). Nothing was changed. Enable the addon with chartInstall=false to use it with the crate's definitions, or remove it first"}
	}
}
