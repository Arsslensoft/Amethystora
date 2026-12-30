#!/usr/bin/python3
"""roomask.py JSON [FILE]: one request to the safe room's service, as a program of the account that runs this sends it, with FILE
brought in as a read-only descriptor beside it. Prints the answer, or `error TEXT` with status 2 when the service hangs up.

    roomask.py '{"op":"status"}'
"""
import os
import socket
import sys


def main():
    beside = [os.open(sys.argv[2], os.O_RDONLY | os.O_CLOEXEC)] if len(sys.argv) > 2 else []
    with socket.socket(socket.AF_UNIX) as service:
        # An opening is answered once the room's unit has started
        service.settimeout(75)
        try:
            service.connect("/run/amethystora-safe-room/service.sock")
            socket.send_fds(service, [sys.argv[1].encode() + b"\n"], beside)
            answer = service.recv(16384).decode().strip()
        except OSError as error:
            answer = f"error {error}"
    print(answer or "error it hung up")
    return 0 if answer.startswith("{") else 2


if __name__ == "__main__":
    sys.exit(main())
