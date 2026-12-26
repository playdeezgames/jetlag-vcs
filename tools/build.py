#!/usr/bin/env python3
"""Builds build/jetlag.a26 (4K) and build/names.txt. Uses the VCS Emulator's assembler."""
import math, pathlib, re, sys

HERE = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(HERE.parent / "vcs-emulator" / "tools"))
from asm import Assembler


def palette():
    """The emulator's NTSC colours (vcs/video.odin)."""
    out = []
    for i in range(128):
        hue, luma = i >> 3, i & 7
        y, u, v = .02 + luma * .13, 0, 0
        if hue:
            a = math.radians(180 - (hue - 1) * 26.2)
            y, u, v = .16 + luma * .105, .2 * math.cos(a), .2 * math.sin(a)
        elif not luma: y = 0
        out.append([min(1, max(0, c)) * 255 for c in (y + 1.14 * v, y - .395 * u - .581 * v, y + 2.032 * u)])
    return out


PALETTE = palette()
def color(rgb):
    want = rgb >> 16, rgb >> 8 & 255, rgb & 255
    return 2 * min(range(8, 128), key=lambda i: sum((a - b) ** 2 for a, b in zip(PALETTE[i], want)))


# The original's colours (jetlag/src/game/render.odin)
WHITE, GREY = 14, 10
YELLOW, GOLD, RED, BLUE, GREEN = color(0xffff55), color(0xffaa00), color(0xd02020), color(0x0000aa), color(0x55ff55)
DARK_GREEN = color(0x005500)
FLASH = color(0xff6040)
NAMES = dict(WALL=BLUE, HEAD=RED, HEAD_FLASH=FLASH, TAIL_COLOR=YELLOW, COIN=GOLD, SCORE_COLOR=GREY, BOMBS=3, CARD_TIME=22)

GLYPHS = " 0123456789"
FONT = {
    "0": "### #.# #.# #.# ###", "1": ".#. ##. .#. .#. ###", "2": "### ..# ### #.. ###", "3": "### ..# .## ..# ###",
    "4": "#.# #.# ### ..# ..#", "5": "### #.. ### ..# ###", "6": "### #.. ### #.# ###", "7": "### ..# ..# .#. .#.",
    "8": "### #.# ### #.# ###", "9": "### #.# ### ..# ###", " ": "... ... ... ... ...",
    "A": ".#. #.# ### #.# #.#", "B": "##. #.# ##. #.# ##.", "C": "### #.. #.. #.. ###", "E": "### #.. ##. #.. ###",
    "F": "### #.. ##. #.. #..", "G": "### #.. #.# #.# ###", "H": "#.# #.# ### #.# #.#", "I": "### .#. .#. .#. ###",
    "J": "..# ..# ..# #.# ###", "K": "#.# #.# ##. #.# #.#", "L": "#.. #.. #.. #.. ###", "N": "##. #.# #.# #.# #.#",
    "O": "### #.# #.# #.# ###", "P": "### #.# ### #.. #..", "R": "### #.# ##. #.# #.#", "S": "### #.. ### ..# ###",
    "T": "### .#. .#. .#. .#."}
ORDER = "0123456789 " + "".join(sorted(k for k in FONT if k.isalpha()))
code = ORDER.index

# frames, voice << 4 | volume, pitch. The notes are those of jetlag/tools/gen_sfx.py.
SFX = {"TURN": [(2, 0x46, 20), (2, 0x44, 15)],
       "DEATH": [(3, 0x8F, 3), (4, 0x8D, 7), (5, 0x8B, 12), (6, 0x89, 17), (8, 0x86, 23), (10, 0x83, 30)],
       "COIN": [(3, 0x48, 15), (3, 0x48, 11), (3, 0x44, 11)],
       "BANK": [(4, 0x48, 29), (4, 0x48, 23), (4, 0x48, 19), (6, 0x48, 14), (4, 0x44, 14)],
       "BOMB": [(4, 0xCC, 23), (4, 0xCC, 31), (5, 0x6C, 8), (6, 0x6A, 11), (4, 0x65, 11)]}


def cards():
    """lines to a row, fade, left colour, right colour, number or 0, ten characters"""
    def card(tall, fade, left, right, source, text):
        return [str(tall), str(fade & 255), str(left), str(right), source] + [str(code(c)) for c in text.ljust(10)]
    prompt = card(2, 0, GREY, GREY, "0", "PRESS FIRE")
    # The first 8 colours of a hue go from dark to light, so a fade of -2 darkens each row of the letters.
    title = (card(7, -2, YELLOW | 14, YELLOW | 14, "0", "  JETLAG")
             + card(2, 0, GREY, WHITE, "high", "HIGH") + card(2, 0, GREEN, WHITE, "bank", "BANK") + prompt + ["0", "TITLE_FILL"])
    results = (card(5, 0, YELLOW, WHITE, "score", "SCORE") + card(2, 0, GREY, WHITE, "high", "HIGH")
               + card(2, 0, GOLD, WHITE, "kept", "KEPT") + card(2, 0, GREEN, WHITE, "bank", "BANK") + prompt + ["0", "RESULTS_FILL"])
    return title, results


def table(name, values):
    values = list(values)
    return f"{name}:\n" + "".join("\t.byte " + ", ".join(map(str, values[i:i + 16])) + "\n" for i in range(0, len(values), 16))


def place(column):
    """A column's playfield register and bit, within its half."""
    c = column % 20
    return (0, 16 << c) if c < 4 else (1, 128 >> c - 4) if c < 12 else (2, 1 << c - 12)


def tables():
    title, results = cards()
    sounds, starts = [0], {}
    for name, notes in SFX.items():
        starts["SFX_" + name] = len(sounds)
        for n, v, f in notes: sounds += [n, v, f]
        sounds.append(0)
    names = starts | dict(SPACE=code(" "), GLYPHS=len(ORDER), TITLE_CARD=1, RESULTS_CARD=1 + len(title))
    out = table("SFX", sounds) + table("CARDS", ["0"] + title + results)
    bits = lambda c, r: [int(p == "#") for p in FONT[c].split()[r]]
    normal = lambda b: b[0] * 4 + b[1] * 2 + b[2]
    back = lambda b: b[0] * 2 + b[1] * 4 + b[2] * 8
    out += table("FONT", [normal(bits(c, r)) * 17 for r in range(5) for c in ORDER])
    out += table("FONT_BACK", [back(bits(c, r)) * 17 for r in range(5) for c in ORDER])
    # One page, so that no read takes an extra cycle.
    data, out = out, ".org $FE00\n"
    out += table("REG", [place(c)[0] for c in range(40)])
    out += table("LEFT", [place(c)[1] if c < 20 else 0 for c in range(40)])
    out += table("RIGHT", [place(c)[1] if c >= 20 else 0 for c in range(40)])
    out += table("SHAPE", [0xF0 if 2 <= r <= 7 else 0 for r in range(31)])
    out += table("MOVE", [7 - r if 3 <= r <= 7 else 5 for r in range(31)])
    coin = [0, GOLD, YELLOW, YELLOW, GOLD, 0]
    rich = [GREEN, GREEN, DARK_GREEN, DARK_GREEN, GREEN, GREEN]
    out += table("COLORS", [c for line in range(6) for c in (0, WHITE, coin[line], rich[line])])
    return names, data, out


def wait(cycles):
    """That many cycles; only A and the flags change."""
    return "\tlda tmp\n" * (cycles % 2) + "\tnop\n" * ((cycles - 3 * (cycles % 2)) // 2)


def build_text():
    """One row of ten characters into the six playfield bytes."""
    out = ""
    for half in range(2):
        a = [f"ch+{half * 5 + i}" for i in range(5)]
        t = [f"tb+{half * 15 + i * 5}" for i in range(3)]
        out += f"\tldy {a[0]}\n\tlda (fr),y\n\tand #$F0\n\tsta {t[0]},x\n"
        for font, high, low, to in ("fn", a[1], a[2], t[1]), ("fr", a[4], a[3], t[2]):
            out += (f"\tldy {high}\n\tlda ({font}),y\n\tand #$F0\n\tsta tmp\n"
                    f"\tldy {low}\n\tlda ({font}),y\n\tand #$0F\n\tora tmp\n\tsta {to},x\n")
    return out


def main():
    names, data, page = tables()
    fills = {"TITLE_FILL": 20, "RESULTS_FILL": 4}
    if (HERE / "tools/fills.txt").exists():
        fills = {k: int(v) for k, v in (l.split() for l in open(HERE / "tools/fills.txt"))}
    text = "".join(f"{k} = {v}\n" for k, v in (NAMES | names | fills).items()) + (HERE / "src/cart.asm").read_text()
    text = re.sub(r";WAIT(\d+)\n", lambda m: wait(int(m[1])), text).replace(";BUILD\n", build_text()).replace(";DATA\n", data).replace(";TABLES\n", page)
    a = Assembler(text)
    image = a.run()
    if min(image) < 0xF000 or max(image) > 0xFFFF: sys.exit("outside the cartridge")
    (HERE / "build").mkdir(exist_ok=True)
    (HERE / "build/jetlag.a26").write_bytes(bytes(image.get(i, 0xFF) for i in range(0xF000, 0x10000)))
    (HERE / "build/names.txt").write_text("".join(f"{k} {v}\n" for k, v in a.names.items()))
    print(len(image), "of 4096 bytes used; the board's kernel is", hex(a.names["row_top"]), "to", hex(a.names["bottom"]))


main()
