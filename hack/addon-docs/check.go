package main

import (
	"os"
	"path/filepath"
	"sort"
	"strings"
)

// checkConditions checks every addon in repo's addons/ and experimental/addons/ working tree for definition files
// whose condition lines aren't set together, or whose metadata the docs show isn't valid. It returns one line per problem, naming the file from the repo root, and
// how many addons it checked.
func checkConditions(repo string) (problems []string, checked int) {
	var addons []string
	for _, root := range []string{"addons", filepath.Join("experimental", "addons")} {
		dirs, _ := filepath.Glob(filepath.Join(repo, root, "*"))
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
		for _, f := range files {
			if strings.HasSuffix(f, "_test.cue") {
				continue
			}
			src, err := os.ReadFile(f) // #nosec G304
			if err != nil {
				problems = append(problems, filepath.ToSlash(f)+": "+err.Error())
				continue
			}
			rel, _ := filepath.Rel(dir, f)
			for _, check := range []func(string, []byte) error{conditionLines, metadataLines} {
				if err := check(filepath.ToSlash(rel), src); err != nil {
					problems = append(problems, filepath.ToSlash(addon)+"/"+err.Error())
				}
			}
		}
	}
	return problems, checked
}
