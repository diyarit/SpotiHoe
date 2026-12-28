"""Lease a planner device, or boot and own a disposable simulator when standalone."""
import argparse
from contextlib import ExitStack, contextmanager
import json
import os
import signal
import socket
import subprocess


def simctl(*args, timeout=None):
    return subprocess.check_output(["xcrun", "simctl", *args], text=True, timeout=timeout).strip()


def runtime_for(device):
    """Newest available iOS runtime that can boot this device type.

    A same-version runtime built for one phone model sorts ahead of the general one and cannot
    create an iPhone 17 Pro, so the choice has to follow supportedDeviceTypes.
    """
    inventory = json.loads(simctl("list", "runtimes", "available", "-j"))
    candidates = []
    for runtime in inventory["runtimes"]:
        if runtime.get("platform") != "iOS":
            continue
        supported = runtime.get("supportedDeviceTypes") or []
        if any(item.get("identifier") == device for item in supported):
            candidates.append(runtime)
    if not candidates:
        raise SystemExit(f"no available iOS runtime supports {device}")
    return max(candidates, key=lambda runtime: tuple(map(int, runtime["version"].split("."))))["identifier"]


def pooled_device(pool, action, device, runtime, timeout):
    if action == "clone":
        inventory = json.loads(simctl("list", "devices", "available", "-j"))
        device, version = next((d["deviceTypeIdentifier"], version)
                               for version, group in inventory["devices"].items()
                               for d in group if d["udid"] == device)
    elif runtime:
        version, = runtime
    else:
        version = runtime_for(device)
    with socket.socket(socket.AF_UNIX) as client:
        client.connect(pool)
        client.sendall(json.dumps([device, version]).encode())
        client.shutdown(socket.SHUT_WR)
        with client.makefile("rb") as response:
            udid, fresh = json.load(response)
    if fresh:
        simctl("bootstatus", udid, "-b", timeout=timeout)
    return udid


@contextmanager
def simulator(action, name, device, *runtime, timeout=None, handoff=False):
    pool = os.environ.get("HARNESS_SIM_POOL")
    if pool:
        yield pooled_device(pool, action, device, runtime, timeout)
        return

    pending = None
    interruptible = False

    def interrupt(signum, frame):
        nonlocal pending
        pending = signum
        if interruptible:
            raise SystemExit(128 + signum)

    with ExitStack() as handlers:
        for sig in (signal.SIGTERM, signal.SIGINT):
            handlers.callback(signal.signal, sig, signal.signal(sig, interrupt))
        # Finish creation even on a group signal: only its result identifies the owned device.
        chosen = runtime if runtime or action == "clone" else (runtime_for(device),)
        profile = ("clone", device, name) if action == "clone" else ("create", name, device, *chosen)
        udid = subprocess.check_output(["xcrun", "simctl", *profile], text=True, start_new_session=True).strip()
        transferred = False
        try:
            interruptible = True
            if pending:
                raise SystemExit(128 + pending)
            simctl("bootstatus", udid, "-b", timeout=timeout)
            yield udid
            transferred = handoff
        finally:
            interruptible = False
            if not transferred:
                subprocess.run(["xcrun", "simctl", "delete", udid], check=True, start_new_session=True)
        if pending:
            raise SystemExit(128 + pending)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--timeout", type=int)
    parser.add_argument("action", choices=("create", "clone", "release"))
    parser.add_argument("name")
    parser.add_argument("profile", nargs="*")
    args = parser.parse_args()
    if args.action == "release":
        if not os.environ.get("HARNESS_SIM_POOL"):
            simctl("delete", args.name)
    else:
        with simulator(args.action, args.name, *args.profile, timeout=args.timeout, handoff=True) as udid:
            print(udid, flush=True)
