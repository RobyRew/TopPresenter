#!/usr/bin/env python3
"""A small RTMP server to try the stream of TopPresenter against, on this Mac only.

    scripts/stream/server.py <port> <folder> [cut after seconds]

It takes any key, writes what it is sent into <folder>/<n>-<key>.flv and prints
once a second how much came. A key with "bad" in it is refused the way a
platform does it. With a third number every first connection is hung up after
that many seconds, to see the app connect again. Written from the specification,
standard library only.
"""
import os
import socket
import struct
import sys
import threading
import time


def write_amf(value):
    if value is None:
        return b"\x05"
    if isinstance(value, bool):
        return b"\x01" + bytes([value])
    if isinstance(value, (int, float)):
        return b"\x00" + struct.pack(">d", value)
    if isinstance(value, str):
        text = value.encode()
        return b"\x02" + struct.pack(">H", len(text)) + text
    fields = b"".join(struct.pack(">H", len(key)) + key.encode() + write_amf(item) for key, item in value.items())
    return b"\x03" + fields + b"\0\0\x09"


def read_amf(data):
    place, values = 0, []

    def read():
        nonlocal place
        kind = data[place]
        place += 1
        if kind == 0:
            place += 8
            return struct.unpack(">d", data[place - 8:place])[0]
        if kind == 1:
            place += 1
            return bool(data[place - 1])
        if kind == 2:
            size = struct.unpack(">H", data[place:place + 2])[0]
            place += 2 + size
            return data[place - size:place].decode()
        if kind in (3, 8):
            place += 4 if kind == 8 else 0
            fields = {}
            while True:
                size = struct.unpack(">H", data[place:place + 2])[0]
                place += 2
                if size == 0:
                    place += 1
                    return fields
                key = data[place:place + size].decode()
                place += size
                fields[key] = read()
        if kind in (5, 6):
            return None
        raise ValueError(f"AMF kind {kind}")

    while place < len(data):
        values.append(read())
    return values


class Visitor:
    """One connection."""

    def __init__(self, connection, folder, number, cut):
        self.connection, self.folder, self.number, self.cut = connection, folder, number, cut
        self.file = connection.makefile("rb")
        self.size, self.lanes, self.film, self.begin = 128, {}, None, time.time()
        self.pictures = self.sounds = self.whole = self.bytes = self.back = 0
        self.last, self.told = {8: -1, 9: -1}, time.time()

    def tell(self, *words):
        print(f"[{self.number}]", *words, flush=True)

    def need(self, count):
        data = self.file.read(count)
        if len(data) < count:
            raise EOFError
        return data

    def say(self, kind, body, stream=0, lane=3):
        head = bytes([lane]) + b"\0\0\0" + struct.pack(">I", len(body))[1:] + bytes([kind]) + struct.pack("<I", stream)
        out = b"".join((head if place == 0 else bytes([0xC0 | lane])) + body[place:place + 128] for place in range(0, max(len(body), 1), 128))
        self.connection.sendall(out)

    def answer(self, *values, stream=0):
        self.say(20, b"".join(map(write_amf, values)), stream)

    def run(self):
        try:
            assert self.need(1) == b"\x03"
            theirs = self.need(1536)
            self.connection.sendall(b"\x03" + bytes(8) + os.urandom(1528) + theirs)
            self.need(1536)
            while self.message():
                pass
        except (EOFError, ConnectionError, OSError):
            pass
        self.connection.close()
        if self.film:
            self.film.close()
        self.tell(f"ended after {time.time() - self.begin:.1f} s: {self.pictures} pictures ({self.whole} whole), {self.sounds} of sound, times that went back: {self.back}")

    def message(self):
        first = self.need(1)[0]
        form, lane = first >> 6, self.lanes.setdefault(first & 63, {"body": b"", "time": 0})
        if form < 3:
            head = self.need({0: 11, 1: 7, 2: 3}[form])
            at = int.from_bytes(head[:3], "big")
            if form < 2:
                lane["size"], lane["kind"] = int.from_bytes(head[3:6], "big"), head[6]
            lane["late"] = at == 0xFFFFFF
            if lane["late"]:
                at = struct.unpack(">I", self.need(4))[0]
            lane["time"] = at if form == 0 else lane["time"] + at
        elif lane.get("late"):
            self.need(4)
        lane["body"] += self.need(min(self.size, lane["size"] - len(lane["body"])))
        if len(lane["body"]) < lane["size"]:
            return True
        body, lane["body"] = lane["body"], b""
        return self.take(lane["kind"], lane["time"], body)

    def take(self, kind, at, body):
        if kind == 1:
            self.size = struct.unpack(">I", body)[0]
        elif kind == 20:
            return self.command(read_amf(body))
        elif kind in (8, 9, 18) and self.film:
            self.keep(kind, at, body)
        if self.cut and self.number == 1 and time.time() - self.begin > self.cut:
            self.tell("hung up on purpose")
            return False
        return True

    def command(self, values):
        name, number = values[0], values[1]
        if name == "connect":
            self.tell("connect", values[2].get("app"), values[2].get("flashVer"))
            self.say(5, struct.pack(">I", 2_500_000), lane=2)
            self.answer("_result", number, {"fmsVer": "FMS/3,5,7,7009"}, {"level": "status", "code": "NetConnection.Connect.Success", "description": "Connected."})
        elif name == "createStream":
            self.answer("_result", number, None, 1)
        elif name == "deleteStream":
            self.tell("said goodbye")
        elif name == "publish":
            key = values[3]
            if "bad" in key:
                self.tell("refused")
                self.answer("onStatus", 0, None, {"level": "error", "code": "NetStream.Publish.BadName", "description": "The stream key is not known."}, stream=1)
                return False
            safe = "".join(letter for letter in key if letter.isalnum() or letter in "-_")
            path = os.path.join(self.folder, f"{self.number}-{safe}.flv")
            self.film = open(path, "wb")
            self.film.write(b"FLV\x01\x05\0\0\0\x09\0\0\0\0")
            self.tell("publishes into", path)
            self.answer("onStatus", 0, None, {"level": "status", "code": "NetStream.Publish.Start", "description": "Go."}, stream=1)
        return True

    def keep(self, kind, at, body):
        time_bytes = struct.pack(">I", at)
        self.film.write(bytes([kind]) + struct.pack(">I", len(body))[1:] + time_bytes[1:] + time_bytes[:1] + b"\0\0\0" + body + struct.pack(">I", len(body) + 11))
        if kind != 18:
            self.back += at < self.last[kind]
            self.last[kind] = at
        self.pictures += kind == 9
        self.sounds += kind == 8
        self.whole += kind == 9 and body[0] >> 4 == 1
        self.bytes += len(body)
        now = time.time()
        if now - self.told >= 1:
            self.tell(f"{self.bytes * 8 / (now - self.told) / 1e6:.2f} Mbit/s, {self.pictures} pictures, {self.whole} whole, at {at / 1000:.1f} s")
            self.told, self.bytes = now, 0


def main():
    port, folder = int(sys.argv[1]), sys.argv[2]
    cut = float(sys.argv[3]) if len(sys.argv) > 3 else 0
    os.makedirs(folder, exist_ok=True)
    listener = socket.socket()
    listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    listener.bind(("127.0.0.1", port))
    listener.listen(8)
    print(f"rtmp://127.0.0.1:{port}/live", flush=True)
    number = 0
    while True:
        connection, _ = listener.accept()
        number += 1
        threading.Thread(target=Visitor(connection, folder, number, cut).run, daemon=True).start()


if __name__ == "__main__":
    main()
