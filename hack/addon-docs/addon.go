package main

import (
	"context"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"

	"cuelang.org/go/cue"
	"cuelang.org/go/cue/ast"
	"cuelang.org/go/cue/cuecontext"
	"cuelang.org/go/cue/format"
	"cuelang.org/go/cue/parser"
	"cuelang.org/go/cue/token"
	"k8s.io/apimachinery/pkg/apis/meta/v1/unstructured"
	"sigs.k8s.io/yaml"

	velacue "github.com/oam-dev/kubevela/pkg/cue"
	pkgdef "github.com/oam-dev/kubevela/pkg/definition"
	"github.com/oam-dev/kubevela/pkg/utils/common"
	"github.com/oam-dev/kubevela/pkg/workflow/providers"
)

// Metadata is the part of an addon's metadata.yaml the pages show.
type Metadata struct {
	Name         string   `json:"name"`
	Version      string   `json:"version"`
	Description  string   `json:"description"`
	Icon         string   `json:"icon"`
	URL          string   `json:"url"`
	Tags         []string `json:"tags"`
	Dependencies []struct {
		Name    string `json:"name"`
		Version string `json:"version"`
	} `json:"dependencies"`
	System struct {
		Vela       string `json:"vela"`
		Kubernetes string `json:"kubernetes"`
	} `json:"system"`
}

// readMetadata parses metadata.yaml. A field this tool doesn't know is fine; YAML that doesn't parse is an error.
func readMetadata(data []byte) (Metadata, error) {
	var m Metadata
	if err := yaml.Unmarshal(data, &m); err != nil {
		return m, fmt.Errorf("metadata.yaml: %w", err)
	}
	return m, nil
}

// Field is a parameter of an addon or a definition, with the fields nested in it.
type Field struct {
	Name      string
	Type      string
	Default   string
	Usage     string
	Required  bool
	Hidden    bool // +ui:hidden or +ignore: not for the person enabling the addon
	Immutable bool
	List      bool // a list of objects; Children are one element's fields
	Children  []*Field
}

// Definition is one file in an addon's definitions/, conditional/ or a crate line's definitions/.
type Definition struct {
	File string // its name without .cue
	Name string
	// When is the CUE expression over the addon's parameters it is installed under, from its metadata.cue scenario or
	// the file's "// +if <expr>" line; "" when it always is.
	When string
	// Label names the condition for readers ("Crossplane 2"), from its scenario's label or the file's
	// "// +if-label=<text>" line.
	Label string
	// Text states the condition for readers ("version >= 2.0.0, < 3.0.0"), from the file's "// +if-text=<text>" line.
	Text string
	Kind string // component, trait, policy or workflow-step
	// Deprecated and Hidden are the definition's deprecated and ui-hidden labels, which VelaUX honours too.
	Deprecated bool
	Hidden     bool
	// Alias and ExampleURL are its definition.oam.dev/alias and definition.oam.dev/example-url annotations.
	Alias       string
	ExampleURL  string
	Description string
	Fields      []*Field
	Err         error // why it doesn't load; its page says so
	// Crate and APIVersion are a crate-backed definition's crate and API line (KEP-2.20), from its attributes; "" for
	// any other definition.
	Crate      string
	APIVersion string
}

// Type is what an Application names the definition by: its name, or for a crate-backed definition, stored as
// <crate>-<apiVersion>-<name>, <crate>/<apiVersion>/<name> (KEP-2.20's Form 3).
func (d Definition) Type() string {
	if d.Crate == "" {
		return d.Name
	}
	return d.Crate + "/" + d.APIVersion + "/" + d.ShortName()
}

// ShortName is a crate-backed definition's name within its crate and API line.
func (d Definition) ShortName() string {
	return strings.TrimPrefix(d.Name, d.Crate+"-"+d.APIVersion+"-")
}

// Addon is an addon's files as the pages need them, read from its directory at one version.
type Addon struct {
	Meta        Metadata
	Params      []*Field // nil without parameter.cue
	HasParams   bool
	paramSrc    []byte // parameter.cue as written, to evaluate definitions' conditions against
	Definitions []Definition
	Readme      string
	Docs        map[string]string // docs/*.md by file name
	// DefinitionDocs is docs/definitions/<name>.md, by definition name: extra prose for that definition's page.
	DefinitionDocs map[string]string
	// Conditions is metadata.cue: what installs in which scenario, and how upgrades may move. Nil without one.
	Conditions *Conditions
}

// LoadAddon reads the addon in dir. A parameter.cue that doesn't compile is an error; a definition that doesn't
// load is kept, with the reason.
func LoadAddon(dir string) (*Addon, error) {
	a := &Addon{Docs: map[string]string{}, DefinitionDocs: map[string]string{}}
	meta, err := os.ReadFile(filepath.Join(dir, "metadata.yaml")) // #nosec G304
	if err != nil {
		return nil, err
	}
	if a.Meta, err = readMetadata(meta); err != nil {
		return nil, err
	}

	if src, err := os.ReadFile(filepath.Join(dir, "parameter.cue")); err == nil { // #nosec G304
		// Compiled as pkg/addon compiles it, with a plain CUE context.
		v := cuecontext.New().CompileBytes(src)
		if v.Err() != nil {
			return nil, fmt.Errorf("parameter.cue: %w", v.Err())
		}
		a.HasParams = true
		a.paramSrc = src
		a.Params = fields(v.LookupPath(cue.ParsePath("parameter")))
	}

	defs, _ := filepath.Glob(filepath.Join(dir, "definitions", "*.cue"))
	sort.Strings(defs)
	// conditional/ holds definitions installed only for some parameters (hack/addon-optional renders them into
	// resources/, each guarded by its "// +if" line). variants/ isn't read any more: a file there fails the addon.
	conditional, _ := filepath.Glob(filepath.Join(dir, "conditional", "*.cue"))
	sort.Strings(conditional)
	if err := noVariants(dir); err != nil {
		return nil, err
	}
	if a.Conditions, err = readConditions(dir, a.Meta.Name); err != nil {
		return nil, err
	}
	for _, f := range append(defs, conditional...) {
		if strings.HasSuffix(f, "_test.cue") {
			continue
		}
		d, err := loadDefinition(f)
		if err != nil {
			// The addon keeps its pages; this definition's says it doesn't load.
			file := strings.TrimSuffix(filepath.Base(f), ".cue")
			d = Definition{File: file, Name: file, Err: err}
		}
		if src, err := os.ReadFile(f); err == nil { // #nosec G304
			rel, _ := filepath.Rel(dir, f)
			if err := conditionLines(filepath.ToSlash(rel), src); err != nil {
				return nil, err
			}
			if err := metadataLines(filepath.ToSlash(rel), src); err != nil {
				return nil, err
			}
			if tag := ifTag(src); tag != "" {
				d.When = tag
			}
			d.Label = ifLabel(src)
			d.Text = ifText(src)
		}
		a.Definitions = append(a.Definitions, d)
	}
	// A crate's lines, crates/<crate>/<apiVersion>/definitions/<name>.cue, take their identity from the folders.
	lines, _ := filepath.Glob(filepath.Join(dir, "crates", "*", "*", "definitions", "*.cue"))
	sort.Strings(lines)
	for _, f := range lines {
		if strings.HasSuffix(f, "_test.cue") {
			continue
		}
		apiVersion := filepath.Base(filepath.Dir(filepath.Dir(f)))
		crate := filepath.Base(filepath.Dir(filepath.Dir(filepath.Dir(f))))
		name := crate + "-" + apiVersion + "-" + strings.TrimSuffix(filepath.Base(f), ".cue")
		d, err := loadDefinition(f)
		if err != nil {
			d = Definition{Err: err}
		}
		d.File, d.Name, d.Crate, d.APIVersion = name, name, crate, apiVersion
		if src, err := os.ReadFile(f); err == nil { // #nosec G304
			rel, _ := filepath.Rel(dir, f)
			if err := metadataLines(filepath.ToSlash(rel), src); err != nil {
				return nil, err
			}
		}
		a.Definitions = append(a.Definitions, d)
	}
	if c := a.Conditions; c != nil {
		for i, d := range a.Definitions {
			if s := c.scenario(c.definitionScenario(d)); s != nil && d.When == "" {
				a.Definitions[i].When, a.Definitions[i].Label = s.When, s.Label
			}
		}
	}

	extra, _ := filepath.Glob(filepath.Join(dir, "docs", "definitions", "*.md"))
	for _, f := range extra {
		name := strings.TrimSuffix(filepath.Base(f), ".md")
		if !a.hasDefinition(name) {
			return nil, fmt.Errorf("docs/definitions/%s.md: the addon has no definition %q", name, name)
		}
		b, _ := os.ReadFile(f) // #nosec G304
		a.DefinitionDocs[name] = string(b)
	}

	entries, _ := os.ReadDir(dir)
	for _, e := range entries {
		if strings.EqualFold(e.Name(), "readme.md") {
			b, _ := os.ReadFile(filepath.Join(dir, e.Name())) // #nosec G304
			a.Readme = string(b)
		}
	}
	docs, _ := filepath.Glob(filepath.Join(dir, "docs", "*.md"))
	for _, f := range docs {
		b, _ := os.ReadFile(f) // #nosec G304
		a.Docs[filepath.Base(f)] = string(b)
	}
	return a, nil
}

func (a *Addon) hasDefinition(name string) bool {
	for _, d := range a.Definitions {
		if d.Name == name {
			return true
		}
	}
	return false
}

// DefinitionGroups is the addon's definitions by name, in the order each name first appears: a name in more than one
// variant is one group, documented on one page.
func (a *Addon) DefinitionGroups() [][]Definition {
	var out [][]Definition
	at := map[string]int{}
	for _, d := range a.Definitions {
		if i, ok := at[d.Name]; ok {
			out[i] = append(out[i], d)
			continue
		}
		at[d.Name] = len(out)
		out = append(out, []Definition{d})
	}
	return out
}

var (
	textLine  = regexp.MustCompile(`(?m)^\s*//\s*\+if-text=(.+?)\s*$`)
	labelLine = regexp.MustCompile(`(?m)^\s*//\s*\+if-label=(.+?)\s*$`)
	ifLine    = regexp.MustCompile(`(?m)^\s*//\s*\+if\s+(.+?)\s*$`)
	equality  = regexp.MustCompile(`^parameter\.([A-Za-z_][\w.]*)\s*==\s*"?([^"]*?)"?$`)
	boolParam = regexp.MustCompile(`^parameter\.([A-Za-z_][\w.]*)$`)
)

// ifTag is the expression on a definition file's "// +if <expr>" line, or "".
func ifTag(src []byte) string {
	if m := ifLine.FindSubmatch(src); m != nil {
		return string(m[1])
	}
	return ""
}

// meta is a definition label or annotation, written any way a definition's CUE may: as the key itself, or under
// KubeVela's custom.definition.oam.dev/ or definition.oam.dev/ prefix.
func meta(m map[string]string, key string) string {
	for _, k := range []string{key, "custom.definition.oam.dev/" + key, "definition.oam.dev/" + key} {
		if v, ok := m[k]; ok {
			return v
		}
	}
	return ""
}

var metaLine = regexp.MustCompile(`"(?:custom\.definition\.oam\.dev/|definition\.oam\.dev/)?(deprecated|ui-hidden|definition\.oam\.dev/example-url)"\s*:\s*"([^"]*)"`)

// metadataLines checks the definition metadata the docs show: deprecated and ui-hidden are "true" or "false", and an
// example-url is https, since the page links to it.
func metadataLines(rel string, src []byte) error {
	for _, m := range metaLine.FindAllSubmatch(src, -1) {
		key, val := string(m[1]), string(m[2])
		switch {
		case key == "definition.oam.dev/example-url" && !strings.HasPrefix(val, "https://"):
			return fmt.Errorf("%s: %s %q isn't an https URL", rel, key, val)
		case key != "definition.oam.dev/example-url" && val != "true" && val != "false":
			return fmt.Errorf("%s: %s is %q; it takes \"true\" or \"false\"", rel, key, val)
		}
	}
	return nil
}

// noVariants fails an addon with a file anywhere under variants/, naming the first.
func noVariants(dir string) error {
	var found string
	_ = filepath.WalkDir(filepath.Join(dir, "variants"), func(p string, e os.DirEntry, err error) error {
		if err == nil && !e.IsDir() {
			r, _ := filepath.Rel(dir, p)
			found = filepath.ToSlash(r)
			return filepath.SkipAll
		}
		return nil
	})
	if found == "" {
		return nil
	}
	return conditionLines(found, nil)
}

// conditionLines checks a definition file's condition lines are set together: a file in conditional/ has +if,
// +if-label and +if-text, and one in definitions/, which the addon always installs, none. A file under variants/, which
// nothing reads, is an error.
func conditionLines(rel string, src []byte) error {
	has := map[string]bool{"+if": ifTag(src) != "", "+if-label": ifLabel(src) != "", "+if-text": ifText(src) != ""}
	var need []string
	switch {
	case strings.HasPrefix(rel, "conditional/"):
		need = []string{"+if", "+if-label", "+if-text"}
	case strings.HasPrefix(rel, "variants/"):
		return fmt.Errorf("%s: variants/ isn't read any more: move it to conditional/", rel)
	default:
		for _, k := range []string{"+if", "+if-label", "+if-text"} {
			if has[k] {
				return fmt.Errorf("%s: %s in definitions/, which the addon always installs: move it to conditional/", rel, k)
			}
		}
	}
	var missing []string
	for _, k := range need {
		if !has[k] {
			missing = append(missing, k)
		}
	}
	if len(missing) > 0 {
		return fmt.Errorf("%s: %s go together; missing %s", rel, strings.Join(need, ", "), strings.Join(missing, ", "))
	}
	return nil
}

// ifText is the text on a definition file's "// +if-text=<text>" line, or "".
func ifText(src []byte) string {
	if m := textLine.FindSubmatch(src); m != nil {
		return string(m[1])
	}
	return ""
}

// ifLabel is the text on a definition file's "// +if-label=<text>" line, or "".
func ifLabel(src []byte) string {
	if m := labelLine.FindSubmatch(src); m != nil {
		return string(m[1])
	}
	return ""
}

// pillNames is what a definition's condition shows as: its label, or the condition itself.
func (d Definition) pillNames() []string {
	if d.Label != "" {
		return []string{d.Label}
	}
	return pills(d.When)
}

// pills shows a condition the way a reader sets it: parameter.major == 2 as major=2, parameter.x as x, one per part
// of an && chain. Anything else is shown as written, without the parameter. prefix.
func pills(expr string) []string {
	if strings.TrimSpace(expr) == "" {
		return nil
	}
	if strings.ContainsAny(expr, "()|") {
		return []string{strings.ReplaceAll(expr, "parameter.", "")}
	}
	var out []string
	for _, p := range strings.Split(expr, "&&") {
		p = strings.TrimSpace(p)
		switch {
		case equality.MatchString(p):
			m := equality.FindStringSubmatch(p)
			out = append(out, m[1]+"="+m[2])
		case boolParam.MatchString(p):
			out = append(out, boolParam.FindStringSubmatch(p)[1])
		default:
			out = append(out, strings.ReplaceAll(p, "parameter.", ""))
		}
	}
	return out
}

// pillHTML is a definition's condition as Infima badges.
func (d Definition) pillHTML() string {
	var b []string
	for _, p := range d.pillNames() {
		b = append(b, `<span className="badge badge--info">`+esc(p)+`</span>`)
	}
	return strings.Join(b, " ")
}

var defKinds = map[string]string{
	"ComponentDefinition":    "component",
	"TraitDefinition":        "trait",
	"PolicyDefinition":       "policy",
	"WorkflowStepDefinition": "workflow-step",
}

// loadDefinition reads a CUE X-Definition the way `vela def` does, and its parameters with the compiler that knows
// the vela/* packages.
func loadDefinition(path string) (Definition, error) {
	src, err := os.ReadFile(path) // #nosec G304
	if err != nil {
		return Definition{}, err
	}
	src, crate, apiVersion, err := withoutCrate(path, src)
	if err != nil {
		return Definition{}, err
	}
	def := pkgdef.Definition{Unstructured: unstructured.Unstructured{Object: map[string]interface{}{}}}
	if err := def.FromCUEString(string(src), nil); err != nil {
		return Definition{}, err
	}
	d := Definition{
		File:        strings.TrimSuffix(filepath.Base(path), ".cue"),
		Name:        def.GetName(),
		Kind:        defKinds[def.GetKind()],
		Description: def.GetAnnotations()["definition.oam.dev/description"],
		Deprecated:  meta(def.GetLabels(), "deprecated") == "true",
		Hidden:      meta(def.GetLabels(), "ui-hidden") == "true",
		Alias:       meta(def.GetAnnotations(), "definition.oam.dev/alias"),
		Crate:       crate,
		APIVersion:  apiVersion,
	}
	if crate != "" && (!strings.HasPrefix(d.Name, crate+"-"+apiVersion+"-") || d.ShortName() == "") {
		return Definition{}, fmt.Errorf("a crate-backed definition is stored as <crate>-<apiVersion>-<name>, "+
			"here %s-%s-<name>; this one is named %q", crate, apiVersion, d.Name)
	}
	if u := meta(def.GetAnnotations(), "definition.oam.dev/example-url"); strings.HasPrefix(u, "https://") {
		d.ExampleURL = u
	}
	tmpl, _, _ := unstructured.NestedString(def.Object, "spec", "schematic", "cue", "template")
	if tmpl == "" {
		return d, nil
	}
	v, err := common.GetCUExParameterValue(context.Background(), tmpl, providers.DefaultCompiler.Get())
	if errors.Is(err, velacue.ErrParameterNotExist) {
		return d, nil
	}
	if err != nil {
		return Definition{}, err
	}
	d.Fields = fields(v)
	return d, nil
}

// withoutCrate takes a crate-backed definition's crate and apiVersion out of its attributes, returning them and the
// source without them; any other definition's source comes back as it is. The pinned KubeVela predates KEP-2.20 and
// refuses both as unknown spec fields, while the 1.12 controller that installs the addon accepts them.
func withoutCrate(path string, src []byte) ([]byte, string, string, error) {
	f, err := parser.ParseFile(path, src, parser.ParseComments)
	if err != nil {
		return src, "", "", nil // FromCUEString reports it
	}
	found := map[string]string{}
	for _, decl := range f.Decls {
		def, ok := decl.(*ast.Field)
		if !ok {
			continue
		}
		if name, _, _ := ast.LabelName(def.Label); name == "template" {
			continue
		}
		body, ok := def.Value.(*ast.StructLit)
		if !ok {
			continue
		}
		for _, e := range body.Elts {
			attrs, ok := e.(*ast.Field)
			if !ok {
				continue
			}
			if name, _, _ := ast.LabelName(attrs.Label); name != "attributes" {
				continue
			}
			s, ok := attrs.Value.(*ast.StructLit)
			if !ok {
				continue
			}
			var keep []ast.Decl
			for _, a := range s.Elts {
				if af, ok := a.(*ast.Field); ok {
					name, _, _ := ast.LabelName(af.Label)
					if lit, ok := af.Value.(*ast.BasicLit); ok && lit.Kind == token.STRING && (name == "crate" || name == "apiVersion") {
						v, err := strconv.Unquote(lit.Value)
						if err != nil {
							return nil, "", "", fmt.Errorf("attributes.%s: %w", name, err)
						}
						found[name] = v
						continue
					}
				}
				keep = append(keep, a)
			}
			s.Elts = keep
		}
	}
	switch {
	case len(found) == 0:
		return src, "", "", nil
	case found["crate"] == "" || found["apiVersion"] == "":
		return nil, "", "", fmt.Errorf("attributes.crate and attributes.apiVersion go together; it sets %q and %q",
			found["crate"], found["apiVersion"])
	}
	out, err := format.Node(f)
	if err != nil {
		return nil, "", "", err
	}
	return out, found["crate"], found["apiVersion"], nil
}

// fields lists a struct's fields in the order they are declared, with the comment markers kubevela's docgen reads
// (+usage, +ignore, +immutable) and VelaUX's +ui:hidden.
func fields(v cue.Value) []*Field {
	if !v.Exists() || v.IncompleteKind() != cue.StructKind {
		return nil
	}
	it, err := v.Fields(cue.Optional(true), cue.Definitions(false))
	if err != nil {
		return nil
	}
	var out []*Field
	for it.Next() {
		val := it.Value()
		f := &Field{Name: label(it.Selector())}
		f.Required = !it.IsOptional()
		_, f.Usage, _, f.Hidden, f.Immutable = velacue.RetrieveComments(val)
		for _, doc := range val.Doc() {
			if strings.Contains(doc.Text(), "+ui:hidden") {
				f.Hidden = true
			}
		}
		// Any default makes a field optional. A scalar one is printed; one that depends on the context
		// ("\(context.name)-tls") is printed as written.
		if d, ok := val.Default(); ok {
			f.Required = false
			if d.IsConcrete() {
				f.Default = scalar(d)
			}
		} else if expr, ok := markedDefault(val); ok {
			f.Required = false
			f.Default = expr
		}
		f.Type, f.Children, f.List = typeOf(val)
		out = append(out, f)
	}
	return out
}

// markedDefault finds a default CUE can't evaluate on its own, because it reads the context, from the * that
// marks it in the field's syntax.
func markedDefault(v cue.Value) (string, bool) {
	var find func(n ast.Expr) (string, bool)
	find = func(n ast.Expr) (string, bool) {
		switch e := n.(type) {
		case *ast.BinaryExpr:
			if e.Op != token.OR {
				return "", false
			}
			if s, ok := find(e.X); ok {
				return s, true
			}
			return find(e.Y)
		case *ast.UnaryExpr:
			if e.Op != token.MUL {
				return "", false
			}
			b, err := format.Node(e.X)
			if err != nil {
				return "", false
			}
			s := string(b)
			if u, err := strconv.Unquote(s); err == nil {
				return u, true
			}
			return strings.Trim(s, `"`), true
		case *ast.ParenExpr:
			return find(e.X)
		}
		return "", false
	}
	expr, ok := v.Syntax(cue.Raw()).(ast.Expr)
	if !ok {
		return "", false
	}
	return find(expr)
}

// label is a field's name without CUE's optional or required marker and quotes.
func label(sel cue.Selector) string {
	s := strings.TrimRight(sel.String(), "?!")
	if u, err := strconv.Unquote(s); err == nil {
		return u
	}
	return s
}

// scalar prints a concrete default; a struct or list default isn't shown.
func scalar(v cue.Value) string {
	switch v.Kind() {
	case cue.StringKind:
		s, _ := v.String()
		return s
	case cue.IntKind:
		i, _ := v.Int64()
		return strconv.FormatInt(i, 10)
	case cue.FloatKind, cue.NumberKind:
		f, _ := v.Float64()
		return strconv.FormatFloat(f, 'g', -1, 64)
	case cue.BoolKind:
		b, _ := v.Bool()
		return strconv.FormatBool(b)
	}
	return ""
}

// typeOf is a field's type as the pages print it, and the fields nested in it.
func typeOf(v cue.Value) (string, []*Field, bool) {
	if op, args := v.Expr(); op == cue.OrOp {
		var enum []string
		for _, a := range args {
			s, err := a.String()
			if err != nil || !a.IsConcrete() {
				enum = nil
				break
			}
			enum = append(enum, s)
		}
		if len(enum) > 1 {
			return strings.Join(enum, " or "), nil, false
		}
	}
	switch v.IncompleteKind() {
	case cue.StructKind:
		if children := fields(v); len(children) > 0 {
			return "object", children, false
		}
		if elem, ok := v.Elem(); ok {
			return "map[string]" + kindName(elem), nil, false
		}
		return "object", nil, false
	case cue.ListKind:
		elem := v.LookupPath(cue.MakePath(cue.AnyIndex))
		if !elem.Exists() {
			return "list", nil, false
		}
		if children := fields(elem); len(children) > 0 {
			return "[]object", children, true
		}
		return "[]" + kindName(elem), nil, false
	}
	return kindName(v), nil, false
}

func kindName(v cue.Value) string {
	k := v.IncompleteKind()
	if k == cue.StructKind {
		return "object"
	}
	if k == cue.TopKind {
		return "any"
	}
	return strings.ReplaceAll(k.String(), "|", " or ")
}
