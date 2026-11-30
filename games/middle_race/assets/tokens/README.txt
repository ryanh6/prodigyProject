Role tokens: one PNG per role, named after the role in lower case (with.png, mirror.png, ...).

Every token is drawn on the SAME portrait canvas so they can be swapped freely and never get squashed:

  size      192 x 279 px (width / height = MiddleRacePieceView.ASPECT), transparent background
  baseline  the pedestal's bottom edge sits on the bottom row (about 2 px of margin)
  pedestal  the same shape and size in every token (foot about 104 px wide)
  margins   the artwork may reach the left and right edges (Delete's particles do)

Stored at about 3x the largest size a token is shown at on the 1280x720 canvas (the draft
picker, 94 px tall). To make a new one: paint it on that canvas, or crop your source to the same
shape and run  python tools/shrink_art.py games/middle_race/assets/tokens --max-height 279

Every token now has final art. Push, With and Quick had their busts enlarged above the pedestal (tools/enlarge_bust.py) to match the others. New ones are made from the full-size source icons by cropping to
the artwork and scaling so the pedestal foot is 104 px wide, then standing them on the bottom row. tests/test_components.gd checks that every role's token has this shape.
