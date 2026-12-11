"""Endpoints that accept file content must reject anonymous callers."""

import pytest
from fastapi.testclient import TestClient

from app.main import app

client = TestClient(app)


@pytest.mark.parametrize("path, kwargs", [
    ("/api/upload", {"files": {"file": ("a.3mf", b"PK\x03\x04")}}),
    ("/api/gcode/validate", {"json": {"gcode": "G28"}}),
    ("/api/community/upload", {"data": {"title": "t"},
                               "files": {"file": ("a.3mf", b"x"), "photo": ("a.png", b"x", "image/png")}}),
])
@pytest.mark.parametrize("headers", [{}, {"Authorization": "Bearer invalid"}])
def test_anonymous_upload_rejected(path, kwargs, headers):
    assert client.post(path, headers=headers, **kwargs).status_code == 401
