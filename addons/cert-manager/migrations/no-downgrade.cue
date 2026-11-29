import (
	"strconv"
	"strings"
	"vela/builtin"
)

parameter: {}

#V: {
	s:  string
	_p: strings.Split(strings.Split(strings.TrimPrefix(s, "v"), "-")[0], ".")
	n: [for x in _p {strconv.Atoi(x)}]
}
if context.from != "" {
	_f: (#V & {s: context.from}).n
	_t: (#V & {s: context.to}).n
	if _t[0] < _f[0] || (_t[0] == _f[0] && (_t[1] < _f[1] || (_t[1] == _f[1] && _t[2] < _f[2]))) {
		stop: builtin.#Fail & {$params: message: "cert-manager \(context.from) runs here and version is \(context.to): cert-manager can't be downgraded; set version to \(context.from) or later"}
	}
}
