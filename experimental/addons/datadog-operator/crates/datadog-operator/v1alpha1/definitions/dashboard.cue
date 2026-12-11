import "encoding/json"

dashboard: {
	type:        "component"
	description: "A Datadog dashboard, kept in step with Datadog by the Datadog Operator: its widgets, as Datadog's dashboard JSON lists them, and template variables."
	attributes: {
		workload: {
			definition: {
				apiVersion: "datadoghq.com/v1alpha1"
				kind:       "DatadogDashboard"
			}
			type: "datadogdashboards.datadoghq.com"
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
					"Waiting for the Datadog Operator: its dashboard controller is on with the addon's apiResources.dashboards",
				][0]
				"""#
			details: #"""
				if context.output.status.id != _|_ {id: context.output.status.id}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "datadoghq.com/v1alpha1"
		kind:       "DatadogDashboard"
		metadata: name: context.name
		spec: {
			title:      parameter.title
			layoutType: parameter.layoutType
			if parameter.reflowType != _|_ {reflowType: parameter.reflowType}

			// The CRD takes the widgets as one JSON string.
			if parameter.widgets != _|_ {widgets: json.Marshal(parameter.widgets)}
			if parameter.templateVariables != _|_ {templateVariables: parameter.templateVariables}
			if parameter.tags != _|_ {tags: parameter.tags}
			if parameter.notifyList != _|_ {notifyList: parameter.notifyList}
			if parameter.description != _|_ {description: parameter.description}
		}
	}

	parameter: {
		// +usage=Dashboard title in Datadog
		// +ui:label=Title
		title: string
		// +usage=ordered lays the widgets out in a grid, in order; free places each where its layout says
		// +ui:label=Layout
		layoutType: *"ordered" | "free"
		if layoutType == "ordered" {
			// +usage=auto fits the grid to the screen; fixed keeps each widget's size
			// +ui:advanced
			// +ui:label=Reflow
			reflowType?: "auto" | "fixed"
		}

		// +usage=The widgets, each as in Datadog's dashboard JSON (Export dashboard JSON in Datadog gives them under widgets)
		// +ui:type=YAML
		// +ui:label=Widgets
		widgets?: [...{...}]
		// +usage=Variables viewers pick a value of at the top of the dashboard, such as env
		// +ui:label=Template Variables
		// +ui:rowKey=name
		// +ui:itemLabel=name
		templateVariables?: [...{
			// +usage=Variable name, which widgets read as $name
			// +ui:label=Name
			name: string
			// +usage=Tag key whose values it offers, such as env
			// +ui:label=Prefix
			prefix?: string
			// +usage=Values selected when the dashboard opens
			// +ui:label=Defaults
			defaults?: [...string]
			// +usage=The values it may take; leave empty for every value of the tag
			// +ui:label=Available Values
			availableValues?: [...string]
		}]
		// +usage=Teams that own the dashboard, as team:name
		// +ui:label=Tags
		tags?: [...string]
		// +usage=Users notified when someone changes the dashboard in Datadog
		// +ui:label=Notify List
		notifyList?: [...string]
		// +usage=What the dashboard shows, in Markdown
		// +ui:label=Description
		description?: string
	}
}
