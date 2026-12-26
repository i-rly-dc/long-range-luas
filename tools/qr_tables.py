import re
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "recovr/recovr.lua"

SIZE = 25
DATA_CODEWORDS = CHECK_CODEWORDS = 22
LEVEL_Q = 0b11
MASK = 0
ALIGNMENT = 18
NIBBLES_PER_ROW = 8


def field_tables():
    exps, value = [], 1
    for _ in range(255):
        exps.append(value)
        value = value << 1 ^ (0x11D if value & 0x80 else 0)
    logs = {value: power for power, value in enumerate(exps)}
    return exps, logs


EXPS, LOGS = field_tables()


def generator_logs():
    poly = [1]
    for power in range(CHECK_CODEWORDS):
        shifted = [EXPS[(LOGS[c] + power) % 255] if c else 0 for c in poly]
        poly = [a ^ b for a, b in zip([*poly, 0], [0, *shifted], strict=True)]
    return [LOGS[c] for c in poly[1:]]


def masked(row, column):
    return (row + column) % 2 == 0


def format_bits():
    data = LEVEL_Q << 3 | MASK
    rest = data << 10
    for bit in range(14, 9, -1):
        if rest >> bit & 1:
            rest ^= 0x537 << bit - 10
    return (data << 10 | rest) ^ 0x5412


def fixed_modules():
    fixed = {}
    for top, left in ((0, 0), (0, SIZE - 7), (SIZE - 7, 0)):
        for row in range(top - 1, top + 8):
            for column in range(left - 1, left + 8):
                if 0 <= row < SIZE and 0 <= column < SIZE:
                    ring = max(abs(row - top - 3), abs(column - left - 3))
                    fixed[row, column] = ring not in (2, 4)
    for i in range(8, SIZE - 8):
        fixed[6, i] = fixed[i, 6] = i % 2 == 0
    for row in range(ALIGNMENT - 2, ALIGNMENT + 3):
        for column in range(ALIGNMENT - 2, ALIGNMENT + 3):
            fixed[row, column] = max(abs(row - ALIGNMENT), abs(column - ALIGNMENT)) != 1
    bits = format_bits()
    beside_corner = [(i, 8) for i in (0, 1, 2, 3, 4, 5, 7, 8)] + [(8, i) for i in (7, 5, 4, 3, 2, 1, 0)]
    beside_others = [(8, SIZE - 1 - i) for i in range(8)] + [(SIZE - 7 + i, 8) for i in range(7)]
    for places in (beside_corner, beside_others):
        for i, place in enumerate(places):
            fixed[place] = bool(bits >> i & 1)
    fixed[SIZE - 8, 8] = True
    return fixed


def data_modules(fixed):
    upward = True
    for right in (*range(SIZE - 1, 6, -2), 5, 3, 1):
        for row in range(SIZE - 1, -1, -1) if upward else range(SIZE):
            for column in (right, right - 1):
                if (row, column) not in fixed:
                    yield row, column
        upward = not upward


def build():
    fixed = fixed_modules()
    base = [0] * (SIZE * NIBBLES_PER_ROW)
    for row in range(SIZE):
        for column in range(SIZE):
            if fixed.get((row, column), masked(row, column)):
                base[row * NIBBLES_PER_ROW + column // 4] += 1 << column % 4
    order = []
    places = list(data_modules(fixed))
    for row, column in places[:8 * (DATA_CODEWORDS + CHECK_CODEWORDS)]:
        weight = 1 << column % 4
        order += [row * NIBBLES_PER_ROW + column // 4 + 1, 8 + (-weight if masked(row, column) else weight)]
    return order, base


def lua_string(values):
    plain = "".join(chr(v) if 32 <= v < 127 and chr(v) not in '"\\' else f"\\{v:03d}" for v in values)
    return f'"{plain}"'


def reed_solomon():
    register = [f"e{i}" for i in range(1, CHECK_CODEWORDS + 1)]
    stored = ",".join(f"V[{DATA_CODEWORDS + i}]" for i in range(1, CHECK_CODEWORDS + 1))
    names = ",".join(register)
    lines = [f"  local {names} = {stored}", "  for i = i0, i1 do", "    local f = bxor(V[i], e1)", "    if f == 0 then",
             f"      {names} = {','.join(register[1:])},0", "    else", "      local l = byte(LOGS, f) + 1"]
    for i, power in enumerate(generator_logs()):
        term = f"byte(EXPS, l + {power})"
        following = register[i + 1:i + 2]
        lines.append(f"      {register[i]} = " + (f"bxor({following[0]}, {term})" if following else term))
    return "\n".join([*lines, "    end", "  end", f"  {stored} = {names}"])


def replace(text, pattern, new):
    text, count = re.subn(pattern, lambda found: found[1] + new + found[2], text, flags=re.S | re.M)
    if count != 1:
        raise SystemExit(f"{SCRIPT}: {count} places for {pattern}")
    return text


def main():
    order, base = build()
    tables = {"ORD": order, "BASE": base, "EXPS": EXPS * 2, "LOGS": [LOGS[v] for v in range(1, 256)]}
    before = SCRIPT.read_text()
    text = before
    for name, values in tables.items():
        text = replace(text, rf'^(local {name} += )"[^\n]*"( +--[^\n]*)$', lua_string(values))
    text = replace(text, r"^(local function encR\(i0, i1\)\n).*?(\nend$)", reed_solomon())
    SCRIPT.write_text(text)
    print("changed" if text != before else "already up to date")


if __name__ == "__main__":
    main()
