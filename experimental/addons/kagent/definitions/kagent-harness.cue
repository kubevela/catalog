// A kagent Harness (api.kagent.dev/v1alpha3, checked against the kagent 1.0.1 CRD): the
// runtime that runs the agents of its namespace as Substrate actors. Agents name their
// Harness, and a Harness names its WorkerPool, only within one namespace, so every
// namespace with agents needs one of each. The WorkerPool comes from agent-substrate's
// workerpool component. Bring-your-own harnesses (any image) are left out on purpose.
"kagent-harness": {
	type:        "component"
	description: "A kagent Harness: runs the agents of its namespace on a Substrate WorkerPool in the same namespace."
	labels: "definition.oam.dev/provides": "ai-agent-runtime"
	attributes: {
		workload: type: "autodetects.core.oam.dev"
		// A Harness has no status; the Agents that use it report whether it works.
		status: healthPolicy: #"""
			isHealth: true
			"""#
	}
}

template: {
	_fail:       {}
	_compaction: *parameter.compaction | {}
	_checks: [
		if parameter.type != "kagent" if parameter.memory != _|_ || parameter.compaction != _|_ {_fail["memory and compaction are settings of the kagent harness"]},
		if (_compaction.tokenThreshold != _|_) != (_compaction.eventRetentionSize != _|_) {_fail["compaction.tokenThreshold and compaction.eventRetentionSize go together"]},
		if parameter.compaction != _|_ if _compaction.interval == _|_ && _compaction.tokenThreshold == _|_ {_fail["compaction needs interval or tokenThreshold"]},
		if _compaction.overlapSize != _|_ && _compaction.interval == _|_ {_fail["compaction.overlapSize needs compaction.interval"]},
	]

	output: {
		apiVersion: "api.kagent.dev/v1alpha3"
		kind:       "Harness"
		metadata: {
			name: context.name
			if len(_checks) > 0 {annotations: _checks[0]}
		}
		spec: {
			if parameter.type != "kagent" {"\(parameter.type)": {}}
			if parameter.type == "kagent" {
				kagent: {
					if parameter.compaction != _|_ {
						compaction: {
							if _compaction.interval != _|_ {compactionInterval: _compaction.interval}
							if _compaction.tokenThreshold != _|_ {tokenThreshold: _compaction.tokenThreshold}
							if _compaction.eventRetentionSize != _|_ {eventRetentionSize: _compaction.eventRetentionSize}
							if _compaction.overlapSize != _|_ {overlapSize: _compaction.overlapSize}
							if _compaction.summarizer != _|_ {
								summarizer: {
									if _compaction.summarizer.model != _|_ {modelConfigRef: _compaction.summarizer.model}
									if _compaction.summarizer.promptTemplate != _|_ {promptTemplate: _compaction.summarizer.promptTemplate}
								}
							}
						}
					}
					if parameter.memory != _|_ {
						memory: {
							modelConfigRef: parameter.memory.model
							if parameter.memory.ttlDays != _|_ {ttlDays: parameter.memory.ttlDays}
						}
					}
				}
			}
			if parameter.env != _|_ {env: parameter.env}
			substrate: {
				workerPoolRef: name:      parameter.workerPool
				snapshotPolicy: location: parameter.snapshotLocation
			}
		}
	}

	#ModelRef: close({
		name:       string & !=""
		namespace?: string & !=""
	})

	parameter: close({
		// +usage=Agent runtime: kagent (ADK), claude (Claude Code) or codex.
		type: *"kagent" | "claude" | "codex"
		// +usage=Substrate WorkerPool in this namespace that runs the agents. The kagent chart creates kagent-default in the kagent namespace.
		workerPool: string & !=""
		// +usage=Where Substrate stores the agents' snapshots, for example s3://ate-snapshots/<team>/.
		snapshotLocation: string & !=""
		// +usage=Environment variables for the runtime. Plain values only; credentials go through EgressPolicy.
		env?: [...close({
			name:  string & !=""
			value: string
		})]
		// +usage=Long-term memory (kagent harness only). Needs PostgreSQL with pgvector and database.vectorEnabled in kagent.
		memory?: close({
			// +usage=ModelConfig of the embedding model.
			model: #ModelRef
			// +usage=Days a memory is kept.
			ttlDays?: int & >0
		})
		// +usage=Summarize old conversation events (kagent harness only).
		compaction?: close({
			// +usage=Compact every this many events.
			interval?: int & >0
			// +usage=Compact once the conversation reaches this many tokens. Goes with eventRetentionSize.
			tokenThreshold?: int & >0
			// +usage=Events kept unsummarized. Goes with tokenThreshold.
			eventRetentionSize?: int & >0
			// +usage=Events shared between two summaries. Needs interval.
			overlapSize?: int & >=0
			summarizer?: close({
				// +usage=ModelConfig that writes the summaries.
				model?: #ModelRef
				// +usage=Prompt for the summary; has to contain {conversation_history}.
				promptTemplate?: string & =~"\\{conversation_history\\}"
			})
		})
	})
}
