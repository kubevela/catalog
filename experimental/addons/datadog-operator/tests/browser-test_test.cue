import (
	"encoding/json"
	"vela/test"
)

_browser: {
	definition: "datadog-operator/v1alpha1/browser-test"
	context: {name: "shop-checkout", namespace: "shop"}
}

"a browser test opens the URL on a laptop and checks the page": test.#ComponentRender & _browser & {
	parameter: {
		url: "https://shop.example.com"
		locations: ["aws:eu-west-1"]
		steps: [{name: "Shows the basket", type: "assertPageContains", value: "Basket"}]
	}
	expect: output: {
		apiVersion: "datadoghq.com/v1alpha1"
		kind:       "DatadogGenericResource"
		metadata: name: "shop-checkout"
		spec: {
			type: "synthetics_browser_test"
			jsonSpec: json.Marshal({
				name: "shop-checkout"
				type: "browser"
				config: {
					request: {method: "GET", url: "https://shop.example.com"}
					assertions: []
				}
				locations: ["aws:eu-west-1"]
				message: ""
				options: {device_ids: ["chrome.laptop_large"], tick_every: 900}
				steps: [{name: "Shows the basket", type: "assertPageContains", params: value: "Basket"}]
			})
		} @exact()
	}
}

"typed steps, and a recorded step's params as written": test.#ComponentRender & _browser & {
	parameter: {
		name: "Checkout"
		url:  "https://shop.example.com"
		devices: ["chrome.laptop_large", "firefox.mobile_small"]
		locations: ["aws:eu-west-1"]
		frequency: 3600
		message:   "Checkout broke"
		tags: ["team:shop"]
		steps: [
			{name: "Open the cart", type: "goToUrl", value: "https://shop.example.com/cart"},
			{name: "On the cart", type: "assertCurrentUrl", check: "contains", value: "/cart"},
			{name: "Settle", type: "wait", value: "2", allowFailure: true},
			{name: "Pay", type: "click", params: element: {userLocator: {values: [{type: "css", value: "#pay"}]}}},
		]
	}
	expect: output: spec: jsonSpec: json.Marshal({
		name: "Checkout"
		type: "browser"
		config: {
			request: {method: "GET", url: "https://shop.example.com"}
			assertions: []
		}
		locations: ["aws:eu-west-1"]
		message: "Checkout broke"
		options: {device_ids: ["chrome.laptop_large", "firefox.mobile_small"], tick_every: 3600}
		steps: [
			{name: "Open the cart", type: "goToUrl", params: value: "https://shop.example.com/cart"},
			{name: "On the cart", type: "assertCurrentUrl", params: {check: "contains", value: "/cart"}},
			{name: "Settle", type: "wait", params: value: "2", allowFailure: true},
			{name: "Pay", type: "click", params: element: {userLocator: {values: [{type: "css", value: "#pay"}]}}},
		]
		tags: ["team:shop"]
	})
}

"refuses a device Datadog doesn't offer": test.#ComponentRender & _browser & {
	parameter: {url: "https://shop.example.com", locations: ["aws:eu-west-1"], devices: ["safari.laptop"], steps: []}
	expect: error: =~"safari.laptop"
}

"refuses a step type Datadog doesn't have": test.#ComponentRender & _browser & {
	parameter: {url: "https://shop.example.com", locations: ["aws:eu-west-1"], steps: [{name: "x", type: "scroll"}]}
	expect: error: =~"scroll"
}

"healthy once synced": test.#ComponentStatus & _browser & {
	parameter: {url: "https://shop.example.com", locations: ["aws:eu-west-1"]}
	observed: output: status: {id: "xyz-789-abc", syncStatus: "OK"}
	expect: {healthy: true, message: "Synced to Datadog as xyz-789-abc", details: id: "xyz-789-abc"}
}
