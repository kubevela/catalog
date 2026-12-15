package main

crd: {
	name: "workflowrun-crd"
	type: "k8s-objects"
	properties: objects: [{
		"apiVersion": "apiextensions.k8s.io/v1"
		"kind":       "CustomResourceDefinition"
		"metadata": {
			"annotations": {
				"controller-gen.kubebuilder.io/version": "v0.22.0"
			}
			"name": "workflowruns.core.oam.dev"
		}
		"spec": {
			"group": "core.oam.dev"
			"names": {
				"categories": [
					"oam",
				]
				"kind":     "WorkflowRun"
				"listKind": "WorkflowRunList"
				"plural":   "workflowruns"
				"shortNames": [
					"wr",
				]
				"singular": "workflowrun"
			}
			"scope": "Namespaced"
			"versions": [
				{
					"additionalPrinterColumns": [
						{
							"jsonPath": ".status.status"
							"name":     "PHASE"
							"type":     "string"
						},
						{
							"jsonPath": ".metadata.creationTimestamp"
							"name":     "AGE"
							"type":     "date"
						},
					]
					"name": "v1alpha1"
					"schema": {
						"openAPIV3Schema": {
							"description": "WorkflowRun is the Schema for the workflowRun API"
							"properties": {
								"apiVersion": {
									"description": "APIVersion defines the versioned schema of this representation of an object.\nServers should convert recognized schemas to the latest internal value, and\nmay reject unrecognized values.\nMore info: https://git.k8s.io/community/contributors/devel/sig-architecture/api-conventions.md#resources"
									"type":        "string"
								}
								"kind": {
									"description": "Kind is a string value representing the REST resource this object represents.\nServers may infer this from the endpoint the client submits requests to.\nCannot be updated.\nIn CamelCase.\nMore info: https://git.k8s.io/community/contributors/devel/sig-architecture/api-conventions.md#types-kinds"
									"type":        "string"
								}
								"metadata": {
									"type": "object"
								}
								"spec": {
									"description": "WorkflowRunSpec is the spec for the WorkflowRun"
									"properties": {
										"context": {
											"type":                                 "object"
											"x-kubernetes-preserve-unknown-fields": true
										}
										"mode": {
											"description": "WorkflowExecuteMode defines the mode of workflow execution"
											"properties": {
												"steps": {
													"description": "Steps is the mode of workflow steps execution"
													"type":        "string"
												}
												"subSteps": {
													"description": "SubSteps is the mode of workflow sub steps execution"
													"type":        "string"
												}
											}
											"type": "object"
										}
										"workflowRef": {
											"type": "string"
										}
										"workflowSpec": {
											"description": "WorkflowSpec defines workflow steps and other attributes"
											"properties": {
												"steps": {
													"items": {
														"description": "WorkflowStep defines how to execute a workflow step."
														"properties": {
															"dependsOn": {
																"description": "DependsOn is the dependency of the step"
																"items": {
																	"type": "string"
																}
																"type": "array"
															}
															"forEach": {
																"description": "ForEach runs the step once per item. On a step-group, the whole group runs once\nper item."
																"properties": {
																	"from": {
																		"description": "From reads the list from a workflow variable, with the same path syntax as\ninputs[].from."
																		"type":        "string"
																	}
																	"items": {
																		"description":                          "Items is the list itself. It is any JSON value rather than a list so that a\nKubeVela Application can give a single $( ) expression, resolved to the list\nbefore the workflow runs."
																		"x-kubernetes-preserve-unknown-fields": true
																	}
																	"key": {
																		"description": "Key names each item's steps by its value instead of its index: paths into the\nitem whose values, joined with \"-\", replace the index in the step names. Each\nvalue must be a string or an integer, and the joined keys unique in the list."
																		"items": {
																			"type": "string"
																		}
																		"maxItems": 8
																		"minItems": 1
																		"type":     "array"
																	}
																	"mode": {
																		"description": "Mode is StepByStep (the default: one item at a time) or DAG (every item at once)."
																		"enum": [
																			"StepByStep",
																			"DAG",
																		]
																		"type": "string"
																	}
																}
																"type": "object"
															}
															"if": {
																"description": "If is the if condition of the step"
																"type":        "string"
															}
															"inputs": {
																"description": "Inputs is the inputs of the step"
																"items": {
																	"description": "InputItem defines an input variable of WorkflowStep"
																	"properties": {
																		"from": {
																			"type": "string"
																		}
																		"parameterKey": {
																			"type": "string"
																		}
																	}
																	"required": [
																		"from",
																	]
																	"type": "object"
																}
																"type": "array"
															}
															"meta": {
																"description": "Meta is the meta data of the workflow step."
																"properties": {
																	"alias": {
																		"type": "string"
																	}
																}
																"type": "object"
															}
															"mode": {
																"description": "Mode is only valid for sub steps, it defines the mode of the sub steps"
																"nullable":    true
																"type":        "string"
															}
															"name": {
																"description": "Name is the unique name of the workflow step."
																"type":        "string"
															}
															"outputs": {
																"description": "Outputs is the outputs of the step"
																"items": {
																	"description": "OutputItem defines an output variable of WorkflowStep"
																	"properties": {
																		"name": {
																			"type": "string"
																		}
																		"valueFrom": {
																			"type": "string"
																		}
																	}
																	"required": [
																		"name",
																		"valueFrom",
																	]
																	"type": "object"
																}
																"type": "array"
															}
															"properties": {
																"description":                          "Properties is the properties of the step"
																"type":                                 "object"
																"x-kubernetes-preserve-unknown-fields": true
															}
															"subSteps": {
																"items": {
																	"description": "WorkflowStepBase defines the workflow step base"
																	"properties": {
																		"dependsOn": {
																			"description": "DependsOn is the dependency of the step"
																			"items": {
																				"type": "string"
																			}
																			"type": "array"
																		}
																		"if": {
																			"description": "If is the if condition of the step"
																			"type":        "string"
																		}
																		"inputs": {
																			"description": "Inputs is the inputs of the step"
																			"items": {
																				"description": "InputItem defines an input variable of WorkflowStep"
																				"properties": {
																					"from": {
																						"type": "string"
																					}
																					"parameterKey": {
																						"type": "string"
																					}
																				}
																				"required": [
																					"from",
																				]
																				"type": "object"
																			}
																			"type": "array"
																		}
																		"meta": {
																			"description": "Meta is the meta data of the workflow step."
																			"properties": {
																				"alias": {
																					"type": "string"
																				}
																			}
																			"type": "object"
																		}
																		"name": {
																			"description": "Name is the unique name of the workflow step."
																			"type":        "string"
																		}
																		"outputs": {
																			"description": "Outputs is the outputs of the step"
																			"items": {
																				"description": "OutputItem defines an output variable of WorkflowStep"
																				"properties": {
																					"name": {
																						"type": "string"
																					}
																					"valueFrom": {
																						"type": "string"
																					}
																				}
																				"required": [
																					"name",
																					"valueFrom",
																				]
																				"type": "object"
																			}
																			"type": "array"
																		}
																		"properties": {
																			"description":                          "Properties is the properties of the step"
																			"type":                                 "object"
																			"x-kubernetes-preserve-unknown-fields": true
																		}
																		"timeout": {
																			"description": "Timeout is the timeout of the step"
																			"type":        "string"
																		}
																		"type": {
																			"description": "Type is the type of the workflow step."
																			"type":        "string"
																		}
																	}
																	"required": [
																		"type",
																	]
																	"type": "object"
																}
																"type": "array"
															}
															"timeout": {
																"description": "Timeout is the timeout of the step"
																"type":        "string"
															}
															"type": {
																"description": "Type is the type of the workflow step."
																"type":        "string"
															}
														}
														"required": [
															"type",
														]
														"type": "object"
													}
													"type": "array"
												}
											}
											"type": "object"
										}
									}
									"type": "object"
								}
								"status": {
									"description": "WorkflowRunStatus record the status of workflow run"
									"properties": {
										"conditions": {
											"description": "Conditions of the resource."
											"items": {
												"description": "A Condition that may apply to a resource."
												"properties": {
													"lastTransitionTime": {
														"description": "LastTransitionTime is the last time this condition transitioned from one\nstatus to another."
														"format":      "date-time"
														"type":        "string"
													}
													"message": {
														"description": "A Message containing details about this condition's last transition from\none status to another, if any."
														"type":        "string"
													}
													"reason": {
														"description": "A Reason for this condition's last transition from one status to another."
														"type":        "string"
													}
													"status": {
														"description": "Status of this condition; is it currently True, False, or Unknown?"
														"type":        "string"
													}
													"type": {
														"description": "Type of this condition. At most one of each condition type may apply to\na resource at any point in time."
														"type":        "string"
													}
												}
												"required": [
													"lastTransitionTime",
													"reason",
													"status",
													"type",
												]
												"type": "object"
											}
											"type": "array"
										}
										"contextBackend": {
											"description": "ObjectReference contains enough information to let you inspect or modify the referred object."
											"properties": {
												"apiVersion": {
													"description": "API version of the referent."
													"type":        "string"
												}
												"fieldPath": {
													"description": "If referring to a piece of an object instead of an entire object, this string\nshould contain a valid JSON/Go field access statement, such as desiredState.manifest.containers[2].\nFor example, if the object reference is to a container within a pod, this would take on a value like:\n\"spec.containers{name}\" (where \"name\" refers to the name of the container that triggered\nthe event) or if no container name is specified \"spec.containers[2]\" (container with\nindex 2 in this pod). This syntax is chosen only to have some well-defined way of\nreferencing a part of an object."
													"type":        "string"
												}
												"kind": {
													"description": "Kind of the referent.\nMore info: https://git.k8s.io/community/contributors/devel/sig-architecture/api-conventions.md#types-kinds"
													"type":        "string"
												}
												"name": {
													"description": "Name of the referent.\nMore info: https://kubernetes.io/docs/concepts/overview/working-with-objects/names/#names"
													"type":        "string"
												}
												"namespace": {
													"description": "Namespace of the referent.\nMore info: https://kubernetes.io/docs/concepts/overview/working-with-objects/namespaces/"
													"type":        "string"
												}
												"resourceVersion": {
													"description": "Specific resourceVersion to which this reference is made, if any.\nMore info: https://git.k8s.io/community/contributors/devel/sig-architecture/api-conventions.md#concurrency-control-and-consistency"
													"type":        "string"
												}
												"uid": {
													"description": "UID of the referent.\nMore info: https://kubernetes.io/docs/concepts/overview/working-with-objects/names/#uids"
													"type":        "string"
												}
											}
											"type":                  "object"
											"x-kubernetes-map-type": "atomic"
										}
										"dependencies": {
											"description": "Dependencies is what each step and sub-step waits on before it starts,\nwhether named in its dependsOn or read by its expressions."
											"items": {
												"description": "StepDependency is one step a step waits on before it starts, and why."
												"properties": {
													"dependsOn": {
														"type": "string"
													}
													"source": {
														"description": "StepDependencySource is why a step depends on another."
														"type":        "string"
													}
													"step": {
														"type": "string"
													}
												}
												"required": [
													"dependsOn",
													"source",
													"step",
												]
												"type": "object"
											}
											"type": "array"
										}
										"endTime": {
											"format": "date-time"
											"type":   "string"
										}
										"finished": {
											"type": "boolean"
										}
										"message": {
											"type": "string"
										}
										"mode": {
											"description": "WorkflowExecuteMode defines the mode of workflow execution"
											"properties": {
												"steps": {
													"description": "Steps is the mode of workflow steps execution"
													"type":        "string"
												}
												"subSteps": {
													"description": "SubSteps is the mode of workflow sub steps execution"
													"type":        "string"
												}
											}
											"type": "object"
										}
										"startTime": {
											"format": "date-time"
											"type":   "string"
										}
										"status": {
											"description": "WorkflowRunPhase is a label for the condition of a WorkflowRun at the current time"
											"type":        "string"
										}
										"steps": {
											"items": {
												"description": "WorkflowStepStatus record the status of a workflow step, include step status and subStep status"
												"properties": {
													"firstExecuteTime": {
														"description": "FirstExecuteTime is the first time this step execution."
														"format":      "date-time"
														"type":        "string"
													}
													"id": {
														"type": "string"
													}
													"lastExecuteTime": {
														"description": "LastExecuteTime is the last time this step execution."
														"format":      "date-time"
														"type":        "string"
													}
													"message": {
														"description": "A human readable message indicating details about why the workflowStep is in this state."
														"type":        "string"
													}
													"name": {
														"type": "string"
													}
													"phase": {
														"description": "WorkflowStepPhase describes the phase of a workflow step."
														"type":        "string"
													}
													"reason": {
														"description": "A brief CamelCase message indicating details about why the workflowStep is in this state."
														"type":        "string"
													}
													"subSteps": {
														"items": {
															"description": "StepStatus record the base status of workflow step, which could be workflow step or subStep"
															"properties": {
																"firstExecuteTime": {
																	"description": "FirstExecuteTime is the first time this step execution."
																	"format":      "date-time"
																	"type":        "string"
																}
																"id": {
																	"type": "string"
																}
																"lastExecuteTime": {
																	"description": "LastExecuteTime is the last time this step execution."
																	"format":      "date-time"
																	"type":        "string"
																}
																"message": {
																	"description": "A human readable message indicating details about why the workflowStep is in this state."
																	"type":        "string"
																}
																"name": {
																	"type": "string"
																}
																"phase": {
																	"description": "WorkflowStepPhase describes the phase of a workflow step."
																	"type":        "string"
																}
																"reason": {
																	"description": "A brief CamelCase message indicating details about why the workflowStep is in this state."
																	"type":        "string"
																}
																"type": {
																	"type": "string"
																}
															}
															"required": [
																"id",
															]
															"type": "object"
														}
														"type": "array"
													}
													"type": {
														"type": "string"
													}
												}
												"required": [
													"id",
												]
												"type": "object"
											}
											"type": "array"
										}
										"suspend": {
											"type": "boolean"
										}
										"suspendState": {
											"type": "string"
										}
										"terminated": {
											"type": "boolean"
										}
									}
									"required": [
										"finished",
										"mode",
										"status",
										"suspend",
										"terminated",
									]
									"type": "object"
								}
							}
							"type": "object"
						}
					}
					"served":  true
					"storage": true
					"subresources": {
						"status": {}
					}
				},
			]
		}
	}]
}
