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

	corev1 "k8s.io/api/core/v1"
	"k8s.io/apimachinery/pkg/types"
	"sigs.k8s.io/controller-runtime/pkg/client"
	"sigs.k8s.io/yaml"
)

// Record keys the runner owns in the record ConfigMap; any other key is left as it is.
const (
	keyChartVersion = "chartVersion"
	keyPending      = "pending"
	keyPendingFrom  = "pendingFrom"
	keyMigrations   = "migrations"
)

func owned(key string) bool {
	switch key {
	case keyChartVersion, keyPending, keyPendingFrom, keyMigrations:
		return true
	}
	return false
}

// Ran is one migration's run, as recorded.
type Ran struct {
	At   string `json:"at"`
	From string `json:"from,omitempty"`
	To   string `json:"to"`
}

// Record is what the record ConfigMap says has happened on this cluster.
type Record struct {
	// ChartVersion is the version the last completed upgrade moved to.
	ChartVersion string
	// Pending is the version an upgrade has passed its pre phase for, and PendingFrom the version it started from.
	Pending, PendingFrom string
	Migrations           map[string]Ran
}

// RecordName is the name of an addon's record ConfigMap.
func RecordName(addon string) string { return addon + "-migrate" }

// ReadRecord reads the record ConfigMap.
func ReadRecord(ctx context.Context, cli client.Reader, namespace, name string) (Record, error) {
	cm := &corev1.ConfigMap{}
	if err := cli.Get(ctx, client.ObjectKey{Namespace: namespace, Name: name}, cm); err != nil {
		return Record{}, fmt.Errorf("the record, ConfigMap %s/%s: %w", namespace, name, err)
	}
	r := Record{
		ChartVersion: cm.Data[keyChartVersion],
		Pending:      cm.Data[keyPending],
		PendingFrom:  cm.Data[keyPendingFrom],
		Migrations:   map[string]Ran{},
	}
	if s := cm.Data[keyMigrations]; s != "" {
		if err := yaml.Unmarshal([]byte(s), &r.Migrations); err != nil {
			return Record{}, fmt.Errorf("the record, ConfigMap %s/%s: %s: %w", namespace, name, keyMigrations, err)
		}
	}
	return r, nil
}

func (r Record) ran() map[string]bool {
	out := map[string]bool{}
	for k := range r.Migrations {
		out[k] = true
	}
	return out
}

// write merges the record's own keys into the ConfigMap; an empty string removes a key.
func (r Record) write(ctx context.Context, cli client.Client, namespace, name string) error {
	data := map[string]interface{}{}
	for k, v := range map[string]string{keyChartVersion: r.ChartVersion, keyPending: r.Pending, keyPendingFrom: r.PendingFrom} {
		if v == "" {
			data[k] = nil
		} else {
			data[k] = v
		}
	}
	data[keyMigrations] = nil
	if len(r.Migrations) > 0 {
		b, err := yaml.Marshal(r.Migrations)
		if err != nil {
			return err
		}
		data[keyMigrations] = string(b)
	}
	patch, err := json.Marshal(map[string]interface{}{"data": data})
	if err != nil {
		return err
	}
	cm := &corev1.ConfigMap{}
	cm.Namespace, cm.Name = namespace, name
	if err := cli.Patch(ctx, cm, client.RawPatch(types.MergePatchType, patch)); err != nil {
		return fmt.Errorf("writing the record, ConfigMap %s/%s: %w", namespace, name, err)
	}
	return nil
}

// writeDefaults sets each key the record ConfigMap has no value for, reading it afresh so what the phase's
// migrations wrote is kept.
func writeDefaults(ctx context.Context, cli client.Client, namespace, name string, defaults map[string]string) error {
	if len(defaults) == 0 {
		return nil
	}
	cm := &corev1.ConfigMap{}
	if err := cli.Get(ctx, client.ObjectKey{Namespace: namespace, Name: name}, cm); err != nil {
		return fmt.Errorf("the record, ConfigMap %s/%s: %w", namespace, name, err)
	}
	data := map[string]string{}
	for k, v := range defaults {
		if cm.Data[k] == "" {
			data[k] = v
		}
	}
	if len(data) == 0 {
		return nil
	}
	patch, err := json.Marshal(map[string]interface{}{"data": data})
	if err != nil {
		return err
	}
	if err := cli.Patch(ctx, cm, client.RawPatch(types.MergePatchType, patch)); err != nil {
		return fmt.Errorf("writing defaults to the record, ConfigMap %s/%s: %w", namespace, name, err)
	}
	return nil
}
