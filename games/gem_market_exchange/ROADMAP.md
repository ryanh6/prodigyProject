# Gem Market Exchange: ideas for later

Written down on 2026-11-27 so nothing gets lost. Nothing here is built yet. Each idea notes where it plugs into the
current code, what it needs from you (art, decisions), and roughly how big it is.

**Build order.** The art-only items (4, 5, 7) can be done any time and each is a few lines of code. Do 6 together with
5, because both change the layout. The buddy system (8) is decided and can be built whenever you want it. Infinite
rounds (3) still has open questions.

---

## 1. More cards in the deck

**Ready now.** Add entries at the end of `GemMarketCards.CARDS` (`logic/cards.gd`) and add a picture
`<gem>_<number>.png` in `assets/cards/`. Never reorder the list: saved matches store a card's position in it. The deck,
the bots and the art lookup all follow the list automatically. A round still deals 13 cards (9 players, 3 common,
1 discard). Extra cards stay in the deck, with their count shown under it, until the next shuffle.

- Needs: the card pictures. Until a picture exists, the card shows as a plain labelled card ("Ruby +3").
- Decide: whether extra cards should ever come into play (for example, a "draw from the deck" swap option). Today they
  only sit in the deck.

## 2. More gemstones

**Small: code plus art.** Add a constant and a `KINDS` entry in `cards.gd`, then cards of that gem as in 1.

- Decide how the new gem scores. Today amethyst and diamond score flat, while emerald, sapphire and ruby multiply by
  matching common-zone cards (`is_multiplied`). If a new gem has its own rule, it goes in `card_points`.
- Cursed mode works for any gem automatically (it compares gems).
- Bots work automatically (they score with `card_points`).
- Needs: card pictures, and gem colours for any future gem icons.

## 3. Infinite rounds (play until a points limit) (open questions still undecided as of 2026-11-27)

**Medium: rules work.** Today the match ends after `total_rounds()` (the "Rounds" option). The new mode replaces that
check in `_finish_if_done` with a limit check.

- **Options to add:** a mode choice ("fixed rounds" or "until a limit"); a high limit (points); a low limit (negative
  points); what reaching a limit does ("ends the game" or "knocks the player out"); and, for knock-outs, how many
  players are left when the game ends.
- **The catch with knock-outs:** the game is built for exactly 9 players and 13 cards. A knocked-out player's seat
  must be skipped in the draft order (`snake_order`) and in the deal, so the deal gives out fewer cards and leaves more
  in the deck. The bots, the board layout (empty seat slots) and the player strip (greyed-out seat) all need to
  handle missing players.
- **Open questions:**
  - With knock-outs, does the high limit win the game outright, or knock that player out "as a winner"?
  - If several players cross a limit in the same round, who wins, or who goes out first?
  - With "until a limit", the round counter shows "Round 5" with no total.

## 4. Cursed gem visuals

**Small: art plus a few lines.** Cursed mode already shows a "Cursed zone" text label under the discard
(`GemMarketBoard.set_cursed`) and names the cursed gem in the status line after the reveal.

- Ideas: a tint or glow on the cursed-zone card; a mark on each cursed player's card at the reveal; and an icon
  (see 7) in place of the text label.
- The reveal already flips the cursed zone first (`_play_reveal`), so that is the place to add a mark or effect as
  each cursed card turns over. `GemMarketCards.is_cursed(card, cursed_card)` says which cards it hits.
- Needs: the art (a glow or overlay image, an icon).

## 5. Smaller table (the new 3D-looking board)

**Small to medium.** Swap the art in `assets/board.png`, then update the slot measurements at the top of `ui/board.gd`
(`ART_SIZE`, `SLOT_SIZE`, `COMMON_SLOT_LEFTS`, `DISCARD_LEFT`, the `PLAYER_ROW_*` values, `CENTRE_AREA` for the deck,
`NOTE_AREA`, `CURSED_AREA`). Every card, the deck and the strip alignment follow those numbers.

- If the new art is in perspective (3D-looking), the slots are no longer plain rectangles in a row. The cards may then
  need a slight tilt or scale per slot, and the code above would need to support that.
- Do it together with 6, since both change the page layout.
- Needs: the new board art, plus a note of where each slot sits in it (I can measure from the picture).

## 6. Current-player turn display like Middle Race

**Medium: layout work.** Middle Race shows whose turn it is in a "turn area": the player's portrait glides out of the
roster into the middle of the page (`PlayerPanel.glide_to`, see `games/middle_race/ui/middle_race_screen.gd`, around
"turn area").

- Gem Market would need room for that area, so the board and the player strip shrink or move. The screen's page
  layout is `_resize_page` / `_align_roster` in `ui/gem_market_exchange_screen.gd`.
- The strip is aligned under the board's slots today. If the board gets smaller, the strip spacing follows
  (`_align_roster` already handles that).
- In hot-seat, the turn area is also a natural place to show the current player's own card bigger.
- Needs: a layout sketch (where the board, the strip and the turn area go).

## 7. Zone icons: discard, buyer, cursed

**Small: art plus a few lines.** Small icons on the board marking each zone, in place of (or next to) the text labels.

- "Buyer zone" is the common zone (the three cards top left), confirmed.
- Where they go: `ui/board.gd` already has label positions for the common zone (`NOTE_AREA`) and under the discard
  (`CURSED_AREA`). An icon is a `TextureRect` placed the same way. The cursed icon replaces the discard icon in
  cursed mode (`set_cursed`).
- Needs: the three icon images (transparent PNGs).

## 8. Buddy system

**Medium: rules plus UI.** At the start of the game each player draws a random card naming another player (their
buddy). At the end of the game, your score is multiplied by your buddy's score.

- **Decided (2026-11-27):**
  - Everyone has a different buddy and nobody draws themselves. It is a shuffled one-to-one assignment with no
    player matched to themselves (in maths terms, a derangement).
  - Your buddy is known only to you, until the end-of-game reveal.
  - Final score = your score × your buddy's score, exactly as multiplied: two negatives make a positive
    (−10 × −5 = +50), and a buddy on 0 makes your score 0.
- **Rules:**
  - The buddies are drawn from the host's first deal seed (like the cards), so they stay secret and come out the
    same in replays. Keep reshuffling until no one has themselves, or use a shuffle that never pairs a player with
    themselves.
  - Each player's buddy is stored with that player and sent only to them (`events_for_player`,
    `snapshot_for_player`), the same way your own card is today.
  - The final scoring in `_finish_if_done` applies the multipliers when `final` is true, all at once from the
    pre-multiplication scores (so one player's multiplied score never feeds into someone else's).
  - Bots would need to factor it in: they want their buddy's score high when their own is positive, and low or
    negative in some cases. That makes the bot strategy interesting.
- **UI:** a "buddy draw" at the start (the new deck animation can deal a card per player), your buddy shown somewhere
  private (near your card, or in the turn area from 6), and a reveal step at the end showing each player's buddy and
  the multiplication.
- **Still to think about:**
  - With many rounds, or with infinite rounds (3), the multiplied scores get very large.
  - How buddies work if a player is knocked out (3).
- Needs: buddy card art (or it can reuse the player portraits on a card).

## 9. Stronger bots

**Medium: AI work.** Since passing was removed, Medium and Hard are only slightly better than Easy. Over 1,800
matches against eight Easy bots they score about 0.2 to 0.7 points a match more, depending on the seeds, which is
hard to tell apart from luck. Every turn is a forced swap, so "keep a good card" is no longer an option. Today's
bots don't plan around that: for example, they don't send a good card to the player who will swap with them later
in the snake order, which would get it back.

- Ideas:
  - Look ahead in the snake order: who moves next, and who could take the card back.
  - Track which cards other players are likely holding from the public swap log.
  - For Hard, a deeper search over the remaining turns.
- The strength test in `tests/test_bots.gd` only checks that Medium and Hard beat Easy on average. Once the bots are
  stronger, raise its bar again (it measures over 1,800 matches, because the scores are noisy).
