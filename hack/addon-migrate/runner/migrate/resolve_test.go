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
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/stretchr/testify/require"
)

const repoIndex = `apiVersion: v1
entries:
  crossplane:
  - version: 2.5.0-rc.1
  - version: 2.5.0
  - version: 2.4.4
  - version: 2.10.1
  - version: 1.20.15
  other:
  - version: 9.0.0
`

func repo(t *testing.T) string {
	t.Helper()
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/stable/index.yaml" {
			http.NotFound(w, r)
			return
		}
		_, _ = w.Write([]byte(repoIndex))
	}))
	t.Cleanup(srv.Close)
	return srv.URL + "/stable/"
}

func TestResolve(t *testing.T) {
	ctx := context.Background()
	url := repo(t)
	for target, want := range map[string]string{
		"2.4.4":      "2.4.4",
		"v2.4.4":     "v2.4.4",
		"9.9.9":      "9.9.9",
		"^2":         "2.10.1",
		"~2.5.0":     "2.5.0",
		">=2.3 <2.6": "2.5.0",
		"1.x":        "1.20.15",
	} {
		got, err := Resolve(ctx, http.DefaultClient, url, "crossplane", target)
		require.NoError(t, err, target)
		require.Equal(t, want, got, target)
	}

	_, err := Resolve(ctx, http.DefaultClient, url, "crossplane", "^3")
	require.EqualError(t, err, "no crossplane chart in "+url+" matches ^3")
	_, err = Resolve(ctx, http.DefaultClient, url, "nope", "^1")
	require.EqualError(t, err, "no nope chart in "+url+" matches ^1")
	_, err = Resolve(ctx, http.DefaultClient, url, "crossplane", "latest")
	require.ErrorContains(t, err, `version latest is not a version or a range`)
	_, err = Resolve(ctx, http.DefaultClient, "oci://registry.example.com/charts", "crossplane", "^2")
	require.EqualError(t, err, "version ^2 is a range, and oci://registry.example.com/charts is an OCI repository, which has no index to resolve it from")
	_, err = Resolve(ctx, http.DefaultClient, "https://user:s3cret@exa mple.com/charts", "crossplane", "^2")
	require.EqualError(t, err, "repository URL for chart crossplane does not parse")
	_, err = Resolve(ctx, http.DefaultClient, strings.Replace(url, "://", "://user:s3cret@", 1)+"missing/", "crossplane", "^2")
	require.ErrorContains(t, err, "404")
	require.NotContains(t, err.Error(), "s3cret")
	_, err = Resolve(ctx, http.DefaultClient, url+"missing/", "crossplane", "^2")
	require.ErrorContains(t, err, "404")

	signed := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/stable/index.yaml" || r.URL.Query().Get("token") != "t" {
			http.NotFound(w, r)
			return
		}
		_, _ = w.Write([]byte(repoIndex))
	}))
	t.Cleanup(signed.Close)
	got, err := Resolve(ctx, http.DefaultClient, signed.URL+"/stable?token=t", "crossplane", "^2")
	require.NoError(t, err, "index.yaml joins the path, and the query is kept")
	require.Equal(t, "2.10.1", got)

	limit := maxIndexBytes
	t.Cleanup(func() { maxIndexBytes = limit })
	maxIndexBytes = int64(len(repoIndex) - 1)
	_, err = Resolve(ctx, http.DefaultClient, url, "crossplane", "^2")
	require.EqualError(t, err, fmt.Sprintf("reading %sindex.yaml: the index is larger than %d bytes", url, maxIndexBytes))
}
