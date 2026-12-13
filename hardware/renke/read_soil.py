#!/usr/bin/env python3
"""Read a Renke RS-3W3S3E-N01-TR-6 multi-layer soil probe over Modbus-RTU.

Read-only: only function 0x03 is ever sent. Standard library only.
"""
import argparse
import json
import os
import select
import struct
import sys
import termios
import time
from datetime import datetime, timezone

MODEL = "RS-3W3S3E-N01-TR-6-T"
BAUDS = {2400: termios.B2400, 4800: termios.B4800, 9600: termios.B9600}
DEFAULT_PORT = "/dev/serial/by-id/usb-1a86_USB_Serial-if00-port0"


def crc16(data):
    crc = 0xFFFF
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ 0xA001 if crc & 1 else crc >> 1
    return struct.pack("<H", crc)


def open_port(path, baud):
    fd = os.open(path, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
    attrs = termios.tcgetattr(fd)
    attrs[0] = 0                                              # iflag: raw
    attrs[1] = 0                                              # oflag: raw
    attrs[2] = termios.CS8 | termios.CREAD | termios.CLOCAL   # 8N1
    attrs[3] = 0                                              # lflag: raw
    attrs[4] = attrs[5] = BAUDS[baud]
    termios.tcsetattr(fd, termios.TCSANOW, attrs)
    return fd


def read_registers(fd, address, start, count, timeout=0.6):
    request = struct.pack(">BBHH", address, 0x03, start, count)
    request += crc16(request)
    termios.tcflush(fd, termios.TCIOFLUSH)
    os.write(fd, request)

    expected = 5 + 2 * count
    reply = b""
    deadline = time.monotonic() + timeout
    while len(reply) < expected:
        left = deadline - time.monotonic()
        if left <= 0 or not select.select([fd], [], [], left)[0]:
            break
        reply += os.read(fd, 256)

    # Some adapters echo the request back; drop it.
    if reply.startswith(request):
        reply = reply[len(request):]
    if len(reply) < 5 or reply[0] != address or crc16(reply[:-2]) != reply[-2:]:
        return None
    if reply[1] & 0x80:
        raise RuntimeError(f"sensor returned Modbus exception {reply[2]}")
    if len(reply) != expected:
        return None
    return list(struct.unpack(f">{count}H", reply[3:-2]))


def find_sensor(path, full_scan, address=1, bauds=(4800, 9600, 2400)):
    addresses = range(1, 255) if full_scan else [address]
    for baud in bauds:
        fd = open_port(path, baud)
        for address in addresses:
            if read_registers(fd, address, 0, 1, timeout=0.3) is not None:
                return fd, address, baud
        os.close(fd)
    return None


def signed(value):
    return value - 0x10000 if value & 0x8000 else value


def layers_from(regs):
    """Three registers per layer: moisture x10 %, temperature x10 C (signed), EC uS/cm."""
    return [{"layer": i // 3 + 1, "moisture_pct": regs[i] / 10,
             "temperature_c": signed(regs[i + 1]) / 10, "ec_us_cm": regs[i + 2]}
            for i in range(0, len(regs), 3)]


def poll(link, port, address, layers, bauds, full_scan=False):
    """One log row. `link` keeps the open port between polls; a failure closes it."""
    row = {"sample_utc": None, "sensor": MODEL, "port": port, "ok": False}
    try:
        if "fd" not in link:
            found = find_sensor(port, full_scan, address, bauds)
            if not found:
                raise RuntimeError("no reply while connecting (timeout or bad CRC)")
            link["fd"], link["address"], link["baud"] = found
        row.update(address=link["address"], baud=link["baud"])
        regs = read_registers(link["fd"], link["address"], 0, 3 * layers)
        if regs is None:
            raise RuntimeError("no valid reply (timeout or bad CRC)")
        row.update(ok=True, layers=layers_from(regs), registers=regs)
    except (OSError, RuntimeError, termios.error) as error:
        row["error"] = str(error)
        if "fd" in link:
            os.close(link.pop("fd"))
    row["sample_utc"] = datetime.now(timezone.utc).isoformat(timespec="milliseconds")
    return row


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", default=DEFAULT_PORT)
    parser.add_argument("--address", type=int, default=1, help="Modbus slave address")
    parser.add_argument("--baud", type=int, choices=BAUDS, help="default: try 4800, 9600, 2400")
    parser.add_argument("--layers", type=int, default=3)
    parser.add_argument("--scan", action="store_true", help="try all addresses 1-254")
    parser.add_argument("--watch", type=float, metavar="SECONDS", help="repeat")
    parser.add_argument("--log", metavar="FILE", help="append one JSON line per poll, failures included")
    args = parser.parse_args()
    bauds = (args.baud,) if args.baud else (4800, 9600, 2400)

    link = {}
    log = open(args.log, "a", encoding="utf-8") if args.log else None
    while True:
        started = time.monotonic()
        row = poll(link, args.port, args.address, args.layers, bauds, args.scan)
        if log:
            log.write(json.dumps(row) + "\n")
            log.flush()
        if row["ok"]:
            print(row["sample_utc"], f"address {row['address']}, {row['baud']} baud")
            for layer in row["layers"]:
                print(f"  layer {layer['layer']}: {layer['temperature_c']:6.1f} °C  "
                      f"moisture {layer['moisture_pct']:5.1f} %  EC {layer['ec_us_cm']} µS/cm")
        else:
            print(row["sample_utc"], "POLL FAILED:", row["error"], file=sys.stderr)
        if not args.watch:
            sys.exit(0 if row["ok"] else 1)
        time.sleep(max(0.0, args.watch - (time.monotonic() - started)))


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        pass
