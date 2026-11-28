package main

import (
	"net/url"
	"os"
	"path/filepath"
	"regexp"
	"testing"

	"sigs.k8s.io/yaml"
)

// Each feedback link names an issue form that exists, applies its label and issue type, and has the fields the
// link fills in.
func TestIssueLinksUseTheirForms(t *testing.T) {
	p := Page{Name: "sample", Release: &Release{Version: "1.2.3"}}
	for form, want := range map[string][2]string{"addon-bug.yml": {"type/bug", "Bug"}, "addon-enhancement.yml": {"type/feature", "Feature"}} {
		label, kind := want[0], want[1]
		link := issueLink("x", p, form)
		raw := regexp.MustCompile(`\((https://[^)]+)\)`).FindStringSubmatch(link)[1]
		u, err := url.Parse(raw)
		if err != nil {
			t.Fatal(err)
		}
		q := u.Query()
		if q.Get("template") != form || q.Get("addon") != "sample" || q.Get("version") != "1.2.3" {
			t.Errorf("%s: link query is %v", form, q)
		}

		data, err := os.ReadFile(filepath.Join("..", "..", ".github", "ISSUE_TEMPLATE", form))
		if err != nil {
			t.Fatal(err)
		}
		var f struct {
			Labels []string `json:"labels"`
			Type   string   `json:"type"`
			Body   []struct {
				ID string `json:"id"`
			} `json:"body"`
		}
		if err := yaml.Unmarshal(data, &f); err != nil {
			t.Fatalf("%s: %v", form, err)
		}
		if len(f.Labels) != 1 || f.Labels[0] != label {
			t.Errorf("%s: labels %v, want [%s]", form, f.Labels, label)
		}
		if f.Type != kind {
			t.Errorf("%s: type %q, want %q", form, f.Type, kind)
		}
		ids := map[string]bool{}
		for _, b := range f.Body {
			ids[b.ID] = true
		}
		for k := range q {
			if k != "template" && k != "title" && !ids[k] {
				t.Errorf("%s: the link fills %q, which the form has no field for", form, k)
			}
		}
	}
}
