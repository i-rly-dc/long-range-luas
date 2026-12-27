import argparse
import shutil
import subprocess
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
PREFLT, FLIGHT, RECOVR = "preflt/preflt.lua", "flight/QFlght.lua", "recovr/recovr.lua"

WIDTH, HEIGHT = 128, 64
FORCE = INVERS = 2
ERASE = RIGHT = 4
STANDARD, TINY, SMALL, MIDDLE, DOUBLE = 0x000, 0x100, 0x200, 0x300, 0x400
FONT_SHEETS = {
    STANDARD: ("font_05x07.png", 5, 8, 7),
    TINY: ("font_03x05.png", 3, 5, 5),
    SMALL: ("font_04x06.png", 5, 7, 6),
    MIDDLE: ("font_08x10.png", 8, 12, 12),
    DOUBLE: ("font_10x14.png", 10, 16, 16),
}

CLEAR, CARD, BEZEL, OFF, LIT, TITLE, CAPTION = range(7)
PALETTE = [(255, 0, 255), (24, 25, 28), (40, 42, 47), (8, 10, 14), (226, 238, 255), (236, 238, 242), (150, 156, 166)]
CELL, BORDER, GAP, CORNER = 4, 14, 32, 20
PANEL_WIDTH, PANEL_HEIGHT = WIDTH * CELL + 2 * BORDER, HEIGHT * CELL + 2 * BORDER

NO_DATA = ("nodata", "NO DATA", "NOTHING LINKED YET")
HEADER = [
    (DOUBLE, 4, 48, TITLE, "LONG RANGE LUAS"),
    (STANDARD, 3, 142, CAPTION, "TELEMETRY SCREENS FOR LONG RANGE FPV"),
    (SMALL, 2, 179, CAPTION, "EDGETX  /  128X64 B&W  /  EXPRESSLRS  /  BETAFLIGHT + INAV"),
]
GIFS = {
    "header": (19, 0.2, HEADER, [
        (PREFLT, "locking", "PRE-FLIGHT", "LINK, BATTERIES AND GPS BEFORE TAKE-OFF"),
        (FLIGHT, "turning", "FLIGHT", "ATTITUDE, SPEED, ALTITUDE AND HOME"),
        (RECOVR, "out", "RECOVER", "DISTANCE, DIRECTION AND A QR OF THE LAST FIX"),
    ]),
    "preflt": (24, 0.5, [], [
        (PREFLT, *NO_DATA),
        (PREFLT, "locking", "GPS LOCKING", "ON THE BENCH, SATS COMING IN"),
        (PREFLT, "unplugged", "LOST", "UNPLUGGED: LAST PACKET HELD"),
    ]),
    "flight": (19, 0.2, [], [
        (FLIGHT, *NO_DATA),
        (FLIGHT, "turning", "TURNING HOME", "3.8 KM OUT, 1.2 KM UP"),
        (FLIGHT, "lost", "LOST", "LAST PACKET HELD"),
    ]),
    "recovr": (18, 0.5, [], [
        (RECOVR, *NO_DATA),
        (RECOVR, "out", "FLYING OUT", "LIVE POSITION"),
        (RECOVR, "saved", "SAVED", "AFTER A RADIO REBOOT"),
    ]),
    "reconnect": (18, 0.5, [], [
        (RECOVR, "saved", "SAVED", "AFTER A CRASH AND A RADIO REBOOT"),
        (RECOVR, "nofix", "QUAD BACK, NO GPS FIX", "THE SAVED POSITION STAYS"),
        (RECOVR, "newfix", "GPS FIX", "THE NEW POSITION TAKES OVER"),
    ]),
    "nextquad": (18, 0.5, [], [
        (RECOVR, "nextquad", "LANDED, NEXT QUAD", "CLEAN SCREEN, SATS COMING IN"),
        (RECOVR, "crashback", "CRASHED, QUAD IS BACK", "POSITION AND QR CODE STAY"),
    ]),
    "crashes": (18, 0.5, [], [
        (RECOVR, "search", "SEARCHING WITH THE NEXT QUAD", "MAIN SCREEN"),
        (RECOVR, "searchenter", "PRESS ENTER", "THE CRASH POSITION AND BACK"),
    ]),
}


class Font:
    def __init__(self, path, width, step, height):
        sheet = Image.open(path).convert("L")
        self.height = height
        self.glyphs = {}
        blank = [True] * step
        cells = ((x, y) for y in range(0, sheet.height, step) for x in range(0, sheet.width - width + 1, width))
        for code, (left, top) in enumerate(cells, ord(" ")):
            columns = [[sheet.getpixel((x, top + y)) == 0 for y in range(step)] for x in range(left, left + width)]
            self.glyphs[chr(code)] = [c for c in columns if width == 3 or c != blank]

    def width(self, text):
        return sum(len(self.glyphs[c]) + 1 for c in text)


class Screen:
    def __init__(self, fonts):
        self.fonts = fonts
        self.pixels = bytearray([OFF]) * (WIDTH * HEIGHT)

    def dot(self, x, y, flags):
        if 0 <= x < WIDTH and 0 <= y < HEIGHT:
            at = y * WIDTH + x
            lit = flags & FORCE or (not flags & ERASE and self.pixels[at] == OFF)
            self.pixels[at] = LIT if lit else OFF

    def fill(self, x, y, width, height, flags):
        for row in range(y, y + height):
            for column in range(x, x + width):
                self.dot(column, row, flags)

    def rect(self, x, y, width, height, flags):
        self.fill(x, y, width, 1, flags)
        self.fill(x, y + height - 1, width, 1, flags)
        self.fill(x, y + 1, 1, height - 2, flags)
        self.fill(x + width - 1, y + 1, 1, height - 2, flags)

    def line(self, x1, y1, x2, y2, pattern, flags):
        across, down = abs(x2 - x1), abs(y2 - y1)
        steep = down > across
        long, short = (down, across) if steep else (across, down)
        step_x, step_y = (x2 > x1) - (x2 < x1), (y2 > y1) - (y2 < y1)
        x, y, error = x1, y1, long // 2
        for _ in range(long + 1):
            if pattern >> ((y if steep else x) % 8) & 1:
                self.dot(x, y, flags)
            error += short
            turn = error >= long
            error -= long if turn else 0
            x += step_x if turn or not steep else 0
            y += step_y if turn or steep else 0

    def text(self, x, y, flags, text):
        font = self.fonts[flags & 0xF00]
        inverted = bool(flags & INVERS)
        if flags & RIGHT:
            x -= font.width(text)
        large = font.height >= 12
        rows = range(-1 if inverted and not large else 0, font.height + (not large))
        for character in text:
            columns = font.glyphs[character]
            if inverted and x > 0:
                self.column(x - 1, y, rows, [], inverted)
            for i, column in enumerate(columns):
                self.column(x + i, y, rows, column, inverted)
            self.column(x + len(columns), y, rows, [], inverted)
            x += len(columns) + 1

    def column(self, x, y, rows, bits, inverted):
        for row in rows:
            lit = 0 <= row < len(bits) and bits[row]
            self.dot(x, y + row, FORCE if lit != inverted else ERASE)


def draw_screen(fonts, calls):
    screen = Screen(fonts)
    for call in calls:
        kind, *values = call.split("\t")
        if kind == "text":
            screen.text(*map(int, values[:3]), values[3])
        else:
            getattr(screen, kind)(*map(int, values))
    return screen.pixels


def run_script(lua, script, scene, seconds, step):
    command = [lua, ROOT / "tools/screens.lua", ROOT / script, scene, str(seconds), str(step)]
    output = subprocess.run(command, check=True, stdout=subprocess.PIPE, text=True).stdout
    return [frame.splitlines() for frame in output.split("\nframe\n")[:-1]]


def write_text(image, font, scale, centre, top, colour, text):
    left = centre - (font.width(text) - 1) * scale // 2
    draw = ImageDraw.Draw(image)
    for character in text:
        for column in font.glyphs[character]:
            for row, lit in enumerate(column):
                if lit:
                    y = top + row * scale
                    draw.rectangle((left, y, left + scale - 1, y + scale - 1), fill=colour)
            left += scale
        left += scale


def draw_card(fonts, header, panels):
    margin, top, below = (56, 247, 135) if header else (36, 36, 113)
    size = 2 * margin + len(panels) * (PANEL_WIDTH + GAP) - GAP, top + PANEL_HEIGHT + below
    card = Image.new("P", size, CLEAR)
    card.putpalette([channel for colour in PALETTE for channel in colour])
    draw = ImageDraw.Draw(card)
    draw.rounded_rectangle((0, 0, size[0] - 1, size[1] - 1), CORNER, fill=CARD)
    for name, scale, y, colour, text in header:
        write_text(card, fonts[name], scale, size[0] // 2, y, colour, text)
    corners = []
    for i, (_, _, title, caption) in enumerate(panels):
        left = margin + i * (PANEL_WIDTH + GAP)
        bottom = top + PANEL_HEIGHT
        draw.rounded_rectangle((left, top, left + PANEL_WIDTH - 1, bottom - 1), CORNER // 2, fill=BEZEL)
        write_text(card, fonts[STANDARD], 3, left + PANEL_WIDTH // 2, bottom + 28, TITLE, title)
        write_text(card, fonts[SMALL], 2, left + PANEL_WIDTH // 2, bottom + 62, CAPTION, caption)
        corners.append((left + BORDER, top + BORDER))
    return card, corners


def paste_screen(frame, corner, pixels, grid):
    small = Image.frombytes("L", (WIDTH, HEIGHT), bytes(pixels))
    large = small.resize((WIDTH * CELL, HEIGHT * CELL), Image.Resampling.NEAREST)
    large.paste(OFF, mask=grid)
    frame.paste(large, corner)


def make_gif(name, fonts, lua, folder):
    seconds, step, header, panels = GIFS[name]
    card, corners = draw_card(fonts, header, panels)
    grid = Image.new("1", (WIDTH * CELL, HEIGHT * CELL))
    grid.putdata([x % CELL == CELL - 1 or y % CELL == CELL - 1 for y in range(grid.height) for x in range(grid.width)])
    recordings = [run_script(lua, script, scene, seconds, step) for script, scene, _, _ in panels]
    frames = []
    for calls in zip(*recordings, strict=True):
        frame = card.copy()
        for corner, drawn in zip(corners, calls, strict=True):
            paste_screen(frame, corner, draw_screen(fonts, drawn), grid)
        frames.append(frame)
    path = folder / f"{name}.gif"
    frames[0].save(path, save_all=True, append_images=frames[1:], duration=round(step * 1000), loop=0,
                   transparency=CLEAR, disposal=1, optimize=False)
    print(f"{path}: {len(frames)} frames, {path.stat().st_size // 1024} KB")


def main():
    parser = argparse.ArgumentParser(description="Draw the animated screens from the real scripts.")
    parser.add_argument("names", nargs="*", metavar="NAME", help=f"any of {', '.join(GIFS)} (default: all)")
    parser.add_argument("--fonts", type=Path, required=True, help="radio/src/fonts/std of an EdgeTX checkout")
    parser.add_argument("--lua", default="lua5.3", help="a Lua 5.2 or 5.3 program (default: lua5.3)")
    parser.add_argument("--out", type=Path, required=True, help="folder for the GIFs")
    options = parser.parse_args()
    unknown = set(options.names) - set(GIFS)
    if unknown:
        parser.error(f"unknown GIF: {', '.join(sorted(unknown))}")
    if shutil.which(options.lua) is None:
        parser.error(f"Lua not found: {options.lua}")
    missing = [sheet for sheet, *_ in FONT_SHEETS.values() if not (options.fonts / sheet).is_file()]
    if missing:
        parser.error(f"not in {options.fonts}: {', '.join(missing)}")
    fonts = {size: Font(options.fonts / sheet, *shape) for size, (sheet, *shape) in FONT_SHEETS.items()}
    options.out.mkdir(parents=True, exist_ok=True)
    for name in options.names or GIFS:
        make_gif(name, fonts, options.lua, options.out)


if __name__ == "__main__":
    main()
