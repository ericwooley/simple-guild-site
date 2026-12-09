package main

import (
	"archive/zip"
	"bytes"
	_ "embed"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"
)

//go:embed bundled_addons/HelpingHand.zip
var bundledHelpingHandZip []byte

//go:embed bundled_addons/HelpingHandGuild.zip
var bundledHelpingHandGuildZip []byte

type bundledAddonSpec struct {
	name          string
	tocFile       string
	zipBytes      []byte
	preserveFiles map[string]bool
}

func parseTocVersion(content []byte) string {
	for _, rawLine := range strings.Split(string(content), "\n") {
		line := strings.TrimSpace(strings.TrimSuffix(rawLine, "\r"))
		if len(line) < 11 {
			continue
		}
		if strings.EqualFold(line[:11], "## Version:") {
			return strings.TrimSpace(line[11:])
		}
	}
	return ""
}

func addonsRootFromSavedVariables(savedVariablesPath string) string {
	syncPath := addonSyncDataPath(savedVariablesPath)
	if syncPath == "" {
		return ""
	}
	// <flavorRoot>/Interface/AddOns/HelpingHand/SyncData.lua -> <flavorRoot>/Interface/AddOns
	return filepath.Dir(filepath.Dir(syncPath))
}

func readBundledTocVersion(zr *zip.Reader, addonName, tocFile string) string {
	want := addonName + "/" + tocFile
	for _, f := range zr.File {
		if f.Name == want {
			rc, err := f.Open()
			if err != nil {
				return ""
			}
			defer rc.Close()
			data, err := io.ReadAll(io.LimitReader(rc, 65536))
			if err != nil {
				return ""
			}
			return parseTocVersion(data)
		}
	}
	return ""
}

func ensureBundledAddon(addonsRoot string, spec bundledAddonSpec) (bool, string, error) {
	if addonsRoot == "" || len(spec.zipBytes) == 0 {
		return false, "", nil
	}
	zr, err := zip.NewReader(bytes.NewReader(spec.zipBytes), int64(len(spec.zipBytes)))
	if err != nil {
		return false, "", fmt.Errorf("read bundled %s zip: %w", spec.name, err)
	}
	bundledVer := readBundledTocVersion(zr, spec.name, spec.tocFile)
	if bundledVer == "" {
		return false, "", fmt.Errorf("bundled %s missing ## Version in %s", spec.name, spec.tocFile)
	}

	targetAddonDir := filepath.Join(addonsRoot, spec.name)
	tocPath := filepath.Join(targetAddonDir, spec.tocFile)
	if existingToc, err := os.ReadFile(tocPath); err == nil {
		if parseTocVersion(existingToc) == bundledVer {
			return false, bundledVer, nil
		}
	}

	if err := os.MkdirAll(targetAddonDir, 0o755); err != nil {
		return false, bundledVer, fmt.Errorf("create addon dir %s: %w", targetAddonDir, err)
	}

	cleanRoot := filepath.Clean(addonsRoot) + string(os.PathSeparator)
	for _, f := range zr.File {
		if f.FileInfo().IsDir() {
			continue
		}
		cleanRel := filepath.Clean(filepath.FromSlash(f.Name))
		if strings.HasPrefix(cleanRel, "..") || filepath.IsAbs(cleanRel) {
			continue
		}
		destPath := filepath.Join(addonsRoot, cleanRel)
		if !strings.HasPrefix(destPath, cleanRoot) {
			continue
		}
		base := filepath.Base(destPath)
		if spec.preserveFiles[base] {
			if _, statErr := os.Stat(destPath); statErr == nil {
				continue
			}
		}
		if err := os.MkdirAll(filepath.Dir(destPath), 0o755); err != nil {
			return false, bundledVer, err
		}
		rc, err := f.Open()
		if err != nil {
			return false, bundledVer, err
		}
		data, err := io.ReadAll(io.LimitReader(rc, 4*1024*1024))
		rc.Close()
		if err != nil {
			return false, bundledVer, err
		}
		tmpPath := destPath + ".tmp"
		if err := os.WriteFile(tmpPath, data, 0o644); err != nil {
			return false, bundledVer, err
		}
		if err := os.Rename(tmpPath, destPath); err != nil {
			_ = os.Remove(tmpPath)
			return false, bundledVer, err
		}
	}

	return true, bundledVer, nil
}

func (a *App) ensureBundledAddonsInstalled() {
	a.mu.Lock()
	svPath := a.filePath
	a.mu.Unlock()
	addonsRoot := addonsRootFromSavedVariables(svPath)
	if addonsRoot == "" {
		return
	}
	specs := []bundledAddonSpec{
		{
			name:          "HelpingHand",
			tocFile:       "HelpingHand.toc",
			zipBytes:      bundledHelpingHandZip,
			preserveFiles: map[string]bool{"SyncData.lua": true, "P2PData.lua": true},
		},
		{
			name:          "HelpingHandGuild",
			tocFile:       "HelpingHandGuild.toc",
			zipBytes:      bundledHelpingHandGuildZip,
			preserveFiles: map[string]bool{"GuildData.lua": true, "PublicKey.lua": true},
		},
	}
	var updated []string
	for _, spec := range specs {
		installed, ver, err := ensureBundledAddon(addonsRoot, spec)
		if err == nil && installed {
			updated = append(updated, fmt.Sprintf("%s v%s", spec.name, ver))
		}
	}
	if len(updated) > 0 {
		a.mu.Lock()
		if a.lastMsg == "" {
			a.lastMsg = "Installed/updated addons: " + strings.Join(updated, ", ")
		}
		status := a.statusLocked()
		a.mu.Unlock()
		a.emitStatus(status)
	}
}
