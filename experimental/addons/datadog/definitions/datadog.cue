import "strings"

"datadog": {
    type: "trait"
    annotations: {}
    labels: {
        "ui-hidden": "true"
    }
    description: "Superseded by datadog/v1alpha1/service. Adds the env vars, annotations and host volume mount for Datadog instrumentation; kept so Applications that use it still render"
    attributes: {
        appliesToWorkloads: ["deployments.apps","cronjobs.batch","statefulsets.apps"]
        podDisruptive: true
    }
}

template: {
    let envVars=[
	{ 
            name: "DD_SERVICE",
            value: parameter.serviceName
        },
	{ 
            name: "DD_ENV",
            value: parameter.env
        },
        {
            name: "DD_TAGS",
            value: "env:"+parameter.env
        },
	{ 
            name: "DD_VERSION",
            value: parameter.version
        },

        if parameter.autoDependencyMap {
            let autoDependencyList = [ for x in strings.Split(parameter.autoDependencies,",") { strings.TrimSpace(x) } ]
            let mappings = [ for x in autoDependencyList { x + ":" + parameter.serviceName + "-dependency" }]

            {
                name: "DD_TRACE_SERVICE_MAPPING",
                value: strings.Join(mappings, ",")
            }
        },
        if parameter.logDirectSubmissionIntegrations != _|_ for i in [
                {
                    name: "DD_LOGS_DIRECT_SUBMISSION_INTEGRATIONS",
                    value: parameter.logDirectSubmissionIntegrations
                },
                {
                    name: "DD_LOGS_INJECTION",
                    value: "true"
                },
                if parameter.source != _|_ {
                    {
                        name: "DD_LOGS_DIRECT_SUBMISSION_SOURCE",
                        value: parameter.source
                    }
                },
                if parameter.logDirectSubmissionMinLevel != _|_ {
                    {
                        name: "DD_LOGS_DIRECT_SUBMISSION_MINIMUM_LEVEL",
                        value: parameter.logDirectSubmissionMinLevel
                    }
                },
        ] {i}
    ]    

    let volumeMount = {
        name: "\(parameter.volumeName)",
        mountPath: parameter.mountPath
    }

    let volume = {
        name: "\(parameter.volumeName)",
        hostPath: path: parameter.hostMountPath
    }

    let sourceAnnotation = {
        if parameter.source != _|_ {
            metadata: annotations: {
                ("ad.datadoghq.com/"+context.name+".logs"): "[{\"source\": \""+parameter.source+"\"}]"
            }
        }
    }

    let patchContent= {
        spec: {
            containers: [{
                // +patchKey=name
                env: envVars,
                // +patchKey=name
                volumeMounts: [volumeMount]
            }]
            // +patchKey=name
            volumes: [volume]
        }
    }
    
    patch: { 
        sourceAnnotation

        spec: {
            if context.output.spec.template != _|_ {
                template: {
                    sourceAnnotation
                    patchContent
                }
            }
            if context.output.spec.jobTemplate != _|_ {
                jobTemplate: {
                    sourceAnnotation
                    spec: template: {
                        sourceAnnotation
                        patchContent
                    }
                }
            }
        }
    }

    parameter: {
      // +usage=Service name in Datadog
      // +ui:label=Service Name
      serviceName:	string

      // +usage=Environment, such as prod
      // +ui:label=Env
      env:		string

      // +usage=Version of the service
      // +ui:label=Version
      version:		string

      // +usage=Where the agent's sockets are mounted in the container. Default: /var/run/datadog
      // +ui:label=Mount Path
      mountPath: *"/var/run/datadog" | string

      // +usage=Directory on the node holding the agent's sockets. Default: /var/run/datadog
      // +ui:label=Host Mount Path
      hostMountPath: *"/var/run/datadog" | string

      // +usage=Name of the volume for that directory. Default: datadog
      // +ui:label=Volume Name
      volumeName: *"datadog" | string

      // +usage=Log source, set in the ad.datadoghq.com/COMPONENT.logs annotation, and in DD_LOGS_DIRECT_SUBMISSION_SOURCE with logDirectSubmissionIntegrations
      // +ui:label=Source
      source?: string

      // +usage=Name the services the tracer sees calls to as the service name, a hyphen and the dependency, through DD_TRACE_SERVICE_MAPPING
      // +ui:label=Auto Dependency Map
      autoDependencyMap: *false | bool

      // +usage=Dependencies autoDependencyMap names, comma-separated. Default: http-client,redis,sql-server,kafka,faulthandlingdb
      // +ui:label=Auto Dependencies
      autoDependencies: *"http-client,redis,sql-server,kafka,faulthandlingdb" | string

      // +usage=Integrations for log direct submission, such as Serilog: sets DD_LOGS_DIRECT_SUBMISSION_INTEGRATIONS and DD_LOGS_INJECTION=true
      // +ui:label=Log Direct Submission Integrations
      logDirectSubmissionIntegrations?: string

      // +usage=Lowest log level sent by log direct submission, such as Information, with logDirectSubmissionIntegrations: sets DD_LOGS_DIRECT_SUBMISSION_MINIMUM_LEVEL
      // +ui:label=Log Direct Submission Min Level
      logDirectSubmissionMinLevel? : string
    }

}
