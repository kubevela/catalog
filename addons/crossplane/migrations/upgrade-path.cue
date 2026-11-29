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
	_problem: [
		if _t[0] < _f[0] || (_t[0] == _f[0] && (_t[1] < _f[1] || (_t[1] == _f[1] && _t[2] < _f[2]))) {
			"Crossplane can't be downgraded; set version to \(context.from) or later"
		},
		if _t[0] == _f[0] && _t[1] > _f[1]+1 {
			"Crossplane upgrades one minor version at a time; set version to \(_f[0]).\(_f[1]+1) first"
		},
		if _t[0] > _f[0] if !(_f[0] == 1 && _f[1] == 20 && _t[0] == 2) {
			"Crossplane 2 upgrades in place only from 1.20; upgrade to 1.20 first"
		},
	]
	if len(_problem) > 0 {
		stop: builtin.#Fail & {$params: message: "Crossplane \(context.from) runs here and version is \(context.to): \(_problem[0])"}
	}
}
