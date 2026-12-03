import (
	"encoding/json"
	"vela/test"
)

_notebook: {
	definition: "datadog-operator/v1alpha1/notebook"
	context: {name: "shop-runbook", namespace: "shop"}
}

// A cell passed through arrives with its keys sorted, after the fields the template itself writes (type), so the JSON
// holds them in that order.
_graph: {
	definition: {
		type: "timeseries"
		requests: [{display_type: "line", q: "avg:system.cpu.user{service:shop}"}]
	}
	graph_size: "m"
}

"a notebook of markdown and graph cells": test.#ComponentRender & _notebook & {
	parameter: {
		name: "Shop runbook"
		type: "runbook"
		cells: [{markdown: "# When checkout fails"}, {cell: _graph}]
	}
	expect: output: {
		apiVersion: "datadoghq.com/v1alpha1"
		kind:       "DatadogGenericResource"
		metadata: name: "shop-runbook"
		spec: {
			type: "notebook"
			jsonSpec: json.Marshal({data: {
				type: "notebooks"
				attributes: {
					name: "Shop runbook"
					time: live_span: "1h"
					cells: [
						{type: "notebook_cells", attributes: definition: {type: "markdown", text: "# When checkout fails"}},
						{type: "notebook_cells", attributes: _graph},
					]
					status: "published"
					metadata: type: "runbook"
				}
			}})
		} @exact()
	}
}

"named after the component, over a week": test.#ComponentRender & _notebook & {
	parameter: {timeSpan: "1w", cells: [{markdown: "Notes"}]}
	expect: output: spec: jsonSpec: json.Marshal({data: {
		type: "notebooks"
		attributes: {
			name: "shop-runbook"
			time: live_span: "1w"
			cells: [{type: "notebook_cells", attributes: definition: {type: "markdown", text: "Notes"}}]
			status: "published"
		}
	}})
}

"refuses a cell with both markdown and a raw cell": test.#ComponentRender & _notebook & {
	parameter: cells: [{markdown: "x", cell: _graph}]
	expect: error: =~"cell 0 has both markdown and cell: give one"
}

"refuses a cell with neither": test.#ComponentRender & _notebook & {
	parameter: cells: [{}]
	expect: error: =~"cell 0 has neither markdown nor cell: give one"
}

"refuses a time span Datadog doesn't have": test.#ComponentRender & _notebook & {
	parameter: {timeSpan: "2h", cells: [{markdown: "x"}]}
	expect: error: =~"2h"
}

"healthy once synced": test.#ComponentStatus & _notebook & {
	parameter: cells: [{markdown: "x"}]
	observed: output: status: {id: "1234567", syncStatus: "OK"}
	expect: {healthy: true, message: "Synced to Datadog as 1234567"}
}
