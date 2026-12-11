import "vela/test"

_metric: {
	definition: "datadog-operator/v1alpha1/metric"
	context: {name: "shop-queue", namespace: "shop"}
}

"a DatadogMetric with its query": test.#ComponentRender & _metric & {
	parameter: query: "avg:rabbitmq.queue.messages{queue:orders}"
	expect: output: {
		apiVersion: "datadoghq.com/v1alpha1"
		kind:       "DatadogMetric"
		metadata: name: "shop-queue"
		spec: {query: "avg:rabbitmq.queue.messages{queue:orders}"} @exact()
	}
}

"a time window and a max age": test.#ComponentRender & _metric & {
	parameter: {query: "avg:rabbitmq.queue.messages{queue:orders}", timeWindow: "5m", maxAge: "1h30m"}
	expect: output: {
		spec: {query: "avg:rabbitmq.queue.messages{queue:orders}", timeWindow: "5m", maxAge: "1h30m"} @exact()
	}
}

"refuses a window that is not a duration": test.#ComponentRender & _metric & {
	parameter: {query: "avg:x", timeWindow: "five minutes"}
	expect: error: =~#"invalid value "five minutes""#
}

"refuses a metric without its query": test.#ComponentRender & _metric & {
	parameter: {}
	expect: error: =~"query"
}

"healthy once valid, naming the HPA metric to use and its value": test.#ComponentStatus & _metric & {
	parameter: query: "avg:x"
	observed: output: status: {
		currentValue: "42"
		conditions: [{type: "Active", status: "True"}, {type: "Valid", status: "True"}, {type: "Error", status: "False"}]
		autoscalerReferences: "shop/shop"
	}
	expect: {
		healthy: true
		message: "42, as datadogmetric@shop:shop-queue"
		details: {value: "42", hpaMetric: "datadogmetric@shop:shop-queue", autoscalers: "shop/shop"}
	}
}

"waiting for an autoscaler: the Cluster Agent queries a metric only once one uses it": test.#ComponentStatus & _metric & {
	parameter: query: "avg:x"
	observed: output: status: {currentValue: "0", conditions: [{type: "Active", status: "False"}, {type: "Valid", status: "False"}]}
	expect: {
		healthy: false
		message: "Waiting for an autoscaler to use datadogmetric@shop:shop-queue"
		details: hpaMetric: "datadogmetric@shop:shop-queue"
	}
}

"not healthy when the query fails, saying why": test.#ComponentStatus & _metric & {
	parameter: query: "avg:x"
	observed: output: status: {
		currentValue: "0"
		conditions: [{type: "Active", status: "True"}, {type: "Valid", status: "False"}, {type: "Error", status: "True", message: "Invalid metric (from backend)"}]
	}
	expect: {healthy: false, message: "Error: Invalid metric (from backend)"}
}

"waiting for an autoscaler before the Cluster Agent reports anything": test.#ComponentStatus & _metric & {
	parameter: query: "avg:x"
	expect: {healthy: false, message: "Waiting for an autoscaler to use datadogmetric@shop:shop-queue"}
}
