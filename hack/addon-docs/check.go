package main

import (
	"context"
	"os"
	"path/filepath"
	"sort"
	"strings"

	pkgaddon "github.com/oam-dev/kubevela/pkg/addon"
)

// checkConditions checks every addon in repo's addons/ and experimental/addons/ working tree for definition files
// whose condition lines aren't set together or whose metadata the docs show isn't valid, and for anything else the
// generator would refuse the addon for, such as a docs/definitions/ file naming no definition, and lints metadata.cue
// as KubeVela does. It returns one line per
// problem, naming the file from the repo root, and how many addons it checked.
func checkConditions(repo string) (problems []string, checked int) {
	if fi, err := os.Stat(filepath.Join(repo, "addons")); err != nil || !fi.IsDir() {
		return []string{repo + ": not a catalog checkout, it has no addons/"}, 0
	}
	var addons []string
	for _, root := range []string{"addons", filepath.Join("experimental", "addons")} {
		dirs, err := filepath.Glob(filepath.Join(repo, root, "*"))
		if err != nil {
			problems = append(problems, root+": "+err.Error())
		}
		for _, d := range dirs {
			if fi, err := os.Stat(d); err == nil && fi.IsDir() {
				addons = append(addons, d)
			}
		}
	}
	sort.Strings(addons)
	for _, dir := range addons {
		checked++
		var files []string
		for _, pattern := range []string{"definitions/*.cue", "conditional/*.cue", "variants/*/*/*.cue"} {
			m, _ := filepath.Glob(filepath.Join(dir, pattern))
			files = append(files, m...)
		}
		sort.Strings(files)
		addon, _ := filepath.Rel(repo, dir)
		addon = filepath.ToSlash(addon)
		before := len(problems)
		for _, f := range files {
			if strings.HasSuffix(f, "_test.cue") {
				continue
			}
			rel, _ := filepath.Rel(dir, f)
			src, err := os.ReadFile(f) // #nosec G304
			if err != nil {
				problems = append(problems, addon+"/"+filepath.ToSlash(rel)+": "+err.Error())
				continue
			}
			for _, check := range []func(string, []byte) error{conditionLines, metadataLines} {
				if err := check(filepath.ToSlash(rel), src); err != nil {
					problems = append(problems, addon+"/"+err.Error())
				}
			}
		}
		if len(problems) == before {
			if _, err := LoadAddon(dir); err != nil {
				problems = append(problems, addon+"/"+err.Error())
			}
		}
		if len(problems) == before {
			problems = append(problems, lintConditions(addon, dir)...)
		}
	}
	if checked == 0 {
		problems = append(problems, repo+": no addons found")
	}
	return problems, checked
}

// lintConditions is KubeVela's lint of an addon with metadata.cue, as vela def test and vela addon package run it: one
// line per error, naming the file the finding is in. Warnings don't fail the check.
func lintConditions(addon, dir string) []string {
	if _, err := os.Stat(filepath.Join(dir, pkgaddon.MetadataCUEFileName)); err != nil {
		return nil
	}
	pkg, err := pkgaddon.LoadLocalInstallPackage(filepath.Base(dir), dir)
	if err != nil {
		return []string{addon + ": " + err.Error()}
	}
	findings, err := pkgaddon.LintAddon(context.Background(), pkg)
	if err != nil {
		return []string{addon + ": " + err.Error()}
	}
	var out []string
	for _, f := range findings {
		if f.Severity != pkgaddon.LintError {
			continue
		}
		file, path := pkgaddon.MetadataCUEFileName, f.Path
		if name, rest, ok := strings.Cut(f.Path, ": "); ok && strings.Contains(name, ".") {
			file, path = name, rest
		}
		out = append(out, addon+"/"+file+": "+path+": "+f.Message)
	}
	return out
}
