"promotion-task": {
	type:        "component"
	alias:       "Kargo Promotion Task"
	description: "A Kargo PromotionTask: promotion steps with vars, which a Stage of its Project runs as one step."
	attributes: {
		workload: {
			definition: {apiVersion: "kargo.akuity.io/v1alpha1", kind: "PromotionTask"}
			type: "promotiontasks.kargo.akuity.io"
		}
		status: {
			// Kargo reports no status for a task: it is read when a Stage runs it.
			healthPolicy: #"""
				isHealth: true
				"""#
			customStatus: #"""
				_n: len(*context.output.spec.steps | [])
				message: "\(_n) step\([if _n == 1 {""}, "s"][0])"
				"""#
			details: #"""
				steps: "\(len(*context.output.spec.steps | []))"
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "kargo.akuity.io/v1alpha1"
		kind:       "PromotionTask"
		metadata: {
			name:      context.name
			namespace: *parameter.project | context.namespace
		}
		spec: {
			if parameter.vars != _|_ {vars: parameter.vars}
			steps: [for s in parameter.steps {
				for k in ["uses", "as", "if", "continueOnError", "retry", "vars", "config"] if s[k] != _|_ {(k): s[k]}
			}]
		}
	}

	errs: [
		if len(parameter.steps) == 0 {"steps needs at least one step"},
		for i, s in parameter.steps if s.task != _|_ {"step \(i) runs a task, and Kargo runs no task inside another: give its steps here"},
		for i, s in parameter.steps if s.task == _|_ if s.uses == _|_ {"step \(i) needs uses, the step to run"},
	]

	parameter: {
		// +usage=The Project it belongs to, by name. Default: the Project named for the Application's namespace
		// +ui:label=Project
		project?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" & =~"^.{1,63}$"
		// +usage=The task's variables, which its steps read under vars, by name. One without a value must be given one by the Stage running the task
		// +ui:label=Vars
		// +ui:itemLabel=name
		vars?: [...{
			// +usage=Name of the variable
			// +ui:label=Name
			name: =~"^[a-zA-Z_][a-zA-Z0-9_]*$"
			// +usage=Its default value. May be a Kargo expression
			// +ui:label=Value
			value?: string
		}]
		// +usage=The steps, run in order
		// +ui:label=Steps
		// +ui:itemLabel=as
		steps: [...{
			// +usage=The step to run, such as git-clone, yaml-update, git-push, argocd-update or http. Kargo's promotion steps reference lists them
			// +ui:label=Uses
			// +ui:docs=https://docs.kargo.io/user-guide/reference-docs/promotion-steps/
			uses?: string & !=""
			// +usage=Alias later steps read this step's outputs by, under outputs
			// +ui:label=As
			as?: =~"^[a-zA-Z_][a-zA-Z0-9_]*$"
			// +usage=A Kargo expression; the step runs only where it is true
			// +ui:advanced
			// +ui:label=If
			if?: string
			// +usage=Carry on to the next step if this one fails
			// +ui:advanced
			// +ui:label=Continue on Error
			continueOnError?: bool
			// +usage=How long, and how many failures in a row, before the step is given up on
			// +ui:advanced
			// +ui:label=Retry
			retry?: {
				// +usage=Give up after this long, as a duration such as 5m
				// +ui:label=Timeout
				// +ui:type=Duration
				timeout?: =~"^([0-9]+(\\.[0-9]+)?(ns|us|ms|s|m|h))+$"
				// +usage=Give up after this many failures in a row
				// +ui:label=Error Threshold
				errorThreshold?: int & >=1
			}
			// +usage=Variables for this step alone
			// +ui:label=Vars
			// +ui:itemLabel=name
			vars?: [...{
				// +usage=Name of the variable
				// +ui:label=Name
				name: =~"^[a-zA-Z_][a-zA-Z0-9_]*$"
				// +usage=Its value. May be a Kargo expression
				// +ui:label=Value
				value: string
			}]
			// +usage=The step's configuration, in the shape its reference gives. Values may be Kargo expressions
			// +ui:type=YAML
			// +ui:label=Config
			config?: {...}
		}]
	}
}
