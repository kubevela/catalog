package main

import (
	"os"
	"path/filepath"
	"sort"
	"strings"

	pkgaddon "github.com/oam-dev/kubevela/pkg/addon"
	"k8s.io/apimachinery/pkg/apis/meta/v1/unstructured"
)

// readCrates reads the crates the addon ships under crates/ as KubeVela reads them when it installs the addon: each
// crate's name from its _crate.cue, each line's definitions and requirements. A definition that doesn't load is
// kept, with the reason; an addon whose crates don't load is an error, as vela addon enable refuses it.
func (a *Addon) readCrates(dir string) error {
	if _, err := os.Stat(filepath.Join(dir, pkgaddon.CratesDirName)); os.IsNotExist(err) {
		return nil
	}
	pkg, err := pkgaddon.LoadLocalInstallPackage(a.Meta.Name, dir)
	if err != nil {
		return err
	}
	crates := pkg.InlineCrates
	sort.Slice(crates, func(i, j int) bool { return crates[i].Name < crates[j].Name })
	for _, c := range crates {
		versions := make([]string, 0, len(c.Lines))
		for v := range c.Lines {
			versions = append(versions, v)
		}
		sort.Strings(versions)
		for _, v := range versions {
			l := c.Lines[v]
			line := CrateLine{
				Crate: c.Name, APIVersion: v,
				Vela: l.Requirements.Vela, Kubernetes: l.Requirements.Kubernetes, FeatureGates: l.Requirements.FeatureGates,
				Placement: l.Placement,
			}
			if l.Condition != nil {
				line.Enabled = lineEnabled(dir, c.Name, v)
			}
			a.Lines = append(a.Lines, line)
			for _, obj := range l.Definitions {
				d, err := definitionOf(unstructured.Unstructured{Object: obj})
				if err != nil {
					d = Definition{Err: err}
				}
				short := (&unstructured.Unstructured{Object: obj}).GetName()
				d.Crate, d.APIVersion = c.Name, v
				d.Name = c.Name + "-" + v + "-" + short
				d.File = d.Name
				a.Definitions = append(a.Definitions, d)
			}
		}
	}
	// The definition files' metadata is checked as written, as for definitions/.
	files, _ := filepath.Glob(filepath.Join(dir, pkgaddon.CratesDirName, "*", "*", "definitions", "*.cue"))
	sort.Strings(files)
	for _, f := range files {
		if strings.HasSuffix(f, "_test.cue") {
			continue
		}
		src, err := os.ReadFile(f) // #nosec G304
		if err != nil {
			return err
		}
		rel, _ := filepath.Rel(dir, f)
		if err := metadataLines(filepath.ToSlash(rel), src); err != nil {
			return err
		}
	}
	return nil
}
