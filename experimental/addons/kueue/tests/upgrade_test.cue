import "vela/test"

// Upgrade moves. vela addon upgrade applies metadata.cue's rules before any render (a skipped minor, a patch back);
// the template refuses the one move that breaks the cluster, 0.21 back to 0.20, on any upgrade or parameter change.

"a patch upgrade within 0.21 is allowed": test.#AddonRender & {
	addon: ".."
	previousVersion: "1.0.0"
	previousParameters: version: "0.21.1"
	expect: components: kueue: properties: chart: version: "0.21.2"
}

"0.20 to 0.21 is allowed, one minor": test.#AddonRender & {
	addon: ".."
	previousVersion: "1.0.0"
	previousParameters: version: "0.20.11"
	expect: components: kueue: properties: chart: version: "0.21.2"
}

"going back a minor is refused": test.#AddonRender & {
	addon: ".."
	previousVersion: "1.0.0"
	previousParameters: version: "0.21.2"
	parameter: version: "0.20.11"
	expect: error: =~"version can't go back from Kueue 0.21 to 0.20: 0.21's visibility APIService sets a caBundle that 0.20's can't take"
}

"a parameter change on 0.20 stays on 0.20": test.#AddonRender & {
	addon: ".."
	previousVersion: "1.0.0"
	previousParameters: version: "0.20.11"
	parameter: {version: "0.20.11", replicas: 2}
	expect: components: kueue: properties: chart: version: "0.20.11"
}
