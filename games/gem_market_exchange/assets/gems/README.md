# Loose gem artwork (stored for later)

One transparent picture per gem, trimmed to the gem's outline (longest side 512 px). Nothing loads these yet:
they are here for upcoming work (zone icons, a deck animation, score effects, new gem kinds; see ../../ROADMAP.md).

| File | Gem | Card kind today? |
| --- | --- | --- |
| amethyst.png | purple trillion | yes (amethyst) |
| diamond.png | pale-blue brilliant | yes (diamond) |
| emerald.png | green emerald cut | yes (emerald) |
| ruby.png | red square cut | yes (ruby) |
| sapphire.png | blue octagon | yes (sapphire) |
| topaz.png | orange-gold cushion | not yet |
| opal.png | turquoise oval | not yet |
| jade.png | green marquise | not yet |
| obsidian.png | black rough stone | not yet |

When one is used in the UI, prefer `load()` inside the screen over `preload()`, and run
`python tools/shrink_art.py games/gem_market_exchange/assets/gems --max-height N` for the size it is shown at.
