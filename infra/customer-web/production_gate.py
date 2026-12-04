#!/usr/bin/env python3
"""Owner-only production Pages command, after matching reviewed API rollout."""
import json
import os
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "compute"))
from gate import api, event_authorization, verify_release, require, REPO, OWNER_ID

def verify_api_receipt(sha, get=api):
    prefix = "repos/" + REPO
    page = 1
    while True:
        runs = get(prefix + "/actions/runs?branch=main&per_page=100&page=" + str(page))["workflow_runs"]
        for run in runs:
            if (run.get("path") != ".github/workflows/api-production.yml"
                    or run.get("head_sha") != sha or run.get("head_branch") != "main"
                    or run.get("event") != "issue_comment" or run.get("run_attempt") != 1
                    or run.get("status") != "completed" or run.get("conclusion") != "success"):
                continue
            jobs = get(prefix + "/actions/runs/" + str(run["id"]) + "/jobs?per_page=100")["jobs"]
            if (len(jobs) == 3 and {job["name"] for job in jobs} == {"gate", "deploy", "api-release-proof"}
                    and all(job.get("status") == "completed" and job.get("conclusion") == "success" for job in jobs)):
                require(get(prefix + "/git/ref/heads/main").get("object", {}).get("sha") == sha,
                        "main advanced; send a new command")
                return
        if len(runs) < 100:
            break
        page += 1
    raise RuntimeError("matching reviewed production API and smoke receipt required")

def expected_push_state(env, event):
    """Only an explicit exact-SHA owner command may authorize paused push."""
    sha = env.get("GITHUB_SHA", "")
    body = (event.get("comment") or {}).get("body")
    return "paused" if body == "/deploy web production " + sha + " paused" else "ready"

def verify_web_release(env, event, get=api):
    state = expected_push_state(env, event)
    suffix = " paused" if state == "paused" else ""
    sha, actor, actor_id = event_authorization(env, event, command="/deploy web production", require_sha=True, suffix=suffix)
    require(actor_id == OWNER_ID, "Pages production requires repository owner")
    verify_release(sha, actor, actor_id, get)
    verify_api_receipt(sha, get)
    return sha

if __name__ == "__main__":
    try:
        with open(os.environ["GITHUB_EVENT_PATH"], encoding="utf-8") as f:
            event = json.load(f)
        verify_web_release(os.environ, event)
        print("Exact reviewed main, owner command and API deployment verified; expected Web Push:", expected_push_state(os.environ, event))
    except Exception as exc:
        print("Pages production blocked:", str(exc) if type(exc) is RuntimeError else type(exc).__name__)
        sys.exit(1)
