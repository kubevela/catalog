import (
	"vela/builtin"
	"vela/kube"
)

parameter: {}

_read: kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: "Deployment", metadata: {name: context.operator, namespace: context.namespace}}}

if _read.$returns != _|_ if _read.$returns.err == _|_ {
	let L = [if _read.$returns.value.metadata.labels != _|_ {_read.$returns.value.metadata.labels}, {}][0]
	if L["app.oam.dev/name"] == _|_ {
		foreign: builtin.#Fail & {$params: message: "\(context.namespace)/\(context.operator) runs, and this addon didn't install it"}
	}
}
