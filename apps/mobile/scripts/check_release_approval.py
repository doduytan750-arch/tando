#!/usr/bin/env python3
"""Require a main-only production environment and an authorized fresh dispatch."""
import json
import os
import re
import subprocess
import sys

REPO = "doduytan750-arch/tando"
ENVIRONMENT = "apk-production"

def require(ok, message):
    if not ok:
        raise RuntimeError(message)

def protection(env, policies):
    require(env.get("name") == ENVIRONMENT and type(env.get("id")) is int,
            "production environment is missing")
    policy = env.get("deployment_branch_policy") or {}
    require(policy.get("custom_branch_policies") is True and policy.get("protected_branches") is False,
            "custom main-only deployment branch policy required")
    branches = policies.get("branch_policies", [])
    # The REST list/get schema returns id, node_id and name; type is a create
    # parameter and may be absent in responses. Require the exact main pattern,
    # reject an explicit non-branch type if returned, and enforce the actual
    # refs/heads/main in this script, the workflow job and the Worker OIDC check.
    # A tag-only main policy cannot authorize a branch run in GitHub.
    require(policies.get("total_count") == 1 and len(branches) == 1
            and branches[0].get("name") == "main"
            and type(branches[0].get("id")) is int
            and isinstance(branches[0].get("node_id"), str)
            and bool(branches[0]["node_id"])
            and branches[0].get("type", "branch") == "branch",
            "production must have the single exact main deployment policy")
    return env["id"]

def verify_actor(actor_id, permission):
    require(re.fullmatch(r"[1-9][0-9]*", actor_id) is not None,
            "invalid dispatch actor ID")
    user = permission.get("user") or {}
    require(type(user.get("id")) is int and str(user["id"]) == actor_id
            and user.get("type") == "User"
            and permission.get("permission") in ("write", "admin"),
            "dispatch actor must have repository write or admin access")

def api(path):
    # gh uses the job's read-only GITHUB_TOKEN; no credentials are printed.
    result = subprocess.run(["gh", "api", path], capture_output=True, check=True, text=True, timeout=30)
    return json.loads(result.stdout)

def require_current_actor():
    """Query current access, never reuse the dispatch-time permission result."""
    require(os.environ.get("GITHUB_REPOSITORY") == REPO
            and os.environ.get("GITHUB_REF") == "refs/heads/main"
            and os.environ.get("GITHUB_EVENT_NAME") == "workflow_dispatch"
            and os.environ.get("GITHUB_RUN_ATTEMPT") == "1",
            "production requires fresh manual dispatch on main")
    actor = os.environ.get("GITHUB_ACTOR", "")
    require(re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9-]{0,38}", actor) is not None,
            "invalid dispatch actor")
    verify_actor(os.environ.get("GITHUB_ACTOR_ID", ""),
                 api(f"repos/{REPO}/collaborators/{actor}/permission"))

def main(mode):
    require(mode in ("preflight", "authorized"), "invalid production check")
    require(os.environ.get("GITHUB_REPOSITORY") == REPO
            and os.environ.get("GITHUB_REF") == "refs/heads/main"
            and os.environ.get("GITHUB_EVENT_NAME") == "workflow_dispatch"
            and os.environ.get("GITHUB_RUN_ATTEMPT") == "1",
            "production requires fresh manual dispatch on main")
    require_current_actor()
    prefix = f"repos/{REPO}/environments/{ENVIRONMENT}"
    protection(api(prefix), api(prefix + "/deployment-branch-policies?per_page=100"))
    print("Production main-only policy and authorized manual dispatch verified")

if __name__ == "__main__":
    try:
        main(sys.argv[1])
    except Exception as exc:
        print("Production blocked:", str(exc) if type(exc) is RuntimeError else type(exc).__name__)
        raise SystemExit(1)
