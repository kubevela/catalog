import "vela/builtin"

parameter: {}

stop: builtin.#Fail & {$params: message: "upgrading from fluxcd 3.x onto the Flux Operator: the takeover of 3.x's objects runs on the chart route only. Upgrade with operator=false and migration.enabled=true first, then switch with operator=true migration.enabled=true"}
