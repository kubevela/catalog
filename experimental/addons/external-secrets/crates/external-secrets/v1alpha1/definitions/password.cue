password: {
	type:        "component"
	alias:       "Generated Password"
	description: "A generated password in a Secret: a Password generator and an ExternalSecret writing what it makes. It is made once and never changed, unless rotateEvery says otherwise; deleting and recreating the component makes a new one."
	attributes: {
		workload: definition: {apiVersion: "external-secrets.io/v1", kind: "ExternalSecret"}
		workload: type: "externalsecrets.external-secrets.io"
		status: {
			healthPolicy: #"""
				_ready: [for c in *context.output.status.conditions | [] if c.type == "Ready" {c}]
				isHealth: len([for c in _ready if c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				_ready: [for c in *context.output.status.conditions | [] if c.type == "Ready" {c}]
				message: [
					for c in _ready if c.status == "True" {"Generated into Secret \(context.output.spec.target.name)"},
					for c in _ready if c.message != _|_ if c.message != "" {"\(*c.reason | "NotReady"): \(c.message)"},
					"Waiting for External Secrets to generate the password",
				][0]
				"""#
			details: #"""
				secret: context.output.spec.target.name
				"""#
		}
	}
}

template: {
	_name: *parameter.secretName | context.name
	_specials: *parameter.digits | 0
	_symbols: *parameter.symbols | 0

	errs: [
		if len(parameter.keys) == 0 {"keys needs at least one key to generate a password for"},
		if _specials+_symbols > parameter.length {
			"length \(parameter.length) is shorter than its \(_specials) digits and \(_symbols) symbols"
		},
	]

	outputs: generator: {
		apiVersion: "generators.external-secrets.io/v1alpha1"
		kind:       "Password"
		metadata: name: context.name
		spec: {
			length:      parameter.length
			noUpper:     parameter.noUpper
			allowRepeat: parameter.allowRepeat
			encoding:    parameter.encoding
			secretKeys:  parameter.keys
			if parameter.digits != _|_ {digits: parameter.digits}
			if parameter.symbols != _|_ {symbols: parameter.symbols}
			if parameter.symbolCharacters != _|_ {symbolCharacters: parameter.symbolCharacters}
		}
	}

	output: {
		apiVersion: "external-secrets.io/v1"
		kind:       "ExternalSecret"
		metadata: name: context.name
		spec: {
			target: {
				name:           _name
				creationPolicy: [if parameter.keep {"Orphan"}, "Owner"][0]
				deletionPolicy: "Retain"
				// An immutable Secret can't take a new password.
				if parameter.rotateEvery == _|_ {immutable: true}
			}
			if parameter.rotateEvery == _|_ {refreshPolicy: "CreatedOnce"}
			if parameter.rotateEvery != _|_ {
				refreshPolicy:   "Periodic"
				refreshInterval: parameter.rotateEvery
			}
			dataFrom: [{sourceRef: generatorRef: {apiVersion: "generators.external-secrets.io/v1alpha1", kind: "Password", name: context.name}}]
		}
	}

	parameter: {
		// +usage=The Secret to write. Default: the component's name
		// +ui:label=Secret Name
		secretName?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
		// +usage=The keys in the Secret, each its own password. Default: password
		// +ui:label=Keys
		keys: *["password"] | [...=~"^[-._a-zA-Z0-9]+$"]
		// +usage=How many characters. Default: 24
		// +ui:label=Length
		length: *24 | int & >=1
		// +usage=How many of them are digits. Default: about a quarter
		// +ui:label=Digits
		digits?: int & >=0
		// +usage=How many of them are symbols. Default: about a quarter
		// +ui:label=Symbols
		symbols?: int & >=0
		// +usage=The symbols to choose from, such as -_. for ones safe in a URL. Default: ESO's own set of punctuation
		// +ui:advanced
		// +ui:label=Symbol Characters
		symbolCharacters?: string & !=""
		// +usage=Lower case letters only
		// +ui:advanced
		// +ui:label=No Upper Case
		noUpper: *false | bool
		// +usage=Allow a character to repeat
		// +ui:advanced
		// +ui:label=Allow Repeat
		allowRepeat: *false | bool
		// +usage=How the password is written: raw, base64, base64url, base32 or hex. Default: raw
		// +ui:advanced
		// +ui:label=Encoding
		encoding: *"raw" | "base64" | "base64url" | "base32" | "hex"
		// +usage=Make a new password this often, such as 720h. Leave it out to make one once and keep it: every rotation changes the Secret, which a workload reads only when it restarts
		// +ui:advanced
		// +ui:label=Rotate Every
		// +ui:type=Duration
		rotateEvery?: =~"^([0-9]+(\\.[0-9]+)?(ns|us|ms|s|m|h))+$"
		// +usage=Leave the Secret when the component is deleted, so recreating it keeps the password. Off, the Secret goes with it, and a new component makes a new password
		// +ui:advanced
		// +ui:label=Keep
		keep: *false | bool
	}
}
