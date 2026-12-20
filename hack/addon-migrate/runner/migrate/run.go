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

package migrate

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"sync"
	"time"

	oamv1alpha1 "github.com/kubevela/pkg/apis/oam/v1alpha1"
	monitorContext "github.com/kubevela/pkg/monitor/context"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/runtime"
	"sigs.k8s.io/controller-runtime/pkg/client"

	"github.com/kubevela/workflow/api/v1alpha1"
	wfContext "github.com/kubevela/workflow/pkg/context"
	"github.com/kubevela/workflow/pkg/executor"
	"github.com/kubevela/workflow/pkg/generator"
	providertypes "github.com/kubevela/workflow/pkg/providers/types"
	"github.com/kubevela/workflow/pkg/types"
)

// Options are one run's inputs.
type Options struct {
	// Namespace holds the migrations ConfigMaps and the record.
	Namespace string
	Addon     string
	Phase     Phase
	// Target is the version being installed, or a range resolved from Repo's index for Chart.
	Target      string
	Repo, Chart string
	HTTP        *http.Client
	Params      Params
	// Context is passed to every step's template as context, beside addon, phase, from and to.
	Context map[string]interface{}
	// Defaults are record keys written once the phase succeeds, each only where the record has none, so a value a
	// migration wrote stays: the release an addon names, unless a takeover found another.
	Defaults map[string]string
	// Timeout bounds the whole run, retries included; zero is DefaultTimeout.
	Timeout time.Duration
	// Out takes the plan and what a range resolved to; nil discards them.
	Out io.Writer
}

// DefaultTimeout bounds a run whose Options set no Timeout.
const DefaultTimeout = 10 * time.Minute

// detectOutput is the step output a detect entry's version is read back from.
const detectOutput = "version"

// Run works out the version that runs, plans the phase's guards and migrations for the move to the target, runs them
// as one workflow and records what ran. A guard's refusal, or a step still failing at the timeout, fails the run and
// records nothing. The steps read and write through cli. The workflow context is kept in memory while Run runs, as
// its WorkflowRuns exist only in this process, and the storage mode is set back as it was once the last Run under way
// returns.
func Run(ctx context.Context, cli client.Client, o Options) error {
	if o.Phase != PhasePre && o.Phase != PhasePost && !o.Phase.checks() {
		return fmt.Errorf("phase %q: want pre, post, guard or verify", o.Phase)
	}
	if o.Out == nil {
		o.Out = io.Discard
	}
	if o.Timeout <= 0 {
		o.Timeout = DefaultTimeout
	}
	defer keepInMemory()()
	ctx, cancel := context.WithTimeout(providertypes.WithKubeClient(ctx, cli), o.Timeout)
	defer cancel()
	if o.Phase.checks() {
		return o.guard(ctx, cli)
	}

	for k := range o.Defaults {
		if owned(k) {
			return fmt.Errorf("default %s: the runner owns that record key", k)
		}
	}
	entries, err := Load(ctx, cli, o.Namespace, o.Addon, o.Params.Attach)
	if err != nil {
		return err
	}
	if err := checkParams(o.Addon, o.Params, entries); err != nil {
		return err
	}
	recordName := RecordName(o.Addon)
	rec, err := ReadRecord(ctx, cli, o.Namespace, recordName)
	if err != nil {
		return err
	}
	if o.Target, err = o.resolve(ctx, rec); err != nil {
		return err
	}
	to, err := ParseVersion(o.Target)
	if err != nil {
		return fmt.Errorf("the target: %w", err)
	}

	// A post phase follows pre for its target, or repeats one already complete.
	if o.Phase == PhasePost && rec.Pending != o.Target {
		if rec.Pending != "" {
			return fmt.Errorf("the pre phase ran for %s, not %s: run pre for %s first", rec.Pending, o.Target, o.Target)
		}
		if rec.ChartVersion != o.Target {
			return fmt.Errorf("the pre phase hasn't run for %s: run pre for %s first", o.Target, o.Target)
		}
	}

	from := rec.ChartVersion
	switch {
	case o.Phase == PhasePost && rec.Pending == o.Target:
		from = rec.PendingFrom
	case o.Phase == PhasePre:
		detected, err := o.detect(ctx, cli, entries)
		if err != nil {
			return err
		}
		if detected != "" {
			from = detected
		}
	}
	sel := Selection{Phase: o.Phase, To: to, Params: o.Params, Ran: rec.ran()}
	if from != "" {
		v, err := ParseVersion(from)
		if err != nil {
			return fmt.Errorf("the version that runs: %w", err)
		}
		sel.From = &v
	}
	plan, err := Plan(entries, sel)
	if err != nil {
		return err
	}
	_, _ = fmt.Fprintf(o.Out, "%s %s: %s to %s: %s\n", o.Addon, o.Phase, orNone(from), o.Target, orNone(describe(plan)))

	if len(plan) > 0 {
		if _, err := o.execute(ctx, cli, fmt.Sprintf("%s-migrate-%s", o.Addon, o.Phase), plan, nil, from, names(plan)); err != nil {
			return err
		}
	}

	now := time.Now().UTC().Format(time.RFC3339)
	for _, e := range plan {
		if e.Kind != KindMigration {
			continue
		}
		ran := Ran{At: now, From: from, To: o.Target}
		rec.Migrations[e.Name] = ran
		if e.Replaces != "" {
			rec.Migrations[e.Replaces] = ran
		}
	}
	if o.Phase == PhasePre {
		rec.Pending, rec.PendingFrom = o.Target, from
	} else {
		rec.ChartVersion, rec.Pending, rec.PendingFrom = o.Target, "", ""
	}
	if err := rec.write(ctx, cli, o.Namespace, recordName); err != nil {
		return err
	}
	return writeDefaults(ctx, cli, o.Namespace, recordName, o.Defaults)
}

// guard runs the guards of the guard or verify phase. It reads no record and detects nothing, as it runs on a first
// install too, and with an account that may only read, it writes nothing either.
func (o Options) guard(ctx context.Context, cli client.Client) error {
	entries, err := Load(ctx, cli, o.Namespace, o.Addon, nil)
	if err != nil {
		return err
	}
	plan, err := Plan(entries, Selection{Phase: o.Phase})
	if err != nil {
		return err
	}
	_, _ = fmt.Fprintf(o.Out, "%s %s: %s\n", o.Addon, o.Phase, orNone(describe(plan)))
	if len(plan) == 0 {
		return nil
	}
	_, err = o.execute(ctx, cli, fmt.Sprintf("%s-migrate-%s", o.Addon, o.Phase), plan, nil, "", names(plan))
	return err
}

// inMemory counts the Runs under way, as the storage mode is one setting for the whole process.
var inMemory struct {
	sync.Mutex
	runs int
	was  bool
}

// keepInMemory keeps the workflow context in memory until the returned func has been called once for each call.
func keepInMemory() (release func()) {
	inMemory.Lock()
	defer inMemory.Unlock()
	if inMemory.runs == 0 {
		inMemory.was = wfContext.EnableInMemoryContext
		wfContext.EnableInMemoryContext = true
	}
	inMemory.runs++
	return func() {
		inMemory.Lock()
		defer inMemory.Unlock()
		if inMemory.runs--; inMemory.runs == 0 {
			wfContext.EnableInMemoryContext = inMemory.was
		}
	}
}

// checkParams refuses a parameter for an entry none of the loaded ConfigMaps has, such as a misspelt name, which
// would otherwise leave the entry it meant as it is.
func checkParams(addon string, p Params, entries []Entry) error {
	known := map[string]bool{}
	for _, e := range entries {
		known[e.Name] = true
	}
	for _, k := range sortedKeys(p.Entries) {
		if !known[k] {
			return fmt.Errorf("migration parameter %s: %s has no entry by that name; it has %s", k, addon, describe(entries))
		}
	}
	return nil
}

// resolve turns a range into the version it installs. The post phase takes the one pre resolved, since a chart
// published between the two would resolve differently.
func (o Options) resolve(ctx context.Context, rec Record) (string, error) {
	if exactRE.MatchString(o.Target) {
		return o.Target, nil
	}
	if o.Phase == PhasePost && rec.Pending != "" {
		return rec.Pending, nil
	}
	if o.Repo == "" || o.Chart == "" {
		return "", fmt.Errorf("version %s is a range: -repo and -chart name the chart to resolve it from", o.Target)
	}
	hc := o.HTTP
	if hc == nil {
		hc = &http.Client{Timeout: time.Minute}
	}
	v, err := Resolve(ctx, hc, o.Repo, o.Chart, o.Target)
	if err != nil {
		return "", err
	}
	_, _ = fmt.Fprintf(o.Out, "%s: %s resolves to %s\n", o.Addon, o.Target, v)
	return v, nil
}

// detect runs the detect entries and returns the first version one reports.
func (o Options) detect(ctx context.Context, cli client.Client, entries []Entry) (string, error) {
	var detects []Entry
	for _, e := range entries {
		if e.Kind == KindDetect {
			detects = append(detects, e)
		}
	}
	if len(detects) == 0 {
		return "", nil
	}
	outputs := map[string]string{}
	for _, e := range detects {
		outputs[e.Name] = e.Name + "-" + detectOutput
	}
	instance, err := o.execute(ctx, cli, o.Addon+"-detect", detects, outputs, "", nil)
	if err != nil {
		return "", err
	}
	wctx, err := wfContext.LoadContext(ctx, instance.Namespace, instance.Name, instance.Status.ContextBackend.Name)
	if err != nil {
		return "", err
	}
	for _, e := range detects {
		v, err := wctx.GetVar(outputs[e.Name])
		if err != nil {
			continue
		}
		if s, err := v.String(); err == nil && s != "" {
			return s, nil
		}
	}
	return "", nil
}

// execute runs the entries as the steps of one workflow, in order, until it ends or the context is done.
// Every step gets addon, phase, from, to and planned (the names of the entries in the plan) as context.
func (o Options) execute(ctx context.Context, cli client.Client, name string, entries []Entry, outputs map[string]string, from string, planned []string) (*types.WorkflowInstance, error) {
	templates := map[string]string{}
	steps := make([]oamv1alpha1.WorkflowStep, 0, len(entries))
	for _, e := range entries {
		templates[e.Name] = e.Template
		// A template's parameter is always empty: the addon's parameter holds only a switch per migration.
		step := oamv1alpha1.WorkflowStep{WorkflowStepBase: oamv1alpha1.WorkflowStepBase{
			Name: e.Name, Type: e.Name, Properties: &runtime.RawExtension{Raw: []byte("{}")},
		}}
		if out, ok := outputs[e.Name]; ok {
			step.Outputs = oamv1alpha1.StepOutputs{{Name: out, ValueFrom: detectOutput}}
		}
		steps = append(steps, step)
	}
	data := map[string]interface{}{}
	for k, v := range o.Context {
		data[k] = v
	}
	if planned == nil {
		planned = []string{}
	}
	data["addon"], data["phase"], data["from"], data["to"], data["planned"] = o.Addon, string(o.Phase), from, o.Target, planned
	contextRaw, err := json.Marshal(data)
	if err != nil {
		return nil, err
	}
	wr := &v1alpha1.WorkflowRun{
		ObjectMeta: metav1.ObjectMeta{Name: name, Namespace: o.Namespace},
		Spec: v1alpha1.WorkflowRunSpec{
			Context:      &runtime.RawExtension{Raw: contextRaw},
			WorkflowSpec: &oamv1alpha1.WorkflowSpec{Steps: steps},
		},
	}
	logCtx := monitorContext.NewTraceContext(ctx, name)
	instance, err := generator.GenerateWorkflowInstance(ctx, cli, wr)
	if err != nil {
		return nil, fmt.Errorf("building workflow %s: %w", name, err)
	}
	ex := executor.New(instance, executor.WithStatusPatcher(func(context.Context, *v1alpha1.WorkflowRunStatus, bool) error { return nil }))
	for {
		// Built for each attempt, as the controller builds them each reconcile: a runner reused repeats its first reads.
		runners, err := generator.GenerateRunners(logCtx, instance, types.StepGeneratorOptions{TemplateLoader: mapLoader(templates)})
		if err != nil {
			return nil, fmt.Errorf("building workflow %s: %w", name, err)
		}
		state, err := ex.ExecuteRunners(logCtx, runners)
		if err != nil {
			return nil, fmt.Errorf("running workflow %s: %w", name, err)
		}
		switch state {
		case v1alpha1.WorkflowStateSucceeded:
			return instance, nil
		case v1alpha1.WorkflowStateFailed, v1alpha1.WorkflowStateTerminated:
			return nil, refusal(instance)
		case v1alpha1.WorkflowStateSuspending:
			return nil, fmt.Errorf("workflow %s suspended, and nothing here resumes it", name)
		}
		wait := ex.GetBackoffWaitTime()
		if wait <= 0 {
			wait = time.Second
		}
		select {
		case <-ctx.Done():
			return nil, fmt.Errorf("gave up after %s: %s", o.Timeout, lastFailure(instance))
		case <-time.After(wait):
		}
	}
}

// refusal names the step that ended the run, with its message.
func refusal(instance *types.WorkflowInstance) error {
	for _, s := range instance.Status.Steps {
		if s.Phase == v1alpha1.WorkflowStepPhaseFailed {
			return fmt.Errorf("%s refused: %s", s.Name, s.Message)
		}
	}
	return fmt.Errorf("workflow %s %s", instance.Name, instance.Status.Message)
}

func lastFailure(instance *types.WorkflowInstance) string {
	for _, s := range instance.Status.Steps {
		if s.Phase != v1alpha1.WorkflowStepPhaseSucceeded {
			if s.Message != "" {
				return fmt.Sprintf("step %s: %s", s.Name, s.Message)
			}
			return fmt.Sprintf("step %s is %s", s.Name, s.Phase)
		}
	}
	return "no step finished"
}

func names(es []Entry) []string {
	out := make([]string, 0, len(es))
	for _, e := range es {
		out = append(out, e.Name)
	}
	return out
}

func orNone(s string) string {
	if s == "" {
		return "none"
	}
	return s
}

type mapLoader map[string]string

func (m mapLoader) LoadTemplate(_ context.Context, name string) (string, error) {
	t, ok := m[name]
	if !ok {
		return "", fmt.Errorf("no template for step type %s", name)
	}
	return t, nil
}
