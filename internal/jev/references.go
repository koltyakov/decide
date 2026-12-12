package jev

import (
	"iter"
	"sort"
	"strings"
	"unicode"
	"unicode/utf8"

	"github.com/koltyakov/decide/internal/fault"
)

// referenceMatcher finds asset references as whole tokens. A reference
// edge that is a letter, digit, '_' or '-' must not touch another such
// character, so "photo" does not match inside "photography" or "photo-2".
type referenceMatcher struct {
	byFirst        [256][]string
	first          [256]bool
	skipImageParts bool
}

func newReferenceMatcher(refs map[string]bool, skipImageParts bool) *referenceMatcher {
	if len(refs) == 0 {
		return nil
	}
	m := &referenceMatcher{skipImageParts: skipImageParts}
	for ref := range refs {
		m.byFirst[ref[0]] = append(m.byFirst[ref[0]], ref)
		m.first[ref[0]] = true
	}
	for i := range m.byFirst {
		// Longest first, so the leftmost match is also the longest.
		sort.Slice(m.byFirst[i], func(a, b int) bool { return len(m.byFirst[i][a]) > len(m.byFirst[i][b]) })
	}
	return m
}

func wordRune(r rune) bool { return r == '_' || r == '-' || unicode.IsLetter(r) || unicode.IsDigit(r) }

func (m *referenceMatcher) matchAt(s string, i int, ref string) bool {
	if !strings.HasPrefix(s[i:], ref) {
		return false
	}
	if first, _ := utf8.DecodeRuneInString(ref); wordRune(first) && i > 0 {
		if before, _ := utf8.DecodeLastRuneInString(s[:i]); wordRune(before) {
			return false
		}
	}
	end := i + len(ref)
	if last, _ := utf8.DecodeLastRuneInString(ref); wordRune(last) && end < len(s) {
		if after, _ := utf8.DecodeRuneInString(s[end:]); wordRune(after) {
			return false
		}
	}
	return true
}

// next returns the leftmost, longest whole-token reference at or after from.
func (m *referenceMatcher) next(s string, from int) (int, string) {
	for i := from; i < len(s); i++ {
		if !m.first[s[i]] {
			continue
		}
		for _, ref := range m.byFirst[s[i]] {
			if m.matchAt(s, i, ref) {
				return i, ref
			}
		}
	}
	return -1, ""
}

// Always match against the complete recipe, even if some references have
// already occurred in questions. Only the winning token consumes a reference.
func (m *referenceMatcher) collect(value any, pending map[string]bool) {
	if len(pending) == 0 {
		return
	}
	switch v := value.(type) {
	case string:
		for from := 0; len(pending) > 0; {
			at, ref := m.next(v, from)
			if at < 0 {
				break
			}
			delete(pending, ref)
			from = at + len(ref)
		}
	case []any:
		for _, item := range v {
			m.collect(item, pending)
		}
	case map[string]any:
		if m.skipImageParts && v["type"] == "image_url" {
			return
		}
		for _, item := range v {
			m.collect(item, pending)
		}
	}
}

// Option names are keys, not content or image-part attributes.
func questionValues(questions Object) iter.Seq[any] {
	return func(yield func(any) bool) {
		for _, v := range questions {
			question := v.(map[string]any)
			if !yield(question["instructions"]) {
				return
			}
			if options, ok := question["criteria"].(map[string]any); ok {
				for _, item := range options {
					if !yield(item) {
						return
					}
				}
			} else if !yield(question["criteria"]) {
				return
			}
		}
	}
}

var errUnreferencedAsset = fault.New(fault.Usage, "every asset must be referenced as a whole token in state, instructions, or criteria")
