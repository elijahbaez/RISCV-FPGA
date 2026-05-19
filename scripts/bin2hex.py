#!/usr/bin/env python3
"""Convert a little-endian raw binary file to 32-bit word hex lines for $readmemh."""

import argparse
from pathlib import Path


def bin_to_hex(bin_path: Path, hex_path: Path) -> None:
    data = bin_path.read_bytes()
    pad = (-len(data)) % 4
    if pad:
        data += b"\x00" * pad

    words = [
        f"{int.from_bytes(data[i : i + 4], byteorder='little'):08x}"
        for i in range(0, len(data), 4)
    ]
    hex_path.parent.mkdir(parents=True, exist_ok=True)
    hex_path.write_text("\n".join(words) + "\n", encoding="ascii")


def main() -> None:
    parser = argparse.ArgumentParser(description="Convert .bin to 32-bit $readmemh .hex")
    parser.add_argument("input_bin", type=Path, help="Input raw binary file")
    parser.add_argument("output_hex", type=Path, help="Output hex file")
    args = parser.parse_args()
    bin_to_hex(args.input_bin, args.output_hex)


if __name__ == "__main__":
    main()
