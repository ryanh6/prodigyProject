# Builds assets/shared/fonts/TexturinaScore.ttf, the score face (ScoreStyle): Texturina (SIL OFL) pinned at
# weight 900 and its display optical size (72), renamed so it is not mistaken for the full family.
#   python3 tools/make_score_font.py Texturina[opsz,wght].ttf assets/shared/fonts/TexturinaScore.ttf
# (Texturina: https://github.com/google/fonts/tree/main/ofl/texturina). ScoreStyle turns on its lining figures.
import sys
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer

src, dst = sys.argv[1], sys.argv[2]
font = instancer.instantiateVariableFont(TTFont(src), {"wght": 900, "opsz": 72})
for record in font["name"].names:
    if record.nameID in (1, 4, 16):
        record.string = str(record.toUnicode()).replace("Texturina", "Texturina Score")
    elif record.nameID == 6:
        record.string = str(record.toUnicode()).replace("Texturina", "TexturinaScore")
font.save(dst)
