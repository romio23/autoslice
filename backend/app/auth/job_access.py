"""
AutoSlice — Access control for uploaded jobs.
Only the user who uploaded a job, or an admin, may use it.
"""

from fastapi import Depends, HTTPException

from app.auth.dependencies import get_current_user
from app.database import get_connection


def check_job_access(job_id: str, user: dict) -> None:
    """Raise 404 (not 403, so job ids are not confirmed) if the user may not use this job."""
    if user.get("is_admin"):
        return
    with get_connection() as conn:
        row = conn.execute(
            "SELECT 1 FROM jobs WHERE job_id = ? AND user_id = ? AND action = 'upload'",
            (job_id, int(user["sub"])),
        ).fetchone()
    if row is None:
        raise HTTPException(status_code=404, detail=f"Job '{job_id}' not found.")


def require_job_access(job_id: str, current_user: dict = Depends(get_current_user)) -> None:
    """Route dependency for paths that contain {job_id}."""
    check_job_access(job_id, current_user)
