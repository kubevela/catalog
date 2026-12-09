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
	"fmt"
	"io"
	"net/http"
	"net/url"
	"regexp"
	"strings"

	"github.com/Masterminds/semver/v3"
	"sigs.k8s.io/yaml"
)

var exactRE = regexp.MustCompile(`^v?\d+\.\d+\.\d+(-[0-9A-Za-z.-]+)?(\+[0-9A-Za-z.-]+)?$`)

// maxIndexBytes bounds the repository index Resolve reads, well above the largest public chart indexes.
var maxIndexBytes int64 = 64 << 20

// Resolve returns the chart version a target names: an exact version as it is, and a range as the newest version of
// the chart in the repository's index that it matches. Helm, Flux and Argo CD pick from a range the same way, with the
// same semver library, so this is the version they install.
func Resolve(ctx context.Context, hc *http.Client, repoURL, chart, target string) (string, error) {
	if exactRE.MatchString(target) {
		return target, nil
	}
	c, err := semver.NewConstraint(target)
	if err != nil {
		return "", fmt.Errorf("version %s is not a version or a range: %w", target, err)
	}
	if strings.HasPrefix(repoURL, "oci://") {
		return "", fmt.Errorf("version %s is a range, and %s is an OCI repository, which has no index to resolve it from", target, repoURL)
	}
	base, err := url.Parse(repoURL)
	if err != nil {
		// The parse error quotes the URL, credentials included, so neither is printed.
		return "", fmt.Errorf("repository URL for chart %s does not parse", chart)
	}
	index := base.JoinPath("index.yaml").String()
	// Errors name the repository with any password masked.
	shown := base.JoinPath("index.yaml").Redacted()
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, index, nil)
	if err != nil {
		return "", err
	}
	resp, err := hc.Do(req)
	if err != nil {
		return "", fmt.Errorf("reading %s: %w", shown, err)
	}
	defer func() { _ = resp.Body.Close() }()
	if resp.StatusCode != http.StatusOK {
		return "", fmt.Errorf("reading %s: %s", shown, resp.Status)
	}
	body, err := io.ReadAll(io.LimitReader(resp.Body, maxIndexBytes+1))
	if err != nil {
		return "", fmt.Errorf("reading %s: %w", shown, err)
	}
	if int64(len(body)) > maxIndexBytes {
		return "", fmt.Errorf("reading %s: the index is larger than %d bytes", shown, maxIndexBytes)
	}
	var idx struct {
		Entries map[string][]struct {
			Version string `json:"version"`
		} `json:"entries"`
	}
	if err := yaml.Unmarshal(body, &idx); err != nil {
		return "", fmt.Errorf("reading %s: %w", shown, err)
	}
	var best *semver.Version
	bestRaw := ""
	for _, e := range idx.Entries[chart] {
		v, err := semver.NewVersion(e.Version)
		if err != nil || !c.Check(v) {
			continue
		}
		if best == nil || v.GreaterThan(best) {
			best, bestRaw = v, e.Version
		}
	}
	if best == nil {
		return "", fmt.Errorf("no %s chart in %s matches %s", chart, base.Redacted(), target)
	}
	return bestRaw, nil
}
