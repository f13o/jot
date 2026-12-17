package main

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"unicode"
)

func parseFilter(value string) ([]string, error) {
	if value == "" {
		return nil, nil
	}
	var filters []string
	for _, part := range strings.Split(value, ",") {
		filter := strings.TrimSpace(part)
		if filter == "" {
			return nil, fmt.Errorf("empty value in %q", value)
		}
		filters = append(filters, filter)
	}
	return filters, nil
}

func projectRoot(path string) string {
	dir := path
	info, err := os.Stat(path)
	if err != nil || !info.IsDir() {
		dir = filepath.Dir(path)
	}
	output, err := exec.Command("git", "-C", dir, "rev-parse", "--show-toplevel").Output()
	if err == nil {
		return strings.TrimSpace(string(output))
	}
	return dir
}

func matchesProject(root string, filters []string, currentRoot string) bool {
	if len(filters) == 0 {
		return true
	}
	for _, filter := range filters {
		if filter == "." && root == currentRoot {
			return true
		}
		if filter == filepath.Base(root) {
			return true
		}
	}
	return false
}

func matchesTag(tags []string, filters []string) bool {
	if len(filters) == 0 {
		return true
	}
	for _, filter := range filters {
		for _, tag := range tags {
			if tag == filter {
				return true
			}
		}
	}
	return false
}

func refreshMetadata(entry *indexEntry) (bool, bool, error) {
	info, err := os.Stat(entry.Path)
	if os.IsNotExist(err) {
		return false, false, nil
	}
	if err != nil {
		return false, false, err
	}
	modified := info.ModTime().UnixNano()
	if entry.Modified == modified && entry.Size == info.Size() && entry.Root != "" {
		return true, false, nil
	}
	tags, err := readTags(entry.Path)
	if err != nil {
		return true, false, err
	}
	warnTagSpaces(entry.Path, tags)
	entry.Root = projectRoot(entry.Path)
	entry.Tags = tags
	entry.Modified = modified
	entry.Size = info.Size()
	return true, true, nil
}

func readTags(path string) ([]string, error) {
	source, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	return parseTags(string(source))
}

func parseTags(source string) ([]string, error) {
	lines := strings.Split(source, "\n")
	if strings.TrimSpace(lines[0]) != "---" {
		return nil, nil
	}
	var tags []string
	seenKey := false
	for lineNumber, original := range lines[1:] {
		line := strings.TrimSuffix(original, "\r")
		if line == "---" || line == "..." {
			return tags, nil
		}
		key, value, ok := strings.Cut(line, ":")
		if !ok || strings.TrimSpace(key) != "tags" {
			continue
		}
		if key != "tags" || seenKey {
			return nil, fmt.Errorf("line %d: duplicate or indented tags key", lineNumber+2)
		}
		seenKey = true
		value = strings.TrimSpace(value)
		if value == "" {
			return nil, fmt.Errorf("line %d: tags must be a comma-separated list", lineNumber+2)
		}
		seenTags := make(map[string]bool)
		for _, part := range strings.Split(value, ",") {
			tag := strings.TrimSpace(part)
			if tag == "" {
				return nil, fmt.Errorf("line %d: empty tag", lineNumber+2)
			}
			for _, char := range tag {
				if !unicode.IsLetter(char) && !unicode.IsNumber(char) && char != ' ' && char != '_' && char != '-' {
					return nil, fmt.Errorf("line %d: invalid character in tag %q", lineNumber+2, tag)
				}
			}
			if seenTags[tag] {
				return nil, fmt.Errorf("line %d: duplicate tag %q", lineNumber+2, tag)
			}
			seenTags[tag] = true
			tags = append(tags, tag)
		}
	}
	return nil, fmt.Errorf("unclosed frontmatter")
}

func warnTagSpaces(path string, tags []string) {
	for _, tag := range tags {
		if strings.Contains(tag, " ") {
			fmt.Fprintf(os.Stderr, "warning: %s: tag %q contains spaces; prefer %q\n", path, tag, strings.ReplaceAll(tag, " ", "_"))
		}
	}
}
