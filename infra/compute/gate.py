#!/usr/bin/env python3
"""Authorize a fresh explicit Issue #1 command against the exact reviewed main."""
import json
import os
import re
import subprocess
import sys
import urllib.request
from datetime import datetime

REPO = "doduytan750-arch/tando"
REPO_ID = 1477542537
CODERABBIT_APP_ID = 347564
CODERABBIT_BOT_ID = 136622811
OWNER_ID = "362975011"
# Pin the owner-authorized repository review policy. Changes to these files
# require a separately reviewed policy update, not merely a bot check.
CODERABBIT_POLICY_BLOBS = {
    ".coderabbit.yaml": "6cecf5a9ad1edf0ae0bfcd346c3defa46d5cc518",
    "AGENTS.md": "bef79ef85a52fca5fe1e4ca5b020e842f608c15f",
}
CHECKS = {
    "backend", "flutter", "release-infra", "customer-web",
    "android (admin, lib/main_admin.dart, vn.tando.sales)",
    "android (customer, lib/main_customer.dart, vn.tando.order)",
}

def require(ok, message):
    if not ok:
        raise RuntimeError(message)

def event_authorization(env, event, *, command="/deploy production", require_sha=False, suffix=""):
    sha = env.get("GITHUB_SHA", "")
    actor = env.get("GITHUB_ACTOR", "")
    actor_id = env.get("GITHUB_ACTOR_ID", "")
    require(env.get("GITHUB_REPOSITORY") == REPO
            and env.get("GITHUB_REPOSITORY_ID") == str(REPO_ID)
            and env.get("GITHUB_EVENT_NAME") == "issue_comment"
            and env.get("GITHUB_REF") == "refs/heads/main"
            and not env.get("GITHUB_HEAD_REF")
            and env.get("GITHUB_RUN_ATTEMPT") == "1"
            and re.fullmatch(r"[0-9a-f]{40}", sha) is not None,
            "fresh comment on default main required")
    require(re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9-]{0,38}", actor) is not None
            and re.fullmatch(r"[1-9][0-9]*", actor_id) is not None,
            "invalid actor")
    repo, issue, comment = (event.get(k) or {} for k in ("repository", "issue", "comment"))
    require(event.get("action") == "created"
            and repo.get("id") == REPO_ID and repo.get("full_name") == REPO
            and repo.get("default_branch") == "main"
            and issue.get("number") == 1 and "pull_request" not in issue
            and issue.get("state") == "open",
            "only a new comment on open Master Plan issue #1 is allowed")
    commands = (command + " " + sha + suffix,) if require_sha else (command, command + " " + sha + suffix)
    require(comment.get("body") in commands, "exact production command and SHA required")
    for user in (comment.get("user") or {}, event.get("sender") or {}):
        require(user.get("login") == actor and str(user.get("id")) == actor_id
                and user.get("type") == "User", "human comment author required")
    return sha, actor, actor_id

def api(path):
    result = subprocess.run(["gh", "api", path], capture_output=True,
                            check=True, text=True, timeout=30)
    return json.loads(result.stdout)

def verify_ci_jobs(jobs):
    # Legacy receipts remain valid; new CI has one stable aggregate that
    # explicitly rejects skipped selected jobs and unexpected build results.
    names = {j.get("name") for j in jobs}
    require(len(names) == len(jobs), "ambiguous main CI jobs")
    if names == CHECKS:
        require(all(j.get("status") == "completed" and j.get("conclusion") == "success" for j in jobs),
                "all required main checks must pass")
        return
    required = {"scope", "ci-result", "release-policy", "backend", "flutter", "customer-web", "release-infra"}
    require(required <= names and names <= required | CHECKS | {"android"},
            "missing scoped main CI checks")
    android = names & {"android", *(name for name in CHECKS if name.startswith("android ("))}
    require(bool(android) and ("android" not in android or len(android) == 1),
            "missing or ambiguous Android scope")
    by_name = {j["name"]: j for j in jobs}
    require(all(j.get("status") == "completed" and j.get("conclusion") in ("success", "skipped") for j in jobs)
            and all(by_name[n]["conclusion"] == "success" for n in ("scope", "ci-result")),
            "all required main checks must pass (scoped CI)")

def verify_main_ci(sha, get=api):
    prefix = "repos/" + REPO
    require(re.fullmatch(r"[0-9a-f]{40}", sha) is not None, "invalid main SHA")
    require(get(prefix + "/git/ref/heads/main").get("object", {}).get("sha") == sha,
            "main advanced; send a new command")
    # The workflow-specific combined head_sha/status filter can omit a completed
    # run. Use the repository's main run list and verify every field locally.
    page = 1
    while True:
        runs = get(prefix + "/actions/runs?branch=main&per_page=100&page=" + str(page))
        entries = runs.get("workflow_runs", [])
        valid = [r for r in entries
                 if r.get("path") == ".github/workflows/ci.yml"
                 and r.get("head_sha") == sha and r.get("head_branch") == "main"
                 and r.get("event") in ("push", "workflow_dispatch")
                 and r.get("status") == "completed" and r.get("conclusion") == "success"]
        if valid or len(entries) < 100:
            break
        page += 1
    require(bool(valid), "exact main CI has not passed")
    jobs = get(prefix + "/actions/runs/" + str(valid[0]["id"]) + "/jobs?per_page=100").get("jobs", [])
    verify_ci_jobs(jobs)
    require(get(prefix + "/git/ref/heads/main").get("object", {}).get("sha") == sha,
            "main advanced; send a new command")

API_ORIGIN = "https://ik5uf7pptx22qo81b0vzfr2e.sin.prisma.build"
RUNTIME_COMPUTE = {"build.sh", "module.mjs", "package.json", "package-lock.json",
                   "prisma.config.ts", "runtime.mjs", "service.mjs"}

def tree_signature(sha, get=api, *, schema=False):
    require(isinstance(sha, str) and re.fullmatch(r"[0-9a-f]{40}", sha), "invalid API source revision")
    data = get("repos/" + REPO + "/git/trees/" + sha + "?recursive=1")
    require(isinstance(data, dict) and data.get("truncated") is False and isinstance(data.get("tree"), list),
            "incomplete source tree")
    def relevant(path):
        if schema:
            return path.startswith("backend/prisma/")
        return path.startswith("backend/") or (
            path.startswith("infra/compute/") and path.split("/", 2)[2] in RUNTIME_COMPUTE)
    items = sorted((x["path"], x["mode"], x["sha"]) for x in data["tree"]
                   if x.get("type") == "blob" and relevant(x["path"]))
    require(bool(items), "missing API source inputs")
    return items

def live_api_revision(origin):
    from smoke import NoRedirect
    require(origin == API_ORIGIN, "incorrect production API origin")
    opener = urllib.request.build_opener(NoRedirect())
    revision = None
    for path, expected in (("/healthz", {"status": "ok", "service": "tando-api"}),
                           ("/readyz", {"status": "ready"})):
        req = urllib.request.Request(origin + path, headers={"Cache-Control": "no-cache"})
        with opener.open(req, timeout=20) as reply:
            require(reply.status == 200 and json.loads(reply.read(4096)) == expected,
                    "production API not ready")
            if path == "/healthz":
                revision = reply.headers.get("X-Tando-Revision")
    require(isinstance(revision, str) and re.fullmatch(r"[0-9a-f]{40}", revision),
            "missing live API revision")
    return revision

def production_receipts(get=api):
    prefix = "repos/" + REPO
    required = {
        ".github/workflows/api-production.yml": {"gate", "deploy", "api-release-proof"},
        ".github/workflows/turso-production.yml": {"gate", "database", "sales-release-proof"},
    }
    page = 1
    while True:
        runs = get(prefix + "/actions/runs?branch=main&per_page=100&page=" + str(page)).get("workflow_runs", [])
        for run in runs:
            path = run.get("path")
            if (path not in required or run.get("head_branch") != "main"
                    or run.get("event") != "issue_comment"):
                continue
            # Keep failed, cancelled and unfinished Turso attempts visible.
            # The run list is newest first; a later actual DB attempt must
            # invalidate an older successful receipt, not be filtered out.
            if path == ".github/workflows/api-production.yml" and (
                    run.get("run_attempt") != 1 or run.get("status") != "completed"
                    or run.get("conclusion") != "success"):
                continue
            yield run, required[path]
        if len(runs) < 100:
            break
        page += 1

def receipt_jobs(run, get=api):
    path = "repos/" + REPO + "/actions/runs/" + str(run["id"]) + "/jobs?per_page=100"
    # Always request all attempts: a rerun may start after the run list
    # was read. Never let a stale run_attempt hide earlier admitted DB work.
    jobs = []
    page = 1
    while True:
        batch = get(path + "&filter=all&page=" + str(page)).get("jobs", [])
        jobs.extend(batch)
        if len(batch) < 100:
            return jobs
        page += 1

def turso_attempt_admitted(jobs):
    # The database job depends on the gate's success. Ordinary issue comments,
    # queued events and rejected gates cannot execute production DB work.
    # Once admitted (or any DB work is observed), missing/failed proof blocks
    # reuse, including an admitted job cancelled before its DB step starts.
    return any(
        (j.get("name") == "gate" and j.get("status") == "completed"
         and j.get("conclusion") == "success")
        or (j.get("name") == "database" and (
            j.get("status") == "in_progress"
            or (j.get("status") == "completed"
                and j.get("conclusion") not in (None, "skipped"))))
        for j in jobs)

def receipt_passed(run, required, get=api, *, jobs=None):
    if jobs is None:
        jobs = receipt_jobs(run, get)
    return (run.get("run_attempt") == 1 and run.get("status") == "completed"
            and run.get("conclusion") == "success"
            and len(jobs) == len(required)
            and {j.get("name") for j in jobs} == required and all(
                j.get("status") == "completed" and j.get("conclusion") == "success"
                and j.get("run_attempt", 1) == 1 for j in jobs))

def verify_compatible_api(sha, get=api, *, origin=None, schema=False):
    """Reuse a proven live deployment only when its runtime inputs are identical."""
    require(get("repos/" + REPO + "/git/ref/heads/main").get("object", {}).get("sha") == sha,
            "main advanced; send a new command")
    live = live_api_revision(origin or os.environ.get("TANDO_API_ORIGIN"))
    require(live == sha or tree_signature(live, get) == tree_signature(sha, get),
            "Backend runtime changed; deploy Backend before this client release")
    schema_signature = tree_signature(sha, get, schema=True) if schema else None
    api_ok = False
    schema_ok = not schema
    for run, required in production_receipts(get):
        revision = run.get("head_sha")
        if not api_ok and run["path"] == ".github/workflows/api-production.yml" and revision == live:
            api_ok = receipt_passed(run, required, get)
        if not schema_ok and run["path"] == ".github/workflows/turso-production.yml":
            jobs = receipt_jobs(run, get)
            # Ignore unadmitted events, including queued ordinary comments.
            # Never fall back past a newer admitted or observed DB attempt.
            if not turso_attempt_admitted(jobs):
                continue
            require(receipt_passed(run, required, get, jobs=jobs)
                    and tree_signature(revision, get, schema=True) == schema_signature,
                    "latest Turso attempt lacks matching successful schema proof; verify schema read-only")
            schema_ok = True
        if api_ok and schema_ok:
            break
    require(api_ok and schema_ok, "live API or matching schema proof missing")
    require(get("repos/" + REPO + "/git/ref/heads/main").get("object", {}).get("sha") == sha,
            "main advanced; send a new command")
    print("Compatible production API:", live)
    return live

def verify_intake_rollout(sha, get=api):
    """Require exact-main deployment and schema receipts before APK publication."""
    verify_main_ci(sha, get)
    prefix = "repos/" + REPO
    # GitHub may omit all step metadata even for completed successful jobs.
    # Dedicated, reviewed proof jobs validate actual upstream step outcomes
    # and exact maintenance mode in the workflow itself. Ordinary successful
    # deploy/database jobs (or skipped proof jobs) are never sufficient.
    requirements = {
        ".github/workflows/api-production.yml": {"gate", "deploy", "api-release-proof"},
        ".github/workflows/turso-production.yml": {"gate", "database", "sales-release-proof"},
    }
    proven = set()
    page = 1
    while len(proven) < len(requirements):
        entries = get(prefix + "/actions/runs?branch=main&per_page=100&page=" + str(page)).get("workflow_runs", [])
        for run in entries:
            path = run.get("path")
            if (path not in requirements or path in proven or run.get("head_sha") != sha
                    or run.get("head_branch") != "main" or run.get("event") != "issue_comment"
                    or run.get("run_attempt") != 1
                    or run.get("status") != "completed" or run.get("conclusion") != "success"):
                continue
            jobs = get(prefix + "/actions/runs/" + str(run["id"]) + "/jobs?per_page=100").get("jobs", [])
            required = requirements[path]
            if (len(jobs) == len(required) and {j.get("name") for j in jobs} == required
                    and all(j.get("status") == "completed" and j.get("conclusion") == "success" for j in jobs)):
                proven.add(path)
        if len(entries) < 100:
            break
        page += 1
    require(proven == set(requirements), "Release requires exact-main production API and successful combined sales migration or read-only schema verification")
    require(get(prefix + "/git/ref/heads/main").get("object", {}).get("sha") == sha,
            "main advanced; send a new command")

def verify_code_review(prefix, number, head, get=api, *, actor_id=None):
    """Accept clean Codex or an actual completed CodeRabbit review of this head.

    A substantive COMMENTED verdict requires a subsequent repository-owner
    merge. A check alone, owner summary, skipped or stale review never suffices.
    An actual completed Codex finding cannot be bypassed.
    """
    comments = []
    page = 1
    while True:
        batch = get(prefix + "/issues/" + str(number) + "/comments?per_page=100&page=" + str(page))
        require(isinstance(batch, list), "invalid review comments")
        comments.extend(batch)
        if len(batch) < 100:
            break
        page += 1
    receipts = []
    for c in comments:
        if c.get("user", {}).get("login") != "chatgpt-codex-connector[bot]":
            continue
        match = re.search(r"<!-- codex-review-state:v1 (.*?) -->", c.get("body") or "")
        if match:
            receipts.append(json.loads(match.group(1)).get("code_review") or {})
    if receipts:
        latest = receipts[-1]
        if latest.get("commit_sha") == head and latest.get("status") == "completed":
            require(latest.get("has_any_findings") is False
                    and latest.get("has_unresolved_findings") is False,
                    "exact PR head must have clean Codex review")
            return "Codex"
    require(not any(r.get("commit_sha") == head and r.get("status") == "completed"
                    and (r.get("has_any_findings") is not False
                         or r.get("has_unresolved_findings") is not False)
                    for r in receipts),
            "completed Codex finding on this head cannot be bypassed")
    # A CodeRabbit check authenticates the reviewing app, not its configuration.
    # Restrict this alternate production authorization to the repository owner
    # and the explicitly pinned review policy on the exact reviewed head.
    require(actor_id == OWNER_ID, "CodeRabbit production authorization requires repository owner")
    for path, blob in CODERABBIT_POLICY_BLOBS.items():
        policy = get(prefix + "/contents/" + path + "?ref=" + head)
        require(isinstance(policy, dict) and policy.get("type") == "file"
                and policy.get("sha") == blob,
                "CodeRabbit review policy differs from the approved configuration")
    # Pin the actual CodeRabbit app and review; both must identify the same
    # reviewed head and PR. A successful check alone is not sufficient.
    checks = get(prefix + "/commits/" + head + "/check-runs?check_name=CodeRabbit&filter=latest&per_page=100")
    require(isinstance(checks, dict), "invalid CodeRabbit check response")
    matching = []
    for check in checks.get("check_runs", []):
        app = check.get("app") or {}
        if (check.get("name") == "CodeRabbit" and check.get("head_sha") == head
                and app.get("id") == CODERABBIT_APP_ID and app.get("slug") == "coderabbitai"
                and (app.get("owner") or {}).get("login") == "coderabbitai"):
            matching.append(check)
    require(len(matching) == 1, "exact PR head CodeRabbit check missing or ambiguous")
    check = matching[0]
    associations = check.get("pull_requests")
    require(isinstance(associations, list), "invalid CodeRabbit PR associations")
    if associations:
        require(any(p.get("number") == number
                    and (p.get("head") or {}).get("sha") == head
                    and ((p.get("head") or {}).get("repo") or {}).get("id") == REPO_ID
                    and ((p.get("base") or {}).get("repo") or {}).get("id") == REPO_ID
                    for p in associations), "CodeRabbit check belongs to a different PR")
    else:
        # GitHub may return an empty association list for a merged PR (observed
        # on PR #53, check 143591948075). The pinned app's own details URL
        # must identify the exact repository/PR, and GitHub's PR endpoint
        # must independently confirm the same-repository merged exact head.
        # Never use this fallback for missing or conflicting associations.
        details = check.get("details_url")
        pattern = (r"https://app\.coderabbit\.ai/change-stack/" + re.escape(REPO)
                   + r"/pull/" + str(number) + r"(?:\?[^\s#]*)?")
        require(isinstance(details, str) and re.fullmatch(pattern, details) is not None,
                "CodeRabbit check details do not identify the exact PR")
        pr = get(prefix + "/pulls/" + str(number))
        require(isinstance(pr, dict) and pr.get("number") == number
                and pr.get("merged") is True
                and (pr.get("head") or {}).get("sha") == head
                and ((pr.get("head") or {}).get("repo") or {}).get("id") == REPO_ID
                and (pr.get("base") or {}).get("ref") == "main"
                and ((pr.get("base") or {}).get("repo") or {}).get("id") == REPO_ID,
                "CodeRabbit fallback requires the same-repository merged exact PR head")
    require(check.get("status") == "completed" and check.get("conclusion") == "success"
            and (check.get("output") or {}).get("summary", "").startswith("Result: Success - Review completed"),
            "CodeRabbit must finish an actual successful review")
    reviews = []
    page = 1
    while True:
        batch = get(prefix + "/pulls/" + str(number) + "/reviews?per_page=100&page=" + str(page))
        require(isinstance(batch, list), "invalid CodeRabbit reviews response")
        for review in batch:
            bot = review.get("user") or {}
            if (bot.get("login") == "coderabbitai[bot]" and bot.get("id") == CODERABBIT_BOT_ID
                    and bot.get("type") == "Bot" and review.get("state") != "PENDING"):
                reviews.append(review)
        if len(batch) < 100:
            break
        page += 1
    require(bool(reviews), "CodeRabbit approval required (enable request_changes_workflow)")
    review = max(reviews, key=lambda x: x["id"])
    # The owner can accept non-blocking comments by merging the reviewed head.
    # Do not accept empty inline replies, stale review or explicit change requests.
    if (review.get("state") == "COMMENTED" and review.get("commit_id") == head
            and isinstance(review.get("body"), str) and review["body"].strip()):
        require(not any(r.get("commit_id") == head and r.get("state") in ("CHANGES_REQUESTED", "DISMISSED")
                        for r in reviews), "CodeRabbit change request or dismissal requires resolution")
        pr = get(prefix + "/pulls/" + str(number))
        merged_by = pr.get("merged_by") or {}
        require(pr.get("number") == number and pr.get("merged") is True
                and str(merged_by.get("id")) == OWNER_ID and merged_by.get("type") == "User"
                and (pr.get("head") or {}).get("sha") == head
                and ((pr.get("head") or {}).get("repo") or {}).get("id") == REPO_ID
                and (pr.get("base") or {}).get("ref") == "main"
                and ((pr.get("base") or {}).get("repo") or {}).get("id") == REPO_ID,
                "CodeRabbit comments require a matching owner-merged PR")
        try:
            started, completed, submitted, merged = (
                datetime.fromisoformat(value.replace("Z", "+00:00")) for value in (
                    check["started_at"], check["completed_at"], review["submitted_at"], pr["merged_at"]))
            require(all(t.tzinfo is not None for t in (started, completed, submitted, merged))
                    and started <= submitted <= merged and started <= completed <= merged,
                    "Owner must merge after the latest completed CodeRabbit review")
        except (KeyError, TypeError, ValueError, AttributeError) as exc:
            raise RuntimeError("invalid CodeRabbit owner acceptance timestamps") from exc
        return "CodeRabbit (owner accepted comments)"
    # A bot reply to an earlier inline thread is not a new review verdict.
    # GitHub records such replies as empty-body COMMENTED reviews (PR #80).
    # Only ignore proven replies on this head to pre-approval threads; any
    # newer change request, dismissal, substantive comment or new thread blocks.
    if review.get("state") == "COMMENTED":
        verdicts = [r for r in reviews if r.get("state") != "COMMENTED"]
        require(bool(verdicts), "CodeRabbit approval required")
        verdict = max(verdicts, key=lambda x: x["id"])
        require(verdict.get("commit_id") == head and verdict.get("state") == "APPROVED",
                "latest CodeRabbit verdict must approve the exact PR head")
        followups = [r for r in reviews if r["id"] > verdict["id"]]
        require(all(r.get("state") == "COMMENTED" and r.get("commit_id") == head
                    and r.get("body") == "" for r in followups),
                "new substantive CodeRabbit review after approval")
        inline = []
        page = 1
        while True:
            batch = get(prefix + "/pulls/" + str(number) + "/comments?per_page=100&page=" + str(page))
            require(isinstance(batch, list), "invalid CodeRabbit inline comments")
            inline.extend(batch)
            if len(batch) < 100:
                break
            page += 1
        by_id = {c["id"]: c for c in inline}
        earlier = {r["id"]: r for r in reviews if r["id"] < verdict["id"]}
        for followup in followups:
            replies = [c for c in inline if c.get("pull_request_review_id") == followup["id"]]
            require(bool(replies), "CodeRabbit follow-up must identify earlier inline replies")
            for reply in replies:
                original = by_id.get(reply.get("in_reply_to_id"), {})
                author = reply.get("user") or {}
                parent_review = earlier.get(original.get("pull_request_review_id"), {})
                # The review itself must still belong to the approved head.
                # GitHub may anchor its inline reply to the earlier thread's
                # commit instead (observed PR #87). Accept only that exact
                # verified parent anchor or the current approved head.
                parent_commit = original.get("original_commit_id")
                require((reply.get("commit_id") == head or (
                            isinstance(parent_commit, str)
                            and re.fullmatch(r"[0-9a-f]{40}", parent_commit) is not None
                            and parent_commit == parent_review.get("commit_id")
                            and reply.get("commit_id") == parent_commit))
                        and author.get("login") == "coderabbitai[bot]"
                        and author.get("id") == CODERABBIT_BOT_ID
                        and author.get("type") == "Bot"
                        and original.get("pull_request_review_id") in earlier
                        and (original.get("user") or {}).get("login") == "coderabbitai[bot]"
                        and (original.get("user") or {}).get("id") == CODERABBIT_BOT_ID
                        and (original.get("user") or {}).get("type") == "Bot"
                        and original.get("path") == reply.get("path")
                        and isinstance(original.get("path"), str) and bool(original["path"])
                        and not original.get("in_reply_to_id"),
                        "CodeRabbit follow-up contains a new or unverified inline finding")
        review = verdict
    require(review.get("commit_id") == head and review.get("state") == "APPROVED",
            "latest CodeRabbit review must approve the exact PR head")
    try:
        started = datetime.fromisoformat(check["started_at"].replace("Z", "+00:00"))
        approved = datetime.fromisoformat(review["submitted_at"].replace("Z", "+00:00"))
        require(started.tzinfo is not None and approved.tzinfo is not None and approved >= started,
                "CodeRabbit approval predates latest review")
    except (KeyError, TypeError, ValueError, AttributeError) as exc:
        raise RuntimeError("invalid CodeRabbit review timestamps") from exc
    return "CodeRabbit"


def verify_release(sha, actor, actor_id, get=api):
    prefix = "repos/" + REPO
    permission = get(prefix + "/collaborators/" + actor + "/permission")
    user = permission.get("user") or {}
    require(permission.get("permission") in ("write", "admin")
            and user.get("type") == "User" and str(user.get("id")) == actor_id,
            "current repository write/admin permission required")
    require(get(prefix + "/git/ref/heads/main").get("object", {}).get("sha") == sha,
            "main advanced; send a new command")
    verify_main_ci(sha, get)
    prs = get(prefix + "/commits/" + sha + "/pulls")
    candidates = [p for p in prs if p.get("merge_commit_sha") == sha
                  and p.get("merged_at") and p.get("base", {}).get("ref") == "main"]
    require(len(candidates) == 1, "reviewed merged PR required")
    pr = get(prefix + "/pulls/" + str(candidates[0]["number"]))
    require(pr.get("merged") is True and pr.get("merge_commit_sha") == sha,
            "merged PR does not match main")
    head = pr.get("head", {}).get("sha")
    require(isinstance(head, str) and re.fullmatch(r"[0-9a-f]{40}", head) is not None,
            "missing PR head")
    verify_code_review(prefix, pr["number"], head, get, actor_id=actor_id)
    require(get(prefix + "/git/ref/heads/main").get("object", {}).get("sha") == sha,
            "main advanced; send a new command")

if __name__ == "__main__":
    try:
        with open(os.environ["GITHUB_EVENT_PATH"], encoding="utf-8") as f:
            event = json.load(f)
        verify_release(*event_authorization(os.environ, event))
        print("Production command, actor, exact main CI and trusted review verified")
    except Exception as exc:
        print("Production blocked:", str(exc) if type(exc) is RuntimeError else type(exc).__name__)
        sys.exit(1)
