// What installs when. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
}

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later (OCI sources, server-side apply).
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
]

// Kueue asks for the .0 notes of every minor crossed (removed CRD versions and feature gates hide in a skip), and a
// 0.21 visibility API can't go back to 0.20's (its APIService sets caBundle, 0.20's insecureSkipTLSVerify). The chart
// is in an OCI registry, which can't be listed, so the rules compare the two exact versions.
upgrades: {
	version: parameter.version
	defaults: {skipMinor: "deny", major: "deny", downgrade: "deny", patchDowngrade: "deny"}
}
