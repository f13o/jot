package main

import (
	"encoding/json"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
	"time"
)

func TestParseTags(t *testing.T) {
	valid := "---\ntitle: Example\ntags: learning, security operations\n---\nBody"
	tags, err := parseTags(valid)
	if err != nil || !reflect.DeepEqual(tags, []string{"learning", "security operations"}) {
		t.Fatalf("parseTags() = %v, %v", tags, err)
	}

	invalid := []string{
		"---\ntags: learning,\n---",
		"---\ntags: learning, learning\n---",
		"---\ntags: [learning, specs]\n---",
		"---\ntags:\n  - learning\n---",
		"---\ntags: learning",
	}
	for _, source := range invalid {
		if _, err := parseTags(source); err == nil {
			t.Errorf("parseTags(%q) accepted malformed tags", source)
		}
	}
}

func TestFilterUnion(t *testing.T) {
	projects, err := parseFilter("afp, iam")
	if err != nil || !matchesProject("/work/iam", projects, "") || matchesProject("/work/jots", projects, "") {
		t.Fatalf("project filter = %v, %v", projects, err)
	}
	tags, err := parseFilter("learning,specs")
	if err != nil || !matchesTag([]string{"specs"}, tags) || matchesTag([]string{"notes"}, tags) {
		t.Fatalf("tag filter = %v, %v", tags, err)
	}
	if _, err := parseFilter("learning,"); err == nil {
		t.Fatal("accepted an empty filter value")
	}
}

func TestRefreshMetadata(t *testing.T) {
	path := filepath.Join(t.TempDir(), "note.md")
	if err := os.WriteFile(path, []byte("---\ntags: learning\n---\n"), 0644); err != nil {
		t.Fatal(err)
	}
	entry := indexEntry{Path: path}
	exists, changed, err := refreshMetadata(&entry)
	if err != nil || !exists || !changed || !reflect.DeepEqual(entry.Tags, []string{"learning"}) {
		t.Fatalf("first refresh = %v, %v, %v, %v", exists, changed, entry.Tags, err)
	}
	_, changed, err = refreshMetadata(&entry)
	if err != nil || changed {
		t.Fatalf("unchanged refresh = %v, %v", changed, err)
	}

	if err := os.WriteFile(path, []byte("---\ntags: specs\n---\n"), 0644); err != nil {
		t.Fatal(err)
	}
	modified := time.Now().Add(time.Second)
	if err := os.Chtimes(path, modified, modified); err != nil {
		t.Fatal(err)
	}
	_, changed, err = refreshMetadata(&entry)
	if err != nil || !changed || !reflect.DeepEqual(entry.Tags, []string{"specs"}) {
		t.Fatalf("changed refresh = %v, %v, %v", changed, entry.Tags, err)
	}

	if err := os.WriteFile(path, []byte("---\ntags: bad,\n---\n"), 0644); err != nil {
		t.Fatal(err)
	}
	modified = modified.Add(time.Second)
	if err := os.Chtimes(path, modified, modified); err != nil {
		t.Fatal(err)
	}
	_, _, err = refreshMetadata(&entry)
	if err == nil || !strings.Contains(err.Error(), "empty tag") {
		t.Fatalf("malformed refresh error = %v", err)
	}
	if !reflect.DeepEqual(entry.Tags, []string{"specs"}) {
		t.Fatalf("malformed refresh changed cached tags: %v", entry.Tags)
	}
}

func TestSaveIndex(t *testing.T) {
	home := t.TempDir()
	path := filepath.Join(home, jotsDir, "index.json")
	saveIndex(home, []indexEntry{{Path: "/first"}})
	if err := os.Chmod(path, 0600); err != nil {
		t.Fatal(err)
	}
	saveIndex(home, []indexEntry{{Path: "/second"}})
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	var entries []indexEntry
	if err := json.Unmarshal(data, &entries); err != nil {
		t.Fatal(err)
	}
	if len(entries) != 1 || entries[0].Path != "/second" {
		t.Fatalf("saved entries = %v", entries)
	}
	info, err := os.Stat(path)
	if err != nil || info.Mode().Perm() != 0600 {
		t.Fatalf("index permissions = %v, %v", info, err)
	}
	files, err := os.ReadDir(filepath.Dir(path))
	if err != nil || len(files) != 1 {
		t.Fatalf("index directory = %v, %v", files, err)
	}
}
