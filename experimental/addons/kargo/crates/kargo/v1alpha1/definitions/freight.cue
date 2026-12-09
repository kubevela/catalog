import "vela/kube"

freight: {
	type:        "source"
	alias:       "Kargo Freight"
	description: "The Freight a Kargo Stage in the Application's namespace has now: its id per Warehouse, and the images, charts and commits in it by subscription name, for components to deploy. Reads only; Kargo learns nothing of the deployment's health from it."
}

template: {
	schema: {
		stage: string
		freight: [string]: string
		images: [string]: {
			repoURL:   string
			tag:       string
			digest:    string
			reference: string
		}
		charts: [string]: {
			repoURL: string
			name:    string
			version: string
		}
		commits: [string]: {
			repoURL: string
			id:      string
			branch:  string
			tag:     string
		}
	}

	// A minute behind a promotion at most; a Stage that can't be read is a failure, not an old version.
	storage: {
		storageTTL:     "1m"
		onStaleFailure: "fail"
	}

	parameter: {
		// +usage=The Stage whose Freight to read, in the Application's namespace
		// +ui:label=Stage
		stage: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=Read only the Freight from this Warehouse, where the Stage takes Freight from more than one
		// +ui:label=Warehouse
		warehouse?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	}

	_stage: kube.#Get & {
		$params: resource: {
			apiVersion: "kargo.akuity.io/v1alpha1"
			kind:       "Stage"
			metadata: {name: parameter.stage, namespace: context.namespace}
		}
	}

	// Kargo keeps the Stage's current Freight first in its history, keyed Warehouse/<name>.
	_current: *_stage.$returns.status.freightHistory[0].items | {}
	_items: [for k, v in _current if parameter.warehouse == _|_ || k == "Warehouse/\(*parameter.warehouse | "")" {v}]

	errs: [
		if len(_items) == 0 if parameter.warehouse == _|_ {
			"Stage \(parameter.stage) in \(context.namespace) has no Freight yet"
		},
		if len(_items) == 0 if parameter.warehouse != _|_ {
			"Stage \(parameter.stage) in \(context.namespace) has no Freight from Warehouse \(parameter.warehouse) yet"
		},
	]

	output: {
		stage: parameter.stage
		freight: {for i in _items {(*i.origin.name | i.name): i.name}}
		images: {
			for i in _items for im in *i.images | [] {
				(*im.subscriptionName | im.repoURL): {
					repoURL: im.repoURL
					tag:     *im.tag | ""
					digest:  *im.digest | ""
					reference: [if (*im.tag | "") != "" {"\(im.repoURL):\(im.tag)"}, "\(im.repoURL)@\(*im.digest | "")"][0]
				}
			}
		}
		charts: {
			for i in _items for c in *i.charts | [] {
				(*c.subscriptionName | c.repoURL): {
					repoURL: c.repoURL
					name:    *c.name | ""
					version: *c.version | ""
				}
			}
		}
		commits: {
			for i in _items for c in *i.commits | [] {
				(*c.subscriptionName | c.repoURL): {
					repoURL: c.repoURL
					id:      *c.id | ""
					branch:  *c.branch | ""
					tag:     *c.tag | ""
				}
			}
		}
	}
}
