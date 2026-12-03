"authorized-stage": {
	type:        "trait"
	alias:       "Kargo Authorized Stage"
	description: "Lets a Kargo Stage update this Argo CD Application in its promotions, by the kargo.akuity.io/authorized-stage annotation Kargo requires on it."
	attributes: {
		appliesToWorkloads: ["applications.argoproj.io"]
		podDisruptive: false
		status: {
			// A trait's status reads its parameters, not the Application it patches.
			healthPolicy: #"""
				isHealth: true
				"""#
			customStatus: #"""
				_p: context.parameter
				message: [
					if _p.project != _|_ {"Kargo Stage \(_p.project):\(_p.stage) may update this Argo CD Application"},
					"Kargo Stage \(_p.stage), of the Project named for this namespace, may update this Argo CD Application",
				][0]
				"""#
		}
	}
}

template: {
	patch: metadata: annotations: "kargo.akuity.io/authorized-stage": "\(*parameter.project | context.namespace):\(parameter.stage)"

	parameter: {
		// +usage=The Stage that may update the Application
		// +ui:label=Stage
		stage: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" & =~"^.{1,63}$"
		// +usage=The Stage's Project. Default: the Project named for the Application's namespace
		// +ui:label=Project
		project?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" & =~"^.{1,63}$"
	}
}
