/*
Copyright 2026 The KubeVela Authors.

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

    http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License.
*/

// migrate runs one phase of an addon's migrations on the cluster it runs in: the guards and migrations from the
// addon's <addon>-migrations ConfigMap and any attached ones, for the move from the version that runs to the target,
// as one workflow executed in process. It prints the plan and any refusal, and exits 0 only when the phase succeeded.
// The guard and verify phases run only the guards marked for them, on every install, before and after the deploy, and
// write nothing.
//
//	migrate -addon crossplane -phase pre -target 2.0.8 [-params '{"enabled": true}'] [-context '{...}'] [-defaults '{"release": "crossplane"}']
//	migrate -addon node-exporter -phase guard [-context '{...}']
//	migrate -addon kubevirt -phase verify [-context '{...}']
package main

import (
	"context"
	"encoding/json"
	"flag"
	"fmt"
	"os"

	clientgoscheme "k8s.io/client-go/kubernetes/scheme"
	ctrl "sigs.k8s.io/controller-runtime"
	"sigs.k8s.io/controller-runtime/pkg/client"

	"github.com/kubevela/catalog/hack/addon-migrate/runner/migrate"
	"github.com/kubevela/workflow/pkg/providers"
)

func main() {
	o := migrate.Options{Out: os.Stdout}
	var phase, params, extra, defaults string
	flag.StringVar(&o.Addon, "addon", "", "the addon (required)")
	flag.StringVar(&phase, "phase", "", "pre, post, guard or verify (required)")
	flag.StringVar(&o.Target, "target", "", "the version being installed, or a range (required)")
	flag.StringVar(&o.Repo, "repo", "", "the chart repository, to resolve a target that is a range")
	flag.StringVar(&o.Chart, "chart", "", "the chart, to resolve a target that is a range")
	flag.StringVar(&o.Namespace, "namespace", "vela-system", "where the migrations ConfigMaps and the record are")
	flag.StringVar(&params, "params", "{}", "the addon's migration parameter, as JSON")
	flag.StringVar(&extra, "context", "{}", "more context for every step, as a JSON object")
	flag.StringVar(&defaults, "defaults", "{}", "record keys to set where the record has none, once the phase succeeds, as a JSON object of strings")
	flag.DurationVar(&o.Timeout, "timeout", migrate.DefaultTimeout, "give up after this long, retries included")
	flag.Parse()
	o.Phase = migrate.Phase(phase)
	checks := o.Phase == migrate.PhaseGuard || o.Phase == migrate.PhaseVerify
	if o.Addon == "" || (o.Target == "" && !checks) || (o.Phase != migrate.PhasePre && o.Phase != migrate.PhasePost && !checks) {
		fmt.Fprintln(os.Stderr, "migrate: -addon, -phase pre|post|guard|verify and, but for guard and verify, -target are required")
		os.Exit(2)
	}
	if err := json.Unmarshal([]byte(params), &o.Params); err != nil {
		fmt.Fprintln(os.Stderr, "migrate: -params:", err)
		os.Exit(2)
	}
	if err := json.Unmarshal([]byte(extra), &o.Context); err != nil {
		fmt.Fprintln(os.Stderr, "migrate: -context:", err)
		os.Exit(2)
	}

	if err := json.Unmarshal([]byte(defaults), &o.Defaults); err != nil {
		fmt.Fprintln(os.Stderr, "migrate: -defaults:", err)
		os.Exit(2)
	}

	providers.EnableExternalPackageForDefaultCompiler = false
	cli, err := client.New(ctrl.GetConfigOrDie(), client.Options{Scheme: clientgoscheme.Scheme})
	if err != nil {
		fmt.Fprintln(os.Stderr, "migrate:", err)
		os.Exit(1)
	}
	if err := migrate.Run(context.Background(), cli, o); err != nil {
		fmt.Fprintln(os.Stderr, "migrate:", err)
		os.Exit(1)
	}
}
