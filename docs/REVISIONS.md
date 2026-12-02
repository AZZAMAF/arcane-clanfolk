# Revisions requested 2026-12-01

Playtest feedback from the owner, with the decisions taken.

1. **Map looks flat.** Terrain and animation are monotone, with no colour shading. Reference:
   a top-down mockup with cliffs, dry grass and gravel patches, a river, rock piles, wildlife
   and cast shadows. *Decision: separate art pass later (codixel, preview first).*
2. **Needs are invisible.** There is no sign when a villager is tired, hungry or thirsty.
   *Decision: add a Thirst need. Villagers drink at the nearest water tile, and a Well can
   be built near camp. Low needs show as icons above the villager and as bars on the card.*
3. **Wolves at night.** 3 wolves each night; when the clan has more than 10 villagers,
   5 more (8 in total).
4. **Selecting villagers.** Click a villager on the map to open a card with their current
   task. Hovering a villager shows a short summary.
5. **Play mode.** While controlling a villager the player must still be able to manage the
   other villagers (zones, build, priorities, cards).
6. **Toolbar.** Hovering (or long-pressing on touch) a tool explains what it does. New order:
   1 Select, 2 Build | 3 Chop, 4 Mine, 5 Forage, 6 Stockpile | X Cancel (last, set apart).

# Revisions requested 2026-12-02

7. **Wolves never attack.** Likely cause, read from the code but not yet seen in Studio:
   wolves would not hunt anyone within 4 tiles of a fire, every villager is at the fire or
   in a starter tent inside that radius at night, and sleepers woke and fled as soon as a
   wolf came within 6 tiles. *Decision: the safe zone shrinks to 2 tiles
   (`GameConfig.Wolves.FireFearRadius`), sleepers don't notice wolves until bitten, and a
   bite wakes them. Walls and Guard villagers are the intended defence.* Still to confirm
   in Studio whether wolves spawn at all.
8. **Map still flat (repeat of #1).** *Decision: no longer deferred; it is the next task
   after the wolf fix.*
9. **Jobs are chosen by the player.** Villagers should not pick any job on their own.
   They start plain: no tools in hand, no job outfit. Tools show once equipped.
10. **Classes are support.** A class adds abilities so each villager feels unique. It
   unlocks at **villager level 10**, a new overall level (about 1-20) that rises from all
   work; skills stay 0-10 and keep driving work speed. Reaching a class gives its outfit
   and a "<name> became a <class>!" notice.
11. **More villager variety.** Add a Cook job and female villagers.
12. **Layered character art.** The owner will draw body, hair, clothes and held tools as
   separate PNG layers on one shared canvas (Gemini mockups from 2026-12-02 are the style
   reference).

Order for now: wolf fix, map, manual jobs and plain villagers, research and crafting
(`docs/superpowers/specs/2026-12-02-research-crafting-design.md`), classes and levels,
layered characters with female villagers and Cook.
13. **Wild animals first.** Cows, sheep and deer from the owner's sprites roam the grass
   at least 12 tiles from camp, graze, rest, stroll and run from villagers and wolves
   (deer freeze for a moment, then bolt). In Play mode an E swing hits one; a dead animal
   drops raw meat. Herds refill one animal per kind every 90 s. Livestock, pens, shearing,
   milking, hides and wolves hunting animals come later. Tuning lives in
   `GameConfig.Animals`.
14. **Lure and tame animals like Minecraft.** Wild wheat (25 patches) and wild carrots
   (15 patches, the owner's 50% / 30%) grow on open grass and are foraged like berries.
   The villager you play, carrying wheat, draws cows and sheep within 8 tiles after them;
   carrying carrots draws deer. Pressing E next to the animal with its food tames it (one
   food is eaten): tamed animals stay near camp, only run from wolves and are saved. Milk,
   wool and breeding come later. Placeholder crop sprites until the owner's art (ASSET_LIST
   #101-104).
15. **Farming.** Wheat field (tool 7) and carrot field (tool 8) zones on grass or dirt.
   Foraging wild wheat or wild carrots also drops one seed. Villagers with Farm priority
   reap ripe crops first, then sow seeds from the stockpile on empty field tiles; crops
   grow through 4 stages on their own (wheat 55 s, carrot 45 s per stage) and reaping drops
   3 crops plus 1 seed. The hoe speeds field work by 25%. Crops are saved. Art from the
   owner (crop stages, seeds, wild carrot, heart over tamed animals); ripe wheat and wild
   wheat still need redrawn art (ASSET_LIST #101, #109).
16. **Fighting and inspecting creatures.** Clicking a wolf or wild animal (Select tool, not
   playing) opens a card with its health and what it is doing. With a villager selected,
   that click also orders the villager to attack: they walk straight at the target and swing
   with their weapon until it is gone (CombatService). In Play mode a left click acts where
   the mouse points (attack, gather, pick up, drink); E still works. The equipped weapon (or
   tool) is drawn in the villager's hand. Wild wheat now uses the golden ripe-wheat art.
   There is no stamina stat yet; the card shows health and activity.
   *Built 2026-12-02:* a "Job" button on the villager card cycles Any / Gather / Craft /
   Farm / Build / Haul / Guard. A job sets that priority to 1, Haul to 3 and the rest off;
   Any resets every job to 3. Villagers look plain until given a job (Gather wears the
   lumberjack clothes, Farm the farmer clothes); mage classes still override.
   *#10 built 2026-12-02:* skill gains give XP (100 per skill point); level n needs
   40 + 20n XP, max 20. At level 10 a villager without a class takes the class of their
   best skill (Farm Biomancer, Gather Geomancer, Craft Cryomancer, Build or Arcana
   Pyromancer), wears its robe and gets a notice. Bonuses: Biomancer field and forage +30%,
   Geomancer mining +30%, Cryomancer crafting and research +30%, Pyromancer +50% damage on
   ordered attacks. The card shows "Name  Lv N".
17. **Guards fight wolves on their own** (built 2026-12-02). Villagers with Guard priority 1
   (job set to Guard) go after the wolf closest to camp within 15 tiles and fight it like an
   ordered attack (CombatService); they do not run to the fire. They pick up the best
   weapon from the stockpile when idle.
   *#11 cooking built 2026-12-02:* Stone Hearth recipes Cooked Meat (1 raw meat), Cooked
   Fish (1 fish) and Bread (3 wheat). Craft-priority villagers cook them on their own when
   the craft queue has nothing for the hearth and the ingredients are in the stockpile; they
   can also be queued from the Craft panel. Cooking uses the Craft priority (no new column).
