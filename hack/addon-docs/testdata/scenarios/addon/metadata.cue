scenarios: {
	flux: {label: "Installed with Flux", when: parameter.installWith == "flux", example: parameter: installWith: "flux"}
	"demo-1": {label: "Demo 1", when: parameter.version =~ "^1", example: parameter: version: "1.0.0"}
	"demo-2": {label: "Demo 2", description: "The second line.", when: parameter.version =~ "^2", example: parameter: version: "2.0.0"}
	"demo-2-flux": {hidden: true, label: "with Flux too", when: parameter.installWith == "flux" && parameter.version =~ "^2"}
	extras: {label: "Extras", when: parameter.extras, example: parameter: extras: true}
	"envoy-gateway": {hidden: true, label: "unless gatewayAPI is existing", when: parameter.gatewayAPI == "envoy-gateway"}
}

system: conditional: [
	{kubernetes: ">=1.31.0", scenario: "demo-2-flux"},
	{featureGates: ["EnableGlobalPolicies"], scenario: "extras"},
]

dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "envoy-gateway", scenario: "envoy-gateway"},
]

definitions: [{name: "demo-extra", scenario: "extras"}]

crates: demo: lines: [
	{apiVersion: "v1alpha1", scenario: "demo-1"},
	{apiVersion: "v2alpha1", scenario: "demo-2"},
]

upgrades: {
	version: parameter.version
	chart: {repo: "https://charts.example.com", name: "demo"}
	defaults: {downgrade: "deny", skipMinor: "deny"}
	allow: [{from: "~1.9.0", to: "~2.0.0", reason: "2.0 upgrades from 1.9"}]
	deny: [{from: "1.0.0", to: ">=2.0.0", reason: "1.0 must go through 1.9 first."}]
	breaking: [{name: "v2", from: "<2.0.0", to: ">=2.0.0", message: "the v1alpha1 definitions stay deprecated"}]
}
