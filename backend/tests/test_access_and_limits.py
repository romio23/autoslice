"""Login limits, closed registration and endpoints that require a login."""

import uuid

import pytest
from fastapi.testclient import TestClient

from app.auth import rate_limit
from app.auth.service import create_access_token, register_user
from app.database import get_connection, init_db
from app.main import app

client = TestClient(app)


@pytest.fixture(autouse=True)
def _clean():
    init_db()
    rate_limit.reset_all()
    yield
    rate_limit.reset_all()


def _user():
    name = "u" + uuid.uuid4().hex[:10]
    user = register_user(name, f"{name}@example.com", "correct-horse-1")
    with get_connection() as conn:
        conn.execute("UPDATE users SET is_verified = 1 WHERE id = ?", (user["id"],))
    token = create_access_token(user["id"], user["email"])
    return user, {"Authorization": f"Bearer {token}"}


def test_community_download_needs_login():
    assert client.get("/api/community/1/download").status_code == 401


def test_login_locks_after_five_failures_for_username_and_email():
    user, _ = _user()
    for i in range(5):
        who = user["email"] if i % 2 else user["username"]
        r = client.post("/api/auth/login", json={"email": who, "password": "wrong"})
        assert r.status_code == 401
    r = client.post("/api/auth/login", json={"email": user["email"], "password": "correct-horse-1"})
    assert r.status_code == 429 and int(r.headers["retry-after"]) > 0


def test_successful_login_resets_counter():
    user, _ = _user()
    good = {"email": user["email"], "password": "correct-horse-1"}
    for _round in range(2):
        for _ in range(4):
            client.post("/api/auth/login", json={**good, "password": "wrong"})
        assert client.post("/api/auth/login", json=good).status_code == 200


def test_verification_code_is_limited():
    user, _ = _user()
    body = {"email": user["email"], "code": "000000"}
    codes = [client.post("/api/auth/verify-email", json=body).status_code for _ in range(6)]
    assert codes == [400] * 5 + [429]


def test_gcode_validation_needs_login():
    assert client.post("/api/gcode/validate", json={"gcode": "G28"}).status_code == 401


def test_registration_is_closed_by_default():
    body = {"username": "someone", "email": "someone@example.com", "password": "abcdefgh1"}
    with get_connection() as conn:
        conn.execute("DELETE FROM site_config WHERE key = 'registration_open'")
    assert client.post("/api/auth/register", json=body).status_code == 403


def test_no_built_in_accounts():
    for email, password in [("admin@autoslice.be", "Admin@Autoslice2026!"),
                            ("admin2@autoslice.be", "AutoSlice2026!")]:
        r = client.post("/api/auth/login", json={"email": email, "password": password})
        assert r.status_code == 401
