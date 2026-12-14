#!/usr/bin/env python3
"""Give a JPEG a place it was taken (self-test fixture): an Exif block with
GPS latitude and longitude, put right after the start of the file.

    add-gps.py FILE.jpg LAT LON

Standard library only (the CI Mac has no image tools for Exif)."""
import struct
import sys


def rational3(v):
    v = abs(v)
    d = int(v)
    m = int((v - d) * 60)
    s = round(((v - d) * 60 - m) * 60 * 100)
    return [(d, 1), (m, 1), (s, 100)]


def exif(lat, lon):
    # Big-endian TIFF: IFD0 with one entry (GPS IFD pointer), then the GPS IFD.
    ifd0 = 8
    gps = ifd0 + 2 + 12 + 4
    entries = 4
    data = gps + 2 + entries * 12 + 4
    lat_off, lon_off = data, data + 24
    out = b"MM" + struct.pack(">HI", 42, ifd0)
    out += struct.pack(">H", 1) + struct.pack(">HHII", 0x8825, 4, 1, gps) + struct.pack(">I", 0)
    out += struct.pack(">H", entries)
    out += struct.pack(">HHI", 1, 2, 2) + (b"N" if lat >= 0 else b"S") + b"\0\0\0"
    out += struct.pack(">HHII", 2, 5, 3, lat_off)
    out += struct.pack(">HHI", 3, 2, 2) + (b"E" if lon >= 0 else b"W") + b"\0\0\0"
    out += struct.pack(">HHII", 4, 5, 3, lon_off)
    out += struct.pack(">I", 0)
    for v in (lat, lon):
        for n, d in rational3(v):
            out += struct.pack(">II", n, d)
    body = b"Exif\0\0" + out
    return b"\xff\xe1" + struct.pack(">H", len(body) + 2) + body


def main():
    path, lat, lon = sys.argv[1], float(sys.argv[2]), float(sys.argv[3])
    b = open(path, "rb").read()
    if b[:2] != b"\xff\xd8":
        sys.exit("not a JPEG: " + path)
    open(path, "wb").write(b[:2] + exif(lat, lon) + b[2:])


if __name__ == "__main__":
    main()
