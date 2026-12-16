package main

import (
	"os"
	"path/filepath"
	"sort"
	"strings"
)

// checkConditions checks every addon in repo's addons/ and experimental/addons/ working tree for definition files
// whose condition lines aren't set together or whose metadata the docs show isn't valid, and for anything else the
// generator would refuse the addon for, such as a docs/definitions/ file naming no definition. It returns one line per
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
		for _, pattern := range []string{"definitions/*.cue", "conditional/*.cue", "variants/*/*/*.cue", "crates/*/*/definitions/*.cue"} {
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
	}
	if checked == 0 {
		problems = append(problems, repo+": no addons found")
	}
	return problems, checked
}
