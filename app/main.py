"""SRE lab web app.

A deliberately small FastAPI app with "break endpoints" so you can create
real symptoms (CPU, memory, latency, errors) and practice diagnosing them.
"""
import os
import socket
import time
from datetime import datetime, timezone
from pathlib import Path

from fastapi import FastAPI, Query

APP_VERSION = os.getenv("APP_VERSION", "dev")
DATA_DIR = Path(os.getenv("DATA_DIR", "data"))

app = FastAPI(title="SRE Lab App", version=APP_VERSION)

# Memory handed out by /leak is kept here on purpose and never freed.
_leaked: list[bytearray] = []


@app.get("/")
def index():
    # Writing to disk on every visit means a full disk shows up as a real 500.
    DATA_DIR.mkdir(parents=True, exist_ok=True)
    with open(DATA_DIR / "visits.log", "a") as f:
        f.write(f"{datetime.now(timezone.utc).isoformat()}\n")
    return {"message": "Hello from the SRE lab, Gopal", "version": APP_VERSION, "host": socket.gethostname()}


@app.get("/health")
def health():
    # Liveness only: "the process is up and serving HTTP". It does not check dependencies.
    return {"status": "ok"}


@app.get("/version")
def version():
    return {"version": APP_VERSION}


# ---------------------------------------------------------------------------
# Break endpoints. Each one produces a symptom you can then go and find.
# ---------------------------------------------------------------------------

@app.get("/cpu")
def burn_cpu(seconds: int = Query(10, ge=1, le=120)):
    """Busy-loop for N seconds. Watch it in `top`."""
    end = time.monotonic() + seconds
    n = 0
    while time.monotonic() < end:
        n += 1
    return {"burned_seconds": seconds, "iterations": n}


@app.get("/leak")
def leak_memory(mb: int = Query(50, ge=1, le=500)):
    """Allocate N MB and never release it. Call it repeatedly to approach an OOM kill."""
    # Fill with non-zero bytes. A zeroed bytearray is only reserved, not backed by RAM,
    # so it would show up in VSZ but never in RSS or `free`.
    _leaked.append(bytearray(b"\x01") * (mb * 1024 * 1024))
    total_mb = sum(len(b) for b in _leaked) // (1024 * 1024)
    return {"leaked_mb_total": total_mb}


@app.get("/slow")
def slow(seconds: float = Query(5, ge=0, le=60)):
    """Sleep before answering, like a slow database or third-party API would."""
    time.sleep(seconds)
    return {"slept_seconds": seconds}


@app.get("/error")
def error():
    """Raise an unhandled exception: a 500 for the client, a stack trace in the logs."""
    raise RuntimeError("Simulated failure from /error. Find this stack trace in journalctl")
