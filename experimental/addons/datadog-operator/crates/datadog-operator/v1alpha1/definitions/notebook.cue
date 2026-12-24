import "encoding/json"

notebook: {
	type:        "component"
	description: "A Datadog notebook, through a DatadogGenericResource: Markdown and graphs in one page, such as a runbook or a postmortem."
	attributes: {
		workload: {
			definition: {
				apiVersion: "datadoghq.com/v1alpha1"
				kind:       "DatadogGenericResource"
			}
			type: "datadoggenericresources.datadoghq.com"
		}
		status: {
			healthPolicy: #"""
				_s: *context.output.status | {}
				_conditions: *_s.conditions | []
				_errors: [for c in _conditions if c.type == "Error" && c.status == "True" {c}]
				isHealth: (*_s.syncStatus | "") == "OK" && (*_s.id | "") != "" && len(_errors) == 0
				"""#
			customStatus: #"""
				_s: *context.output.status | {}
				_conditions: *_s.conditions | []
				_errors: [for c in _conditions if c.type == "Error" && c.status == "True" {c}]
				_sync: *_s.syncStatus | ""
				_id: *_s.id | ""
				message: [
					for c in _errors if _sync != "" && _sync != "OK" {"\(_sync): \(c.message)"},
					for c in _errors {"Error: \(c.message)"},
					if _sync != "" && _sync != "OK" {_sync},
					if _sync == "OK" && _id != "" {"Synced to Datadog as \(_id)"},
					"Waiting for the Datadog Operator: its generic resource controller is on with the addon's apiResources.genericResources",
				][0]
				"""#
			details: #"""
				if context.output.status.id != _|_ {id: context.output.status.id}
				if context.output.status.state != _|_ {state: context.output.status.state}
				"""#
		}
	}
}

template: {
	_problems: [
		for i, c in parameter.cells if c.markdown != _|_ && c.cell != _|_ {"cell \(i) has both markdown and cell: give one"},
		for i, c in parameter.cells if c.markdown == _|_ && c.cell == _|_ {"cell \(i) has neither markdown nor cell: give one"},
	]
	errs: _problems

	output: {
		apiVersion: "datadoghq.com/v1alpha1"
		kind:       "DatadogGenericResource"
		metadata: name: context.name
		spec: {
			type: "notebook"
			jsonSpec: json.Marshal({data: {
				type: "notebooks"
				attributes: {
					name: [if parameter.name != _|_ {parameter.name}, context.name][0]
					time: live_span: parameter.timeSpan
					cells: [for c in parameter.cells if len(_problems) == 0 {
						type: "notebook_cells"
						if c.markdown != _|_ {attributes: definition: {type: "markdown", text: c.markdown}}
						if c.cell != _|_ {attributes: c.cell}
					}]
					status: "published"
					if parameter.type != _|_ {metadata: type: parameter.type}
				}
			}})
		}
	}

	parameter: {
		// +usage=Notebook name in Datadog. Default: the component's name
		// +ui:advanced
		// +ui:label=Name
		name?: string
		// +usage=What kind of notebook it is: postmortem, runbook, investigation, documentation or report
		// +ui:label=Type
		type?: "postmortem" | "runbook" | "investigation" | "documentation" | "report"
		// +usage=The time span its graphs show, up to now
		// +ui:label=Time Span
		timeSpan: *"1h" | "1m" | "5m" | "10m" | "15m" | "30m" | "4h" | "1d" | "2d" | "1w" | "1mo" | "3mo" | "6mo" | "week_to_date" | "month_to_date" | "1y"
		// +usage=The cells, in order: each either Markdown text, or another cell (a graph, a log stream) as Datadog's notebook API takes its attributes
		// +ui:label=Cells
		cells: [...{
			// +usage=Markdown text
			// +ui:label=Markdown
			markdown?: string
			// +usage=Any other cell's attributes, such as a timeseries definition and graph_size
			// +ui:type=YAML
			// +ui:label=Cell
			cell?: {...}
		}]
	}
}
