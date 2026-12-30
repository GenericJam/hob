"""Speaks the protocol by hand, and badly: rogue.py HOW. For the tests."""

import json
import os
import select
import struct
import subprocess
import sys
import time


def packet(kind, payload=b"", length=None):
    length = len(payload) if length is None else length
    return struct.pack(">4sB3xI", b"HBS1", kind, length) + payload


def write(data):
    data = memoryview(data)
    while len(data):
        data = data[os.write(1, data) :]


def wait_for(wanted):
    while True:
        _magic, kind, length = struct.unpack(">4sB3xI", exactly(12))
        payload = exactly(length)
        if kind == wanted:
            return payload


def exactly(count):
    data = b""
    while len(data) < count:
        piece = os.read(0, count - len(data))
        if not piece:
            sys.exit()
        data += piece
    return data


HELLO = packet(1, json.dumps({"versions": [1], "label": "Rogue", "state": ""}).encode())
SYNC, READY = 132, 133
FRAME = packet(3, struct.pack(">B3xIII", 1, 1000, 1000, 0) + bytes(4_000_000))

how = sys.argv[1]
if how == "garbage":
    while True:
        write(b"<html>" * 100_000)
if how == "silent":
    time.sleep(1000)
if how == "version":
    write(packet(1, json.dumps({"versions": [7, 8], "label": "Rogue", "state": ""}).encode()))
    time.sleep(1000)
if how == "early":
    write(FRAME)

write(HELLO)
if how == "partial":
    wait_for(READY)
    write(FRAME[:3_000_000])
    time.sleep(1000)
if how == "frames":
    wait_for(READY)
    while True:
        write(FRAME)
if how == "messages":
    message = packet(5, b"[" + b"0," * 100_000 + b"0]")
    while True:
        write(message)
if how == "long":
    write(packet(5, b"[", length=2**31))
    time.sleep(1000)
if how == "stderr":
    while True:
        os.write(2, b"y\n" * 32_768)
if how == "goodbye":
    # Shows a last picture and says bye. Anything it is told after the close is one too many.
    wait_for(READY)
    write(FRAME)
    write(packet(8))
    wait_for(134)
    sys.exit(3 if select.select([0], [], [], 0.5)[0] else 0)
if how == "lingers":
    write(packet(8))
    time.sleep(1000)
if how.startswith("exits"):
    # Reads nothing more, says a last thing and ends, without a bye.
    os.close(0)
    time.sleep(0.05)
    write(packet(5, b'"the last"'))
    os._exit(int(how[5:]))
if how == "stalls":
    # A frame and many short lines, all while the test holds up whoever reads them.
    wait_for(READY)
    write(packet(5, b"1"))
    time.sleep(0.3)
    write(packet(3, struct.pack(">B3xIII", 1, 480, 480, 0) + bytes(921_600)))
    for _ in range(3000):
        os.write(2, b"a short line\n")
        time.sleep(0.0002)
    time.sleep(1000)
if how == "detaches":
    # With standard output too, ERTS wouldn't say that the program has ended.
    child = subprocess.Popen(["sleep", "20"], start_new_session=True, stdout=2)
    os.write(2, str(child.pid).encode())
    os._exit(0)
if how == "tiny":
    while True:
        write(packet(7) * 5000)
if how == "deaf":
    # Answers everything without reading anything.
    for number in range(1, 2**31):
        write(packet(2, struct.pack(">I", number)))
        time.sleep(0.001)
if how == "chatty":
    # Within the limits, so that only the owner's reading keeps it from piling up.
    for number in range(3000):
        write(packet(5, json.dumps(number).encode()))
        time.sleep(0.0002)
    while True:
        write(packet(2, wait_for(SYNC)))
