parameter: {
	// +usage=Chart version
	version: *"2.0.0" | string
	// +usage=How the chart installs
	installWith: *"vela" | "flux"
	// +usage=Extras
	extras: *false | bool
	// +usage=Which Gateway API implementation to install
	gatewayAPI: *"existing" | "envoy-gateway"
}
