package main

import (
	"strings"
	"testing"
)

func TestFormatGuildAddonLuaIncludesSignedP2pAndPublicKey(t *testing.T) {
	p2p := &guildAddonP2p{
		Ver:         1,
		Ts:          1796700200,
		KeyID:       "abcd1234",
		PubMod:      "TESTMODULUS",
		PubExp:      65537,
		ContentHash: "0123456789abcdef",
		Manifest:    "HHG1;1796700200;abcd1234",
		Sig:         "TESTSIG",
		Hashes:      map[string]string{"meta": "hmeta", "bank": "hbank"},
		Sections:    map[string]string{"meta": "wmeta", "bank": "wbank"},
	}

	luaSrc := formatGuildAddonLua(guildAddonDataResponse{
		OK:        true,
		UpdatedAt: 1796700200,
		GuildName: "Band of the Helping Hand",
		P2P:       p2p,
	})
	for _, want := range []string{`p2p = {`, `keyId = "abcd1234"`, `sig = "TESTSIG"`, `meta = "wmeta"`} {
		if !strings.Contains(luaSrc, want) {
			t.Fatalf("expected %q in GuildData.lua output", want)
		}
	}

	pubLua := formatPublicKeyLua(p2p)
	if !strings.Contains(pubLua, `HelpingHandGuild_ServerPublicKey`) || !strings.Contains(pubLua, `pubMod = "TESTMODULUS"`) {
		t.Fatalf("unexpected PublicKey.lua output: %s", pubLua)
	}

	scoutLua := formatScoutP2pLua(p2p)
	if !strings.Contains(scoutLua, `HelpingHand_SyncedP2P = {`) || !strings.Contains(scoutLua, `manifest = "HHG1;1796700200;abcd1234"`) {
		t.Fatalf("unexpected Scout P2PData.lua output: %s", scoutLua)
	}
}
