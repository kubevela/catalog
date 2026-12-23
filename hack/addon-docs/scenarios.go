package main

import (
	"fmt"
	"strings"
)

// scenariosSection is what the addon installs always and in each visible scenario, with each hidden scenario folded
// into the visible one it narrows, or into always. Nil without metadata.cue scenarios.
func scenariosSection(a *Addon) []string {
	c := a.Conditions
	if c == nil || len(c.Scenarios) == 0 {
		return nil
	}
	b := lines{"\n## What it installs\n"}
	var always, alwaysNeeds []string
	for _, g := range a.DefinitionGroups() {
		if d := g[0]; d.When == "" {
			always = append(always, "`"+d.Type()+"`")
		}
	}
	for _, d := range a.Meta.Dependencies {
		alwaysNeeds = append(alwaysNeeds, addonLink(d.Name, d.Version))
	}
	for _, l := range a.Lines {
		if c.lineScenario(l.Crate+"/"+l.APIVersion) == "" {
			alwaysNeeds = append(alwaysNeeds, requirementNeeds(l.Vela, l.Kubernetes, l.FeatureGates)...)
		}
	}
	line := "**Always:** "
	switch {
	case len(always) > 0 && len(alwaysNeeds) > 0:
		line += joinAnd(always) + ". " + sentence("Needs", alwaysNeeds)
	case len(always) > 0:
		line += joinAnd(always) + "."
	case len(alwaysNeeds) > 0:
		line += sentence("needs", alwaysNeeds)
	default:
		line += "no definitions and no other addons; the scenarios below add them."
	}
	b.add(line + "\n")
	for _, h := range c.Scenarios {
		if h.Hidden && c.parent(h) == nil {
			b.add(folded(a, h)...)
		}
	}
	for _, s := range c.Scenarios {
		if s.Hidden {
			continue
		}
		b.add("### " + esc(s.Label) + "\n")
		var para []string
		if s.Description != "" {
			para = append(para, esc(capitalise(strings.TrimRight(s.Description, ".")))+".")
		}
		if len(s.Example) > 0 {
			para = append(para, "For example, `"+strings.Join(s.Example, " ")+"`.")
		}
		installs, needs := contributes(a, s.Name)
		if len(installs) > 0 {
			para = append(para, sentence("Installs", installs))
		}
		if len(needs) > 0 {
			para = append(para, sentence("Needs", needs))
		}
		if len(para) > 0 {
			b.add(strings.Join(para, " ") + "\n")
		}
		for _, h := range c.Scenarios {
			if h.Hidden {
				if p := c.parent(h); p != nil && p.Name == s.Name {
					b.add(folded(a, h)...)
				}
			}
		}
	}
	return b
}

// folded is a hidden scenario as one line under the scenario it narrows: its label, then what it adds.
func folded(a *Addon, h Scenario) []string {
	installs, needs := contributes(a, h.Name)
	var parts []string
	if len(installs) > 0 {
		parts = append(parts, "it installs "+strings.Join(installs, ", "))
	}
	if len(needs) > 0 {
		parts = append(parts, "it needs "+joinAnd(needs))
	}
	if len(parts) == 0 {
		return nil
	}
	return []string{esc(capitalise(h.Label)) + ", " + strings.Join(parts, ", and ") + ".\n"}
}

// contributes is what a scenario adds: the definitions it installs, by type, and the addons, versions and feature
// gates it needs.
func contributes(a *Addon, scenario string) (installs, needs []string) {
	c := a.Conditions
	for _, g := range a.DefinitionGroups() {
		for _, d := range g {
			if c.definitionScenario(d) == scenario {
				installs = append(installs, "`"+d.Type()+"`")
				break
			}
		}
	}
	for _, d := range c.Dependencies {
		if d.Scenario == scenario {
			needs = append(needs, addonLink(d.Name, d.Version))
		}
	}
	for _, r := range c.Requirements {
		if r.Scenario == scenario {
			needs = append(needs, requirementNeeds(r.Vela, r.Kubernetes, r.FeatureGates)...)
		}
	}
	for _, l := range a.Lines {
		if c.lineScenario(l.Crate+"/"+l.APIVersion) == scenario {
			needs = append(needs, requirementNeeds(l.Vela, l.Kubernetes, l.FeatureGates)...)
		}
	}
	return installs, needs
}

// requirementNeeds is a version floor and feature gates as the needs a sentence lists.
func requirementNeeds(vela, kubernetes string, featureGates []string) []string {
	var needs []string
	if kubernetes != "" {
		needs = append(needs, "Kubernetes `"+kubernetes+"`")
	}
	if vela != "" {
		needs = append(needs, "KubeVela `"+vela+"`")
	}
	if len(featureGates) > 0 {
		gates := make([]string, len(featureGates))
		for i, g := range featureGates {
			gates[i] = "`" + g + "`"
		}
		noun := "feature gate"
		if len(gates) > 1 {
			noun += "s"
		}
		needs = append(needs, "the "+joinAnd(gates)+" "+noun+" on vela-core")
	}
	return needs
}

// addonLink is "the <name> addon", linked to its catalog page, with the version range it needs when there is one.
func addonLink(name, version string) string {
	link := fmt.Sprintf("the [%s](/addons/catalog/%s/) addon", name, name)
	if version != "" {
		link += " `" + version + "`"
	}
	return link
}

// sentence is verb and items as one sentence: "Installs `a`, `b` and `c`."
func sentence(verb string, items []string) string {
	return verb + " " + joinAnd(items) + "."
}

func joinAnd(items []string) string {
	if len(items) < 2 {
		return strings.Join(items, "")
	}
	return strings.Join(items[:len(items)-1], ", ") + " and " + items[len(items)-1]
}

// upgradingSection is how upgrades may move, from metadata.cue's upgrades. Nil without them.
func upgradingSection(a *Addon) []string {
	if a.Conditions == nil || a.Conditions.Upgrades == nil {
		return nil
	}
	u := a.Conditions.Upgrades
	compared := "the addon's version"
	if p := strings.TrimPrefix(u.Version, "parameter."); p != "" && p != u.Version {
		compared = "the `" + p + "` parameter"
	}
	b := lines{"\n## Upgrading\n"}
	intro := "Upgrades compare " + compared + ", and are checked before anything runs."
	if u.Chart != "" {
		intro += " Published versions are read from " + u.Chart + "."
	}
	b.add(intro + "\n")
	denied := u.denied()
	if len(denied) == 0 && len(u.Deny) == 0 {
		b.add("Every kind of upgrade is allowed.\n")
	} else if len(denied) > 0 {
		b.add("Refused unless a rule below allows it:\n")
		for _, d := range denied {
			b.add("- " + capitalise(d))
		}
	}
	rules := func(title string, rs []UpgradeRule) {
		if len(rs) == 0 {
			return
		}
		b.add("\n" + title + "\n")
		for _, r := range rs {
			item := fmt.Sprintf("- From `%s` to `%s`", r.From, r.To)
			if r.Name != "" {
				item = fmt.Sprintf("- `%s`, from `%s` to `%s`", r.Name, r.From, r.To)
			}
			if r.Reason != "" {
				item += ": " + esc(strings.TrimRight(r.Reason, ".")) + "."
			}
			b.add(item)
		}
	}
	rules("Allowed:", u.Allow)
	rules("Refused:", u.Deny)
	rules("Breaking, so an upgrade across one goes ahead only with `--acknowledge <name>`:", u.Breaking)
	return b
}
