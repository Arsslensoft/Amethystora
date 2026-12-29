"""DNS for 94-tracker-names.sh, on systemd's side of the wire (Type=notify, READY=1).

  dnsstandin.py upstream ADDRESS          every name is 192.0.2.80, as a network's own server would answer
  dnsstandin.py blocker ADDRESS DOMAINS   no such name under DOMAINS' suffixes, refused otherwise, as amethystora-dns-block does:
                                          for an image whose apps do not have it yet
"""
import os
import socket
import sys


def question(message):
    at, labels = 12, []
    while message[at]:
        labels.append(message[at + 1:at + 1 + message[at]].decode("ascii", "replace").lower())
        at += 1 + message[at]
    return labels, message[12:at + 5], int.from_bytes(message[at + 1:at + 3], "big")


def main():
    kind, address = sys.argv[1:3]
    server = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    server.bind((address, 53))
    if os.environ.get("NOTIFY_SOCKET"):
        path = os.environ["NOTIFY_SOCKET"]
        socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM).sendto(b"READY=1", "\0" + path[1:] if path[0] == "@" else path)
    while True:
        message, sender = server.recvfrom(4096)
        try:
            labels, asked, record = question(message)
        except IndexError:
            continue
        code, answers = 0, b""
        if kind == "blocker":
            with open(sys.argv[3], encoding="ascii") as file:
                blocked = set(file.read().split())
            code = 3 if any(".".join(labels[i:]) in blocked for i in range(len(labels))) else 5
        elif record == 1:
            answers = b"\xc0\x0c\x00\x01\x00\x01\x00\x00\x00\x05\x00\x04" + socket.inet_aton("192.0.2.80")
        server.sendto(message[:2] + bytes([0x81, 0x80 | code, 0, 1, 0, 1 if answers else 0, 0, 0, 0, 0]) + asked + answers, sender)


main()
