# Hybrid Renderer at 32 px Tiles — Design

Date: 2026-12-02
Status: approved by the owner in conversation (scale A + hybrid), built in milestones

## Intent

The owner's new reference art (props, wolf, layered villagers, tools) is drawn at about
twice the current scale. They chose a 32 px tile with villagers about 45 px tall, so the
map looks like their mockups (`art/preview/scale_options.png`, option A), and a hybrid
renderer (`art/preview/renderer_options.png`, option 1).

## Decisions (owner)

- Tile is 32 px. Villager about 45 px tall, wolf about 52 px long, pine about 81 px tall.
- Hybrid rendering: the ground is painted into EditableImage chunks, and only chunks near
  the screen exist. Trees, rocks, bushes, buildings, villagers and wolves are separate
  ImageLabels on top, sorted by their y so nearer things cover farther ones.

## Builder's calls

- **No upload needed yet.** Each distinct sprite becomes one small EditableImage shared by
  every ImageLabel that shows it (`UserArt.editableFor` already caches this way for
  villagers and wolves). Swapping to uploaded image assets later only changes where the
  image comes from.
- **Sprites as data.** `tools/make_game_sprites.py` turns `art/props`, `art/creatures`,
  `art/characters/layers` and `art/tools` into `src/client/Controllers/GameSprites.luau`
  using the same palette-plus-rows format as `UserSprites.luau`.
- **Ground stays 16 px per tile for now.** Zoom (`ZOOMS`) is in screen pixels per tile
  and sprite sizes are given in tiles, so the 32 px art only needs `W / 32` tiles; the
  ground texture keeps its 16 px per tile (each ground pixel shows twice as big as a
  sprite pixel) and the existing 2×2 chunks of 800×800 (about 10 MB). Chunk streaming
  (25×25-tile chunks, only those near the screen) moves to the native 32 px terrain pass
  (REVISIONS #8), the first time the ground needs 4× the pixels.
- **Objects leave the chunks.** Resource nodes and buildings are no longer baked into the
  chunk pixels; they become ImageLabels in the same layer as villagers and wolves, with
  ZIndex from their foot y. Only objects within the screen plus a margin have a label.
- **Buildings.** Building sprites are still the old 16 px code-drawn ones, shown at 2×
  until their art is redrawn at the new scale.
- **Villagers.** A villager's look is composed from layers (body, hair, outfit, head) into
  one 45 px sprite and cached per combination. The layered parts have no walk frames, so
  villagers bob one pixel while walking until walk cycles are drawn. Which body, hair and
  outfit each villager gets is derived from their id until the class system (REVISIONS #10)
  assigns outfits.
- **Wolves** use the new 52 px idle, walk, run and lunge sheets.

## Milestones

1. Sprite pipeline: generator and `GameSprites.luau`. No visible change.
2+3. Props layer: oak, pine, sapling, boulder, rock pile, berry bush and thicket nodes, plus
   grass decoration (dry grass, fern, flower bush on about 5% of empty grass), as culled,
   y-sorted ImageLabels with a soft ground shadow. Mana crystal, clay and reeds keep their
   old ground art until they get 32 px art. Buildings stay in the ground chunks for now.
   New wolf sheets (growl when standing, run when hunting or fleeing, walk when leaving,
   lunge when biting).
4. Villagers: the layered parts cut from the reference were not drawn on one shared canvas
   (hair and outfits could only be placed by guesswork, male faces lost their 1 px eyes at
   45 px), so villagers use the 14 full drawings in `art/characters/full` for now: plain,
   lumberjack, miner, farmer and cook for men and women, and the four mage classes. About
   half the clan is drawn as women (from the villager id). The procedural 8-frame walk
   (`UserArt.walkOf`) animates them. Map and villager cards show the same drawing. Layers
   come back once the owner draws them on one canvas (docs/ASSET_LIST.md A1-A38).

## Not in this work

Native 32 px terrain art, walk cycles for layered villagers, redrawn buildings, uploaded
image assets, the rogue outfit and the sickle blade (both lost to the reference's fake
checker background).

## Risk

None of this can be run outside Roblox Studio here; each milestone is checked only with
`rojo build`. The owner tests in Studio after each milestone.
