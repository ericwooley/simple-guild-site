package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestParseTocVersion(t *testing.T) {
	toc := []byte("## Interface: 16001\r\n## Title: Helping Hand\r\n## Version: 0.1.10 \r\nCore.lua\r\n")
	if got := parseTocVersion(toc); got != "0.1.10" {
		t.Fatalf("expected 0.1.10, got %q", got)
	}
}

func TestEnsureBundledAddonInstallSkipAndUpgradePreservingSyncData(t *testing.T) {
	tmp := t.TempDir()
	addonsRoot := filepath.Join(tmp, "Interface", "AddOns")

	spec := bundledAddonSpec{
		name:          "HelpingHand",
		tocFile:       "HelpingHand.toc",
		zipBytes:      bundledHelpingHandZip,
		preserveFiles: map[string]bool{"SyncData.lua": true},
	}

	// 1. Fresh install when missing
	installed, ver, err := ensureBundledAddon(addonsRoot, spec)
	if err != nil {
		t.Fatalf("fresh install failed: %v", err)
	}
	if !installed || ver == "" {
		t.Fatalf("expected fresh install with version, got installed=%v ver=%q", installed, ver)
	}

	// 2. Skip when version already matches
	installed2, ver2, err := ensureBundledAddon(addonsRoot, spec)
	if err != nil {
		t.Fatalf("second run failed: %v", err)
	}
	if installed2 || ver2 != ver {
		t.Fatalf("expected skip on matching version, got installed=%v ver=%q", installed2, ver2)
	}

	// 3. Upgrade when installed version is older, preserving SyncData.lua
	syncPath := filepath.Join(addonsRoot, "HelpingHand", "SyncData.lua")
	sentinel := "-- custom synced guild recap\nHelpingHand_SyncedRecap = { updatedAt = 12345 }\n"
	if err := os.WriteFile(syncPath, []byte(sentinel), 0o644); err != nil {
		t.Fatalf("write sentinel: %v", err)
	}
	tocPath := filepath.Join(addonsRoot, "HelpingHand", "HelpingHand.toc")
	if err := os.WriteFile(tocPath, []byte("## Interface: 16001\n## Version: 0.0.1\n"), 0o644); err != nil {
		t.Fatalf("write old toc: %v", err)
	}

	installed3, ver3, err := ensureBundledAddon(addonsRoot, spec)
	if err != nil {
		t.Fatalf("upgrade failed: %v", err)
	}
	if !installed3 || ver3 != ver {
		t.Fatalf("expected upgrade to %q, got installed=%v ver=%q", ver, installed3, ver3)
	}
	gotSync, err := os.ReadFile(syncPath)
	if err != nil {
		t.Fatalf("read preserved SyncData.lua: %v", err)
	}
	if !strings.Contains(string(gotSync), "updatedAt = 12345") {
		t.Fatalf("SyncData.lua was overwritten during upgrade: %q", string(gotSync))
	}
}
