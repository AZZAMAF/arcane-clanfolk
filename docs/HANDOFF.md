# Handoff (2026-12-02)

State of the Clanquest repo (formerly Arcane Clanfolk) at the end of a long session, so the
next session can continue without re-reading everything. Branch `feat/playtest-revisions`
is pushed to GitHub; `main` is behind and has none of this.

## Built this session (all on the branch, untested in Studio unless noted)

- 32 px art scale with a hybrid renderer: props, villagers, wolves and animals are
  ImageLabels on top of 16 px ground chunks (`docs/superpowers/specs/2026-12-02-hybrid-renderer-design.md`).
- Research Table + Workbench crafting + gear effects + equip from the villager card
  (`docs/superpowers/specs/2026-12-02-research-crafting-design.md`). Save version 3.
- Wild cows, sheep, deer: roam, flee, hunt, lure with wheat/carrots, tame (REVISIONS #13-14).
- Farming: wheat and carrot fields, seeds, 4 growth stages (REVISIONS #15).
- Combat: click a creature to inspect; select a villager then click a creature to attack;
  left click attacks in Play mode; held weapon drawn (REVISIONS #16).
- Sounds from the owner's public Roblox inventory, beach ambience, distance fade.
- UI fixes: tool toggles off on second press; one panel open at a time. The game ran in
  Studio once with no errors before the research/farming/combat work.

## Owner decisions still open

- Monetisation (PRD section 5): drop the three pay-to-win items, sell only cosmetics with Gems?
- Rotate the two API keys pasted in the 2026-12-01 session (Skills Directory, Sprite Fusion).
- Pull request from the branch into `main`.

## Next features (owner's agreed order, REVISIONS.md)

1. ~~Manual job assignment and plain starting villagers (#9)~~ built (Job button on the card).
2. ~~Classes with level 10 unlock and notice (#10)~~ built (auto class by best skill; a player-picked class could replace it).
3. Hides and waterskin; slow hand-drinking. (Guard #17 and cooking #11 built.)

## Working rules (see Claude memory)

- The owner makes all art; Claude only codes. Gemini JPGs may be run through
  `tools/sheet2sprites.js` (checker mode) or keyed on a magenta background, then
  `tools/shrink_keep_thin.js`; one preview check, no hand polishing. Track art in
  `docs/ASSET_LIST.md` with [x]/[!]/[ ] marks.
- After any build, copy `ArcaneClanfolk.rbxl` to `~/Documents/ArcaneClanfolk_latest.rbxl`
  (Studio runs in the Vinegar flatpak and only sees ~/Documents).
- Never rename the DataStore `ArcaneClanfolk_Colonies_v2`.
- Make a to-do list, do it all, stop only for hard choices.

## Cosmetics and premium Mana (2026-12-02)

Owner decisions: cosmetics for every villager (not 5 fixed NPCs); five body types by age
(baby <3, child <13, teen <18, adult male/female); cosmetics beat job outfits (the job
shows as the tool in hand); looks only, never stats.

- `src/shared/Config/CosmeticsConfig.luau`: items (slot, art, price in premium Mana), Robux
  mana packs (`ProductId = 0` until the owner creates Developer Products), Studio start Mana.
- `src/shared/Appearance.luau`: gender, skin, body type and starter hair from id + age.
- `src/server/Services/CosmeticService.luau`: profiles in DataStore `Clanquest_Profiles_v1`
  (separate from colony saves): Mana, Owned, Receipts. Remotes BuyCosmetic, SetCosmetic,
  BuyMana, ProfileUpdated, GetProfile. ProcessReceipt grants Mana only after a save succeeds.
- Colonist data gets `Cosmetics` (slot -> id or "None"). Founders are 15-42, so some are teens.
  Babies and children never work (ColonistAIService).
- Client: `ShopController` (key M); villager card Wardrobe buttons cycle Auto/None/owned.
  `GameArt.villagerNameFor` stacks layers only when body and every worn piece are 32x48
  canvas drawings; otherwise the old full drawing (smaller for young villagers). The shop
  shows "Coming soon" for cosmetics without canvas art.
- To do: owner draws canvas-aligned layers (ASSET_LIST A, A2); create Developer Products
  and paste ids; births/aging so babies and children appear.
