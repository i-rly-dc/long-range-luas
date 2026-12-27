# Animated screens

`gifs.py` runs the real scripts on a PC with made-up flights and draws what they show as GIFs. `screens.lua` stands in for the radio and holds the flights.

| Name | Shows |
|---|---|
| `header` | preflt, QFlght and recovr side by side |
| `preflt` | no data, GPS locking, link lost |
| `flight` | no data, turning home, link lost |
| `recovr` | no data, flying out, saved after a radio reboot |
| `reconnect` | recovr when a crashed quad comes back without a GPS fix |
| `nextquad` | recovr when you plug in the next quad after a landing and when a crashed quad comes back |
| `crashes` | recovr showing a remembered crash position while the next quad is in the air |

You need Python 3.10 or newer with [Pillow](https://pypi.org/project/pillow/) and Lua 5.2 or 5.3. It was tested with Python 3.14 and Pillow 13.0.0.

The radio's fonts are not included because EdgeTX has its own licence (GPL version 2). Get them from EdgeTX first:

```sh
git clone --depth 1 --filter=blob:none --sparse https://github.com/EdgeTX/edgetx
git -C edgetx sparse-checkout set radio/src/fonts/std
```

Then draw all GIFs or only the ones you name:

```sh
python3 tools/gifs.py --fonts edgetx/radio/src/fonts/std --out gifs
python3 tools/gifs.py --fonts edgetx/radio/src/fonts/std --out gifs reconnect
```

Add `--lua PROGRAM` if your Lua is not called `lua5.3`.

# QR tables

`qr_tables.py` writes the QR tables in `recovr/recovr.lua`. It only needs Python. Run it after changing the size or the error correction of the QR code:

```sh
python3 tools/qr_tables.py
```
