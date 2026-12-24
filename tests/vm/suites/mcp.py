#!/usr/bin/python3
"""mcp.py [--pipe] [--as-agent NAME ARG...] CALL...: an MCP client for amethystora-agent-tools, as an agent is one: it starts
`/usr/libexec/amethystora-agent-tools mcp`, initializes, and makes each CALL in turn, printing one JSON line per
answer. A CALL is `list` (tools/list) or `NAME JSON` (tools/call NAME with the JSON arguments), `pause SECONDS`, or
`settle SECONDS`: where the last answer was "Still running, as ID", history is asked for it until it has ended, as an
agent does (what still runs when the agent ends is cut off with it).
The server then sees its input close, as when an agent ends.

--as-agent NAME ARG... runs the client under a process whose command line is NAME ARG... (until --), as an agent
started with those arguments would be, for the check of an agent whose own checks are off.

The server is talked to over a socket, as Node's child processes are. --pipe, before anything else, gives it a pipe
instead, which any program of the account can write into: the server runs no root command through an open approval then.

    mcp.py list 'state {"topic": "overview"}'
"""
import json
import os
import re
import socket
import subprocess
import sys
import time

TOOLS = "/usr/libexec/amethystora-agent-tools"


def main(calls):
    if os.environ.pop("VMLAB_MCP_PIPE", ""):
        server = subprocess.Popen([TOOLS, "mcp"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        to_server, close = server.stdin, server.stdin.close
    else:
        ours, theirs = socket.socketpair()
        server = subprocess.Popen([TOOLS, "mcp"], stdin=theirs, stdout=subprocess.PIPE, text=True)
        theirs.close()
        to_server = ours.makefile("w")

        def close():
            to_server.close()
            ours.close()

    print(json.dumps({"server_pid": server.pid}), flush=True)
    n = 0

    def ask(method, params):
        nonlocal n
        n += 1
        to_server.write(json.dumps({"jsonrpc": "2.0", "id": n, "method": method, "params": params}) + "\n")
        to_server.flush()
        return json.loads(server.stdout.readline())

    init = ask("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "vmlab", "version": "1"}})
    print(json.dumps({"initialize": init.get("result", init)}), flush=True)
    to_server.write(json.dumps({"jsonrpc": "2.0", "method": "notifications/initialized"}) + "\n")
    to_server.flush()
    text = ""
    for call in calls:
        if call == "list":
            answer = ask("tools/list", {})
            print(json.dumps({"list": [tool["name"] for tool in answer["result"]["tools"]],
                              "bytes": len(json.dumps(answer["result"]["tools"]))}), flush=True)
            continue
        name, _, args = call.partition(" ")
        if name == "pause":
            time.sleep(float(args))
            continue
        if name == "settle":
            running = re.match(r"Still running, as ([0-9a-f]{8}):", text)
            until = time.time() + float(args)
            while running and time.time() < until:
                answer = ask("tools/call", {"name": "history", "arguments": {"id": running[1], "wait": 30}})
                text = "".join(part.get("text", "") for part in (answer.get("result") or {}).get("content", []))
                if "is still running" not in text:
                    break
            print(json.dumps({"call": "settle", "error": False, "text": text}), flush=True)
            continue
        started = time.time()
        answer = ask("tools/call", {"name": name, "arguments": json.loads(args or "{}")})
        result = answer.get("result") or {}
        text = "".join(part.get("text", "") for part in result.get("content", []))
        print(json.dumps({"call": name, "error": result.get("isError", "error" in answer), "text": text,
                          "seconds": round(time.time() - started, 2)}), flush=True)
    close()
    server.wait(timeout=60)


if __name__ == "__main__":
    args = sys.argv[1:]
    # Kept in the environment, for the second stage
    if args[:1] == ["--pipe"]:
        os.environ["VMLAB_MCP_PIPE"] = "1"
        args = args[1:]
    # An agent the launcher started: the tools that change things serve only a tool server with an agent above it (found by its
    # name) and the launcher's mark in its own environment, which the agent's entry for it gives (the server inherits it here).
    # --unmarked is an agent whose entry gave no mark, --bare a program that started the server itself. The second stage
    # (--client, started again under the agent's name) keeps the environment it was given.
    if "--client" not in args:
        if args[:1] == ["--unmarked"]:
            args = ["--as-agent", "claude", "--"] + args[1:]
        elif args[:1] == ["--bare"]:
            args = ["--client"] + args[1:]
        else:
            os.environ["AMETHYSTORA_AGENT_LAUNCHED"] = "1"
            if args[:1] != ["--as-agent"]:
                args = ["--as-agent", "claude", "--"] + args
    if args[:1] == ["--as-agent"]:
        # Started again as a program of the agent's name (Python, through a link of that name), with the agent's
        # arguments after the script's path, which /proc/PID/cmdline then shows as the watcher reads them
        end = args.index("--")
        agent = args[1:end]
        folder = f"/tmp/vmlab-agent-{os.getuid()}"
        os.makedirs(folder, exist_ok=True)
        link = os.path.join(folder, agent[0])
        if not os.path.islink(link):
            os.symlink(sys.executable, link)
        os.execv(link, [link, os.path.abspath(__file__)] + agent[1:] + ["--client"] + args[end + 1:])
    if "--client" in args:
        args = args[args.index("--client") + 1:]
    main(args)
