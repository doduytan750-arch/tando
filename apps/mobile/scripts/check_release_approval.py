#!/usr/bin/env python3
"""Fail closed unless production environment and independent review are proven."""
import json
import os
import subprocess
import sys

REPO = "doduytan750-arch/tando"
OWNER_ID = 362975011
ENVIRONMENT = "apk-production"

def require(ok, message):
    if not ok:
        raise RuntimeError(message)

def protection(env, policies):
    require(env.get("name") == ENVIRONMENT and type(env.get("id")) is int,
            "production environment is missing")
    rules = [r for r in env.get("protection_rules", []) if r.get("type") == "required_reviewers"]
    require(len(rules) == 1 and rules[0].get("prevent_self_review") is True,
            "required reviewers and prevent self-review must be enabled")
    reviewers = {r["reviewer"]["id"] for r in rules[0].get("reviewers", [])
                 if r.get("type") == "User" and type(r.get("reviewer", {}).get("id")) is int}
    reviewers.discard(OWNER_ID)
    require(bool(reviewers), "configure an independent production reviewer")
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
    return env["id"], reviewers

def verify_approval(history, environment_id, reviewers):
    relevant = [r for r in history if any(e.get("id") == environment_id
                and e.get("name") == ENVIRONMENT for e in r.get("environments", []))]
    require(not any(r.get("state") != "approved" for r in relevant),
            "production has rejected or invalid review")
    require(any(r.get("state") == "approved"
                and r.get("user", {}).get("id") in reviewers for r in relevant),
            "independent production approval missing")

def api(path):
    # gh uses the job's read-only GITHUB_TOKEN; no credentials are printed.
    result = subprocess.run(["gh", "api", path], capture_output=True, check=True, text=True)
    return json.loads(result.stdout)

def main(mode):
    require(mode in ("preflight", "approved"), "invalid approval check")
    require(os.environ.get("GITHUB_REPOSITORY") == REPO
            and os.environ.get("GITHUB_REF") == "refs/heads/main"
            and os.environ.get("GITHUB_ACTOR_ID") == str(OWNER_ID)
            and os.environ.get("GITHUB_RUN_ATTEMPT") == "1",
            "production requires fresh owner dispatch on main")
    prefix = f"repos/{REPO}/environments/{ENVIRONMENT}"
    environment_id, reviewers = protection(api(prefix), api(prefix + "/deployment-branch-policies?per_page=100"))
    if mode == "approved":
        run_id = os.environ["GITHUB_RUN_ID"]
        require(run_id.isdecimal(), "invalid run ID")
        verify_approval(api(f"repos/{REPO}/actions/runs/{run_id}/approvals"), environment_id, reviewers)
    print("Production protection and " + ("independent approval verified" if mode == "approved" else "reviewer configuration verified"))

if __name__ == "__main__":
    try:
        main(sys.argv[1])
    except Exception as exc:
        print("Production blocked:", str(exc) if type(exc) is RuntimeError else type(exc).__name__)
        raise SystemExit(1)
