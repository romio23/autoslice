"""Job ownership and the limit on login and verification attempts."""

import uuid

import pytest
from fastapi.testclient import TestClient

from app.auth import rate_limit
from app.auth.service import create_access_token, register_user
from app.config import settings
from app.database import get_connection, init_db, log_job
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


JOB_ROUTES = [
    "/api/upload/{j}/file", "/api/analyze/{j}", "/api/analyze/{j}/support-preview",
    "/api/scoring/report/{j}", "/api/ai/auto-settings/{j}", "/api/support/{j}/engine",
    "/api/support/{j}/engine/skeleton", "/api/support/{j}/engine/debug-tags",
    "/api/support/{j}/decision",
]


@pytest.mark.parametrize("route", JOB_ROUTES)
def test_job_needs_login_and_ownership(route):
    owner, _ = _user()
    _, other = _user()
    job = str(uuid.uuid4())
    log_job(job, owner["id"], "upload")
    assert client.get(route.format(j=job)).status_code == 401
    assert client.get(route.format(j=job), headers=other).status_code == 404


def test_owner_can_fetch_own_file_and_others_cannot_convert():
    owner, mine = _user()
    _, other = _user()
    job = str(uuid.uuid4())
    (settings.upload_dir / job).mkdir(parents=True)
    (settings.upload_dir / job / "a.3mf").write_bytes(b"PK-test")
    log_job(job, owner["id"], "upload")
    assert client.get(f"/api/upload/{job}/file", headers=mine).content == b"PK-test"
    body = {"job_id": job, "printer_id": "kobra", "filament_type": "pla"}
    assert client.post("/api/convert", json=body, headers=other).status_code == 404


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
