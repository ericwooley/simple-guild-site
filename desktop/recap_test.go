package main

import (
	"strings"
	"testing"
)

func TestAddonSyncDataPath(t *testing.T) {
	sv := "/Applications/World of Warcraft/_forever_/WTF/Account/THEWOOLEYMAMMOTH/SavedVariables/HelpingHand.lua"
	got := addonSyncDataPath(sv)
	want := "/Applications/World of Warcraft/_forever_/Interface/AddOns/HelpingHand/SyncData.lua"
	if got != want {
		t.Fatalf("got %q, want %q", got, want)
	}
	if addonSyncDataPath("/tmp/random.lua") != "" {
		t.Fatalf("expected empty path when WTF ancestor is missing")
	}
}

func TestFormatRecapLua(t *testing.T) {
	lua := formatRecapLua(recapResponse{
		OK:        true,
		UpdatedAt: 1795919084,
		Recaps: map[string][]string{
			"7":           {`(1/2) [7d Recap] "Great job" \o/`},
			"0":           {`[All-time Recap] 10 thank-yous!`},
			"leaderboard": {`[Guild Leaderboard] Top Reputation: #1 Omaron Skyflame (Honored, 285 pts)`},
		},
	})
	if !strings.Contains(lua, "HelpingHand_SyncedRecap = {") {
		t.Fatalf("missing table declaration: %s", lua)
	}
	if !strings.Contains(lua, `"(1/2) [7d Recap] \"Great job\" \\o/"`) {
		t.Fatalf("expected escaped quotes and backslashes: %s", lua)
	}
	if !strings.Contains(lua, `["0"] = {`) || !strings.Contains(lua, `"[All-time Recap] 10 thank-yous!"`) {
		t.Fatalf("expected all-time recap entry: %s", lua)
	}
	if !strings.Contains(lua, `["leaderboard"] = {`) || !strings.Contains(lua, `"[Guild Leaderboard] Top Reputation: #1 Omaron Skyflame (Honored, 285 pts)"`) {
		t.Fatalf("expected leaderboard entry: %s", lua)
	}
}

func TestFormatRecapLuaPromotions(t *testing.T) {
	lua := formatRecapLua(recapResponse{
		OK:        true,
		UpdatedAt: 1795919084,
		Recaps:    map[string][]string{},
		Promotions: []recapPromotion{
			{
				Name:             "Aldric",
				Level:            32,
				CurrentRank:      "Initiate",
				CurrentRankIndex: 4,
				TargetRank:       "Member",
				TargetRankIndex:  3,
				MainName:         "Aldric",
				MainLevel:        32,
				IsAlt:            false,
			},
			{
				Name:             "Aldricalt",
				Level:            14,
				CurrentRank:      "Initiate",
				CurrentRankIndex: 4,
				TargetRank:       "Member",
				TargetRankIndex:  3,
				MainName:         "Aldric",
				MainLevel:        32,
				IsAlt:            true,
			},
		},
	})
	if !strings.Contains(lua, "promotions = {") {
		t.Fatalf("expected promotions table in Lua output: %s", lua)
	}
	if !strings.Contains(lua, `name = "Aldric", level = 32, currentRank = "Initiate", currentRankIndex = 4, targetRank = "Member", targetRankIndex = 3, mainName = "Aldric", mainLevel = 32, isAlt = false`) {
		t.Fatalf("missing main promotion entry: %s", lua)
	}
	if !strings.Contains(lua, `name = "Aldricalt", level = 14, currentRank = "Initiate", currentRankIndex = 4, targetRank = "Member", targetRankIndex = 3, mainName = "Aldric", mainLevel = 32, isAlt = true`) {
		t.Fatalf("missing alt promotion entry: %s", lua)
	}
}
