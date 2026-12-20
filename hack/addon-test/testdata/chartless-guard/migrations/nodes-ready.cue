import (
	"vela/builtin"
	"vela/kube"
)

parameter: {}

_nodes: kube.#List & {$params: resource: {apiVersion: "v1", kind: "Node"}}

if _nodes.$returns != _|_ {
	let Items = [if _nodes.$returns.values != _|_ if _nodes.$returns.values.items != _|_ {_nodes.$returns.values.items}, []][0]
	let Ready = [for n in Items if n.metadata.labels != _|_ if n.metadata.labels["gadgets.example.com/ready"] != _|_ {n}]
	if len(Ready) == 0 {
		none: builtin.#Fail & {$params: message: "no node runs gadgets yet"}
	}
}
