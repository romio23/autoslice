"""
AutoSlice — In-memory limit on password and verification code attempts.

Counted per account, not per IP address: behind the frontend proxy the client
address is not trustworthy. Counters reset when the backend restarts.
"""

import math
import threading
import time

from fastapi import HTTPException

MAX_ATTEMPTS = 5
WINDOW_SECONDS = 15 * 60
_MAX_KEYS = 10_000

_attempts: dict[str, list[float]] = {}
_lock = threading.Lock()


def register_attempt(key: str) -> None:
    """Count an attempt before it is checked. Raises 429 once the limit is reached."""
    now = time.monotonic()
    with _lock:
        recent = [t for t in _attempts.get(key, []) if now - t < WINDOW_SECONDS]
        if len(recent) >= MAX_ATTEMPTS:
            wait = math.ceil(WINDOW_SECONDS - (now - recent[0]))
            raise HTTPException(
                status_code=429,
                detail=f"Too many attempts. Try again in {math.ceil(wait / 60)} minute(s).",
                headers={"Retry-After": str(wait)},
            )
        if key not in _attempts and len(_attempts) >= _MAX_KEYS:
            _attempts.pop(next(iter(_attempts)))
        _attempts[key] = recent + [now]


def clear_attempts(key: str) -> None:
    with _lock:
        _attempts.pop(key, None)


def reset_all() -> None:
    with _lock:
        _attempts.clear()
