package main

import (
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"time"
)

type guildAddonBankItem struct {
	ItemID    int    `json:"itemId"`
	SuffixID  int    `json:"suffixId"`
	EnchantID int    `json:"enchantId"`
	Name      string `json:"name"`
	Count     int    `json:"count"`
	Quality   int    `json:"q"`
	Class     string `json:"cls"`
	Loc       string `json:"loc"`
	Donor     string `json:"donor"`
	AgeDays   *int   `json:"ageDays"`
	Liq       bool   `json:"liq,omitempty"`
}

type guildAddonCrafter struct {
	Name string `json:"name"`
	Rank int    `json:"rank"`
}

type guildAddonRecipe struct {
	ID       int                 `json:"id"`
	ItemID   int                 `json:"itemId"`
	Name     string              `json:"name"`
	Prof     string              `json:"prof"`
	Crafters []guildAddonCrafter `json:"crafters"`
}

type guildAddonMember struct {
	Name     string   `json:"name"`
	Rank     string   `json:"rank"`
	Level    int      `json:"level"`
	Standing string   `json:"standing"`
	Rep      int      `json:"rep"`
	RepQ     int      `json:"repQ"`
	Donated  string   `json:"donated"`
	DonatedQ int      `json:"donatedQ"`
	Net      string   `json:"net"`
	NetNeg   bool     `json:"netNeg"`
	Main     string   `json:"main"`
	Titles   []string `json:"titles"`
	Plug     string   `json:"plug"`
}

type guildAddonFrontMessage struct {
	Title string `json:"title"`
	Text  string `json:"text"`
}

type guildAddonNews struct {
	Title  string `json:"title"`
	Author string `json:"author"`
	Text   string `json:"text"`
}

type guildAddonMacro struct {
	Title string `json:"title"`
	Body  string `json:"body"`
}

type guildAddonSummary struct {
	BankGold         string `json:"bankGold"`
	BankValue        string `json:"bankValue"`
	UniqueItems      int    `json:"uniqueItems"`
	LiquidationDays  int    `json:"liquidationDays"`
	LiquidationCount int    `json:"liquidationCount"`
	MemberCount      int    `json:"memberCount"`
}

type guildAddonActivity struct {
	Kind    string `json:"kind"`
	Actor   string `json:"actor"`
	Target  string `json:"target"`
	Summary string `json:"summary"`
	AgeDays int    `json:"ageDays"`
}

type guildAddonP2p struct {
	Ver         int               `json:"ver"`
	Ts          int64             `json:"ts"`
	KeyID       string            `json:"keyId"`
	PubMod      string            `json:"pubMod"`
	PubExp      int               `json:"pubExp"`
	ContentHash string            `json:"contentHash"`
	Manifest    string            `json:"manifest"`
	Sig         string            `json:"sig"`
	Hashes      map[string]string `json:"hashes"`
	Sections    map[string]string `json:"sections"`
}

type guildAddonDataResponse struct {
	OK           bool                    `json:"ok"`
	UpdatedAt    int64                   `json:"updatedAt"`
	GuildName    string                  `json:"guildName"`
	Summary      *guildAddonSummary      `json:"summary,omitempty"`
	Bank         []guildAddonBankItem    `json:"bank"`
	Recipes      []guildAddonRecipe      `json:"recipes"`
	Members      []guildAddonMember      `json:"members"`
	Activity     []guildAddonActivity    `json:"activity,omitempty"`
	FrontMessage *guildAddonFrontMessage `json:"frontMessage"`
	News         []guildAddonNews        `json:"news"`
	Macros       []guildAddonMacro       `json:"macros"`
	P2P          *guildAddonP2p          `json:"p2p,omitempty"`
}

var p2pSectionOrder = []string{"meta", "bank", "members", "activity", "guild", "recipes"}

func writeP2pLuaTable(b *strings.Builder, indent string, p *guildAddonP2p) {
	if p == nil || p.Manifest == "" || p.Sig == "" {
		return
	}
	b.WriteString("{\n")
	b.WriteString(fmt.Sprintf("%s  ver = %d,\n", indent, p.Ver))
	b.WriteString(fmt.Sprintf("%s  ts = %d,\n", indent, p.Ts))
	b.WriteString(fmt.Sprintf("%s  keyId = %s,\n", indent, luaQuote(p.KeyID)))
	b.WriteString(fmt.Sprintf("%s  pubMod = %s,\n", indent, luaQuote(p.PubMod)))
	pubExp := p.PubExp
	if pubExp <= 0 {
		pubExp = 65537
	}
	b.WriteString(fmt.Sprintf("%s  pubExp = %d,\n", indent, pubExp))
	b.WriteString(fmt.Sprintf("%s  contentHash = %s,\n", indent, luaQuote(p.ContentHash)))
	b.WriteString(fmt.Sprintf("%s  manifest = %s,\n", indent, luaQuote(p.Manifest)))
	b.WriteString(fmt.Sprintf("%s  sig = %s,\n", indent, luaQuote(p.Sig)))
	b.WriteString(indent + "  hashes = {\n")
	for _, sec := range p2pSectionOrder {
		if h, ok := p.Hashes[sec]; ok {
			b.WriteString(fmt.Sprintf("%s    %s = %s,\n", indent, sec, luaQuote(h)))
		}
	}
	b.WriteString(indent + "  },\n")
	b.WriteString(indent + "  sections = {\n")
	for _, sec := range p2pSectionOrder {
		if w, ok := p.Sections[sec]; ok {
			b.WriteString(fmt.Sprintf("%s    %s = %s,\n", indent, sec, luaQuote(w)))
		}
	}
	b.WriteString(indent + "  },\n")
	b.WriteString(indent + "}")
}

func formatPublicKeyLua(p *guildAddonP2p) string {
	if p == nil || p.PubMod == "" || p.KeyID == "" {
		return ""
	}
	pubExp := p.PubExp
	if pubExp <= 0 {
		pubExp = 65537
	}
	return fmt.Sprintf(
		"-- Auto-generated by Helping Hand desktop sync app. Do not edit manually.\nHelpingHandGuild_ServerPublicKey = {\n  keyId = %s,\n  pubMod = %s,\n  pubExp = %d,\n}\n",
		luaQuote(p.KeyID), luaQuote(p.PubMod), pubExp,
	)
}

func formatScoutP2pLua(p *guildAddonP2p) string {
	if p == nil || p.Manifest == "" || p.Sig == "" {
		return "-- Auto-generated by Helping Hand desktop sync app.\nHelpingHand_SyncedP2P = nil\n"
	}
	var b strings.Builder
	b.WriteString("-- Auto-generated by Helping Hand desktop sync app. Do not edit manually.\n")
	b.WriteString("HelpingHand_SyncedP2P = ")
	writeP2pLuaTable(&b, "", p)
	b.WriteString("\n")
	return b.String()
}

func guildAddonDataPath(savedVariablesPath string) string {
	syncPath := addonSyncDataPath(savedVariablesPath)
	if syncPath == "" {
		return ""
	}
	addonsRoot := filepath.Dir(filepath.Dir(syncPath))
	return filepath.Join(addonsRoot, "HelpingHandGuild", "GuildData.lua")
}

func formatGuildAddonLua(d guildAddonDataResponse) string {
	var b strings.Builder
	b.WriteString("-- Auto-generated by Helping Hand desktop sync app. Do not edit manually.\n")
	b.WriteString("HelpingHandGuild_Data = {\n")
	b.WriteString(fmt.Sprintf("  updatedAt = %d,\n", d.UpdatedAt))
	b.WriteString(fmt.Sprintf("  guildName = %s,\n", luaQuote(d.GuildName)))

	if d.Summary != nil {
		s := d.Summary
		b.WriteString(fmt.Sprintf("  summary = { bankGold = %s, bankValue = %s, uniqueItems = %d, liquidationDays = %d, liquidationCount = %d, memberCount = %d },\n",
			luaQuote(s.BankGold), luaQuote(s.BankValue), s.UniqueItems, s.LiquidationDays, s.LiquidationCount, s.MemberCount))
	}

	b.WriteString("  bank = {\n")
	for _, it := range d.Bank {
		ageStr := "nil"
		if it.AgeDays != nil {
			ageStr = fmt.Sprintf("%d", *it.AgeDays)
		}
		liqStr := ""
		if it.Liq {
			liqStr = ", liq = true"
		}
		b.WriteString(fmt.Sprintf("    { itemId = %d, suffixId = %d, enchantId = %d, name = %s, count = %d, q = %d, cls = %s, loc = %s, donor = %s, ageDays = %s%s },\n",
			it.ItemID, it.SuffixID, it.EnchantID, luaQuote(it.Name), it.Count, it.Quality, luaQuote(it.Class), luaQuote(it.Loc), luaQuote(it.Donor), ageStr, liqStr))
	}
	b.WriteString("  },\n")

	b.WriteString("  recipes = {\n")
	for _, r := range d.Recipes {
		b.WriteString(fmt.Sprintf("    { id = %d, itemId = %d, name = %s, prof = %s, crafters = {", r.ID, r.ItemID, luaQuote(r.Name), luaQuote(r.Prof)))
		for _, c := range r.Crafters {
			b.WriteString(fmt.Sprintf("{ name = %s, rank = %d }, ", luaQuote(c.Name), c.Rank))
		}
		b.WriteString("} },\n")
	}
	b.WriteString("  },\n")

	b.WriteString("  members = {\n")
	for _, m := range d.Members {
		b.WriteString(fmt.Sprintf("    { name = %s, rank = %s, level = %d, standing = %s, rep = %d, repQ = %d, donated = %s, donatedQ = %d, net = %s, netNeg = %t, main = %s, plug = %s, titles = {",
			luaQuote(m.Name), luaQuote(m.Rank), m.Level, luaQuote(m.Standing), m.Rep, m.RepQ, luaQuote(m.Donated), m.DonatedQ, luaQuote(m.Net), m.NetNeg, luaQuote(m.Main), luaQuote(m.Plug)))
		for _, t := range m.Titles {
			b.WriteString(luaQuote(t) + ", ")
		}
		b.WriteString("} },\n")
	}
	b.WriteString("  },\n")

	b.WriteString("  activity = {\n")
	for _, a := range d.Activity {
		b.WriteString(fmt.Sprintf("    { kind = %s, actor = %s, target = %s, summary = %s, ageDays = %d },\n",
			luaQuote(a.Kind), luaQuote(a.Actor), luaQuote(a.Target), luaQuote(a.Summary), a.AgeDays))
	}
	b.WriteString("  },\n")

	if d.FrontMessage != nil {
		b.WriteString(fmt.Sprintf("  frontMessage = { title = %s, text = %s },\n", luaQuote(d.FrontMessage.Title), luaQuoteMultiline(d.FrontMessage.Text)))
	}

	b.WriteString("  news = {\n")
	for _, n := range d.News {
		b.WriteString(fmt.Sprintf("    { title = %s, author = %s, text = %s },\n", luaQuote(n.Title), luaQuote(n.Author), luaQuoteMultiline(n.Text)))
	}
	b.WriteString("  },\n")

	b.WriteString("  macros = {\n")
	for _, m := range d.Macros {
		b.WriteString(fmt.Sprintf("    { title = %s, body = %s },\n", luaQuote(m.Title), luaQuoteMultiline(m.Body)))
	}
	b.WriteString("  },\n")

	if d.P2P != nil && d.P2P.Manifest != "" && d.P2P.Sig != "" {
		b.WriteString("  p2p = ")
		writeP2pLuaTable(&b, "  ", d.P2P)
		b.WriteString(",\n")
	}

	b.WriteString("}\n")
	return b.String()
}

func fetchAndWriteGuildAddonData(baseURL, sessionVal, token, savedVariablesPath string) error {
	if sessionVal == "" && token == "" {
		return nil
	}
	targetPath := guildAddonDataPath(savedVariablesPath)
	if targetPath == "" {
		return nil
	}
	addonDir := filepath.Dir(targetPath)
	if info, err := os.Stat(addonDir); err != nil || !info.IsDir() {
		return nil
	}

	parsed, err := url.Parse(baseURL)
	if err != nil || parsed.Host == "" {
		return nil
	}
	origin := parsed.Scheme + "://" + parsed.Host
	req, err := http.NewRequest(http.MethodGet, origin+"/api/guild-addon-data", nil)
	if err != nil {
		return err
	}
	if sessionVal != "" {
		req.Header.Set("Cookie", "hh_session="+sessionVal)
	} else {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	req.Header.Set("Accept", "application/json")

	client := safeHTTPClient(parsed, 20*time.Second)
	resp, err := client.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return fmt.Errorf("guild addon data HTTP %d", resp.StatusCode)
	}
	raw, err := io.ReadAll(io.LimitReader(resp.Body, 2*1024*1024))
	if err != nil {
		return err
	}
	var payload guildAddonDataResponse
	if err := json.Unmarshal(raw, &payload); err != nil || !payload.OK {
		return fmt.Errorf("invalid guild addon data payload")
	}

	luaSrc := formatGuildAddonLua(payload)
	tmpPath := targetPath + ".tmp"
	if err := os.WriteFile(tmpPath, []byte(luaSrc), 0o644); err != nil {
		return err
	}
	if err := os.Rename(tmpPath, targetPath); err != nil {
		return err
	}

	// Pin the server's RSA-2048 public key (received over HTTPS from Hub) for Kit P2P verification.
	if pubLua := formatPublicKeyLua(payload.P2P); pubLua != "" {
		pubPath := filepath.Join(addonDir, "PublicKey.lua")
		pubTmp := pubPath + ".tmp"
		if err := os.WriteFile(pubTmp, []byte(pubLua), 0o644); err == nil {
			_ = os.Rename(pubTmp, pubPath)
		}
	}

	// Also write signed P2P bundle for Scout so Scout-only officers can seed peers.
	if payload.P2P != nil && payload.P2P.Manifest != "" && payload.P2P.Sig != "" {
		scoutDir := filepath.Join(filepath.Dir(addonDir), "HelpingHand")
		if info, statErr := os.Stat(scoutDir); statErr == nil && info.IsDir() {
			p2pPath := filepath.Join(scoutDir, "P2PData.lua")
			p2pTmp := p2pPath + ".tmp"
			if err := os.WriteFile(p2pTmp, []byte(formatScoutP2pLua(payload.P2P)), 0o644); err == nil {
				_ = os.Rename(p2pTmp, p2pPath)
			}
		}
	}

	return nil
}
