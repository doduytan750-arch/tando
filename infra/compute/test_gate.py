import copy
import hashlib
import json
from pathlib import Path
import unittest

import gate

SHA = "a" * 40
HEAD = "b" * 40
USER = {"id": 42, "login": "maintainer", "type": "User"}
ENV = {
    "GITHUB_REPOSITORY": gate.REPO, "GITHUB_REPOSITORY_ID": str(gate.REPO_ID),
    "GITHUB_EVENT_NAME": "issue_comment", "GITHUB_REF": "refs/heads/main",
    "GITHUB_RUN_ATTEMPT": "1", "GITHUB_SHA": SHA,
    "GITHUB_ACTOR": "maintainer", "GITHUB_ACTOR_ID": "42",
}
EVENT = {
    "action": "created", "repository": {"id": gate.REPO_ID, "full_name": gate.REPO, "default_branch": "main"},
    "issue": {"number": 1, "state": "open"},
    "comment": {"body": "/deploy production " + SHA, "user": USER},
    "sender": USER,
}

class ProductionGateTests(unittest.TestCase):
    def test_review_policy_pins_match_repository_files(self):
        root = Path(__file__).resolve().parents[2]
        for path, expected in gate.CODERABBIT_POLICY_BLOBS.items():
            with self.subTest(path=path):
                data = (root / path).read_bytes()
                blob = b"blob " + str(len(data)).encode("ascii") + b"\0" + data
                self.assertEqual(hashlib.sha1(blob).hexdigest(), expected)

    def test_exact_command(self):
        self.assertEqual(gate.event_authorization(ENV, EVENT), (SHA, "maintainer", "42"))
        for value in ["/deploy preview", "/deploy production " + HEAD, "/deploy production\nrun", "/deploy production; echo x"]:
            event = copy.deepcopy(EVENT)
            event["comment"]["body"] = value
            with self.assertRaises(RuntimeError):
                gate.event_authorization(ENV, event)

    def test_reject_other_context(self):
        for key, value in [("GITHUB_REF", "refs/heads/preview"), ("GITHUB_RUN_ATTEMPT", "2"),
                           ("GITHUB_EVENT_NAME", "push"), ("GITHUB_REPOSITORY_ID", "1")]:
            with self.subTest(key=key), self.assertRaises(RuntimeError):
                gate.event_authorization({**ENV, key: value}, EVENT)
        for change in ("pr", "bot", "edited", "other_issue"):
            event = copy.deepcopy(EVENT)
            if change == "pr":
                event["issue"]["pull_request"] = {}
            elif change == "bot":
                event["comment"]["user"]["type"] = "Bot"
            elif change == "edited":
                event["action"] = "edited"
            else:
                event["issue"]["number"] = 2
            with self.subTest(change=change), self.assertRaises(RuntimeError):
                gate.event_authorization(ENV, event)

    def test_main_ci_on_second_page(self):
        run = {"id": 42, "path": ".github/workflows/ci.yml", "head_sha": SHA,
               "head_branch": "main", "event": "push", "status": "completed", "conclusion": "success"}
        pages = []
        def get(path):
            if "/git/ref/" in path:
                return {"object": {"sha": SHA}}
            if "/actions/runs?" in path:
                page = int(path.rsplit("=", 1)[1])
                pages.append(page)
                return {"workflow_runs": [{**run, "path": ".github/workflows/api-production.yml"}] * 100 if page == 1 else [run]}
            if "/actions/runs/42/jobs?" in path:
                return {"jobs": [{"name": n, "status": "completed", "conclusion": "success"} for n in gate.CHECKS]}
            raise AssertionError(path)
        gate.verify_main_ci(SHA, get)
        self.assertEqual(pages, [1, 2])

    def test_main_ci_requires_all_six_exact_jobs(self):
        names = {
            "backend", "flutter", "release-infra", "customer-web",
            "android (admin, lib/main_admin.dart, vn.tando.sales)",
            "android (customer, lib/main_customer.dart, vn.tando.order)",
        }
        self.assertEqual(gate.CHECKS, names)
        run = {"id": 1, "path": ".github/workflows/ci.yml", "head_sha": SHA,
               "head_branch": "main", "event": "push", "status": "completed", "conclusion": "success"}
        jobs = [{"name": n, "status": "completed", "conclusion": "success"} for n in sorted(names)]
        def verify(actual_jobs):
            def get(path):
                if "/git/ref/" in path:
                    return {"object": {"sha": SHA}}
                if "/actions/runs?" in path:
                    return {"workflow_runs": [run]}
                if "/actions/runs/1/jobs?" in path:
                    return {"jobs": actual_jobs}
                raise AssertionError(path)
            gate.verify_main_ci(SHA, get)
        verify(jobs)
        for invalid in (
            [j for j in jobs if j["name"] != "customer-web"],
            [{**j, "conclusion": "failure"} if j["name"] == "customer-web" else j for j in jobs],
            [{**j, "conclusion": "skipped"} if j["name"] == "customer-web" else j for j in jobs],
            jobs + [jobs[0]],
            [{**j, "name": "unrelated"} if j["name"] == "customer-web" else j for j in jobs],
        ):
            with self.subTest(jobs=invalid), self.assertRaises(RuntimeError):
                verify(invalid)

    def test_intake_release_requires_successful_exact_main_proof_jobs(self):
        runs = [
            {"id": 1, "path": ".github/workflows/ci.yml", "event": "push"},
            {"id": 2, "path": ".github/workflows/api-production.yml", "event": "issue_comment"},
            {"id": 3, "path": ".github/workflows/turso-production.yml", "event": "issue_comment"},
        ]
        runs = [{**r, "head_sha": SHA, "head_branch": "main", "run_attempt": 1,
                 "status": "completed", "conclusion": "success"} for r in runs]

        def job(name):
            return {"name": name, "status": "completed", "conclusion": "success", "steps": []}

        all_jobs = {
            1: [job(name) for name in gate.CHECKS],
            2: [job("gate"), job("deploy"), job("api-release-proof")],
            3: [job("gate"), job("database"), job("sales-release-proof")],
        }

        def verify(actual_runs=runs, actual_jobs=all_jobs):
            def get(path):
                if "/git/ref/" in path:
                    return {"object": {"sha": SHA}}
                if "/actions/runs?" in path:
                    return {"workflow_runs": actual_runs}
                if "/jobs?" in path:
                    return {"jobs": actual_jobs[int(path.split("/actions/runs/")[1].split("/")[0])]}
                raise AssertionError(path)
            gate.verify_intake_rollout(SHA, get)

        # Real regression: job-level results present, every steps array empty.
        verify()
        for run_id in (2, 3):
            for invalid in (
                all_jobs[run_id][:-1],
                all_jobs[run_id] + [all_jobs[run_id][-1]],
                [{**j, "conclusion": "skipped"} if i == 2 else j
                 for i, j in enumerate(all_jobs[run_id])],
                [{**j, "conclusion": "failure"} if i == 1 else j
                 for i, j in enumerate(all_jobs[run_id])],
                [{**j, "status": "in_progress"} if i == 2 else j
                 for i, j in enumerate(all_jobs[run_id])],
                [{**j, "name": "unrelated-proof"} if i == 2 else j
                 for i, j in enumerate(all_jobs[run_id])],
            ):
                with self.subTest(run=run_id, jobs=invalid), self.assertRaisesRegex(RuntimeError, "successful combined sales migration"):
                    verify(actual_jobs={**all_jobs, run_id: invalid})
            for change in ({"head_sha": HEAD}, {"head_branch": "other"},
                           {"event": "workflow_dispatch"}, {"run_attempt": 2},
                           {"status": "in_progress"}, {"conclusion": "failure"}):
                with self.subTest(run=run_id, change=change), self.assertRaisesRegex(RuntimeError, "successful combined sales migration"):
                    verify(actual_runs=[{**r, **change} if r["id"] == run_id else r for r in runs])


    def test_release_gates(self):
        def fake_get(path, failure=None):
            if "/permission" in path:
                return {"permission": "read" if failure == "actor" else "write", "user": USER}
            if "/git/ref/" in path:
                return {"object": {"sha": HEAD if failure == "main" else SHA}}
            if "/actions/runs?branch=main&per_page=100" in path:
                run = {"id": 1, "path": ".github/workflows/ci.yml", "head_sha": SHA,
                       "head_branch": "main", "event": "push", "status": "completed", "conclusion": "success"}
                changes = {"wrong-workflow": {"path": ".github/workflows/apk-release.yml"},
                           "wrong-sha": {"head_sha": HEAD}, "wrong-branch": {"head_branch": "feature"},
                           "wrong-event": {"event": "pull_request"}, "unfinished": {"status": "in_progress"},
                           "failed-run": {"conclusion": "failure"}}
                run.update(changes.get(failure, {}))
                # A successful unrelated workflow must not substitute for CI.
                return {"workflow_runs": [{**run, "id": 2, "path": ".github/workflows/api-production.yml"}, run]}
            if "/actions/runs/" in path:
                return {"jobs": [{"name": n, "status": "completed", "conclusion": "failure" if failure == "ci" else "success"}
                                 for n in gate.CHECKS]}
            if "/check-runs?" in path:
                return {"check_runs": []}
            if "/commits/" in path:
                return [{"number": 11, "merge_commit_sha": SHA, "merged_at": "now", "base": {"ref": "main"}}]
            if "/pulls/" in path:
                return {"number": 11, "merged": True, "merge_commit_sha": SHA, "head": {"sha": HEAD}}
            if "/issues/" in path:
                receipt = {"code_review": {"commit_sha": SHA if failure == "stale" else HEAD,
                                           "status": "completed", "has_any_findings": failure == "codex",
                                           "has_unresolved_findings": failure == "codex"}}
                return [{"user": {"login": "chatgpt-codex-connector[bot]"},
                         "body": "<!-- codex-review-state:v1 " + json.dumps(receipt) + " -->"}]
            raise AssertionError(path)
        gate.verify_release(SHA, "maintainer", "42", fake_get)
        for failure in ("actor", "main", "ci", "stale", "codex", "wrong-workflow", "wrong-sha",
                        "wrong-branch", "wrong-event", "unfinished", "failed-run"):
            with self.subTest(failure=failure), self.assertRaises(RuntimeError):
                gate.verify_release(SHA, "maintainer", "42", lambda p: fake_get(p, failure))

class CodeRabbitGateTests(unittest.TestCase):
    def test_review_requires_exact_head_trusted_check_and_approval(self):
        prefix = "repos/" + gate.REPO
        check = {
            "name": "CodeRabbit", "head_sha": HEAD, "status": "completed", "conclusion": "success",
            "app": {"id": gate.CODERABBIT_APP_ID, "slug": "coderabbitai", "owner": {"login": "coderabbitai"}},
            "pull_requests": [{"number": 11, "head": {"sha": HEAD, "repo": {"id": gate.REPO_ID}},
                               "base": {"repo": {"id": gate.REPO_ID}}}],
            "output": {"summary": "Result: Success - Review completed"},
            "details_url": "https://app.coderabbit.ai/change-stack/" + gate.REPO + "/pull/11?scope=test",
            "started_at": "2026-12-02T15:00:00Z",
            "completed_at": "2026-12-02T15:01:30Z",
        }
        review = {
            "id": 1, "commit_id": HEAD, "state": "APPROVED",
            "user": {"login": "coderabbitai[bot]", "id": gate.CODERABBIT_BOT_ID, "type": "Bot"},
            "submitted_at": "2026-12-02T15:01:00Z",
        }
        def get(path, failure=None):
            if "/issues/" in path:
                def receipt(sha, status, **findings):
                    data = {"code_review": {"commit_sha": sha, "status": status, **findings}}
                    return {"user": {"login": "chatgpt-codex-connector[bot]"},
                            "body": "<!-- codex-review-state:v1 " + json.dumps(data) + " -->"}
                finding = receipt(HEAD, "completed", has_any_findings=True, has_unresolved_findings=True)
                if failure == "codex-finding":
                    return [finding]
                if failure == "codex-finding-then-failed":
                    return [finding, receipt(HEAD, "failed")]
                if failure == "codex-finding-then-other-head":
                    return [finding, receipt(SHA, "completed", has_any_findings=False, has_unresolved_findings=False)]
                if failure == "codex-missing-fields":
                    return [receipt(HEAD, "completed", has_any_findings=False), receipt(HEAD, "failed")]
                return [receipt(HEAD, "failed")]
            if "/contents/" in path:
                name, ref = path.split("/contents/", 1)[1].split("?ref=")
                self.assertEqual(ref, HEAD)
                return {"type": "file", "sha": "0" * 40 if (failure == "changed-policy" and name == ".coderabbit.yaml")
                        or (failure == "changed-agents-policy" and name == "AGENTS.md")
                        else gate.CODERABBIT_POLICY_BLOBS[name]}
            if "/check-runs?" in path:
                c = copy.deepcopy(check)
                if failure == "wrong-app":
                    c["app"]["id"] = 123
                if failure == "wrong-check-head":
                    c["head_sha"] = SHA
                if failure == "wrong-pr":
                    c["pull_requests"][0]["number"] = 12
                if failure == "wrong-repo":
                    c["pull_requests"][0]["base"]["repo"]["id"] = 12
                if failure == "pending-check":
                    c["status"] = "in_progress"
                if failure == "failed-check":
                    c["conclusion"] = "failure"
                if failure == "skipped-review":
                    c["output"]["summary"] = "Review skipped"
                if failure == "missing-associations":
                    del c["pull_requests"]
                if failure and failure.startswith("empty-"):
                    c["pull_requests"] = []
                    bad_urls = {
                        "empty-wrong-url-pr": c["details_url"].replace("/11?", "/12?"),
                        "empty-wrong-url-repo": c["details_url"].replace(gate.REPO, "other/repo"),
                        "empty-wrong-url-host": c["details_url"].replace("app.coderabbit.ai", "app.coderabbit.ai.evil.example"),
                        "empty-wrong-url-scheme": c["details_url"].replace("https://", "http://"),
                        "empty-missing-url": None,
                    }
                    if failure in bad_urls:
                        c["details_url"] = bad_urls[failure]
                return {"check_runs": [] if failure == "missing-check" else
                        [c, copy.deepcopy(c)] if failure == "ambiguous-check" else [c]}
            if path == prefix + "/pulls/11":
                if failure == "followup-substantive":
                    # A new substantive review without a subsequent owner merge is blocked.
                    return {"number": 11, "merged": False}
                if failure and failure.startswith("owner-commented"):
                    return {
                        "number": 11, "merged": failure != "owner-commented-unmerged",
                        "merged_by": {"id": 42 if failure == "owner-commented-wrong-owner" else int(gate.OWNER_ID),
                                      "type": "User"},
                        "merged_at": "2026-12-02T15:01:10Z" if failure == "owner-commented-early-merge" else "2026-12-02T15:02:00Z",
                        "head": {"sha": SHA if failure == "owner-commented-wrong-head" else HEAD,
                                 "repo": {"id": gate.REPO_ID}},
                        "base": {"ref": "main", "repo": {"id": gate.REPO_ID}},
                    }
                self.assertTrue(failure and failure.startswith("empty-"))
                return {
                    "number": 12 if failure == "empty-wrong-pr-number" else 11,
                    "merged": failure != "empty-unmerged",
                    "head": {"sha": SHA if failure == "empty-wrong-pr-head" else HEAD,
                             "repo": {"id": 12 if failure == "empty-wrong-head-repo" else gate.REPO_ID}},
                    "base": {"ref": "feature" if failure == "empty-wrong-base" else "main",
                             "repo": {"id": 12 if failure == "empty-wrong-base-repo" else gate.REPO_ID}},
                }
            if "/reviews?" in path:
                v = copy.deepcopy(review)
                if failure == "fake-bot":
                    v["user"]["id"] = 123
                if failure == "human":
                    v["user"]["type"] = "User"
                if failure in ("stale-approval", "empty-stale-approval"):
                    v["commit_id"] = SHA
                if failure == "old-approval":
                    v["submitted_at"] = "2026-12-02T14:59:00Z"
                if failure == "dismissed":
                    v["state"] = "DISMISSED"
                if failure == "findings":
                    return [v, {**v, "id": 2, "state": "CHANGES_REQUESTED"}]
                if failure and failure.startswith("owner-commented"):
                    v["state"] = "COMMENTED"
                    v["body"] = "" if failure == "owner-commented-empty" else "Non-blocking comments"
                    if failure == "owner-commented-stale-review":
                        v["commit_id"] = SHA
                    if failure == "owner-commented-change-request":
                        return [{**v, "state": "CHANGES_REQUESTED"}, {**v, "id": 2}]
                    if failure == "owner-commented-dismissed":
                        return [{**v, "state": "DISMISSED"}, {**v, "id": 2}]
                    return [v]
                if failure and failure.startswith("followup-"):
                    old = {**v, "id": 1, "state": "CHANGES_REQUESTED", "commit_id": SHA}
                    approved = {**v, "id": 2}
                    follow = {**v, "id": 3, "state": "COMMENTED", "body": ""}
                    if failure == "followup-substantive":
                        follow["body"] = "New finding"
                    if failure == "followup-stale":
                        follow["commit_id"] = SHA
                    if failure == "followup-dismissed":
                        approved["state"] = "DISMISSED"
                    if failure == "followup-changes-requested":
                        return [old, approved, follow, {**v, "id": 4, "state": "CHANGES_REQUESTED"}]
                    return [old, approved, follow]
                return [] if failure == "missing-approval" else [v]
            if "/comments?" in path and "/pulls/" in path:
                original = {"id": 101, "pull_request_review_id": 1, "commit_id": SHA,
                            "original_commit_id": SHA,
                            "path": "infra/customer-web/proxy.test.mjs",
                            "user": copy.deepcopy(review["user"])}
                reply = {"id": 102, "pull_request_review_id": 3, "in_reply_to_id": 101,
                         "commit_id": HEAD, "path": original["path"],
                         "user": copy.deepcopy(review["user"])}
                if failure in ("followup-anchored-reply", "followup-reanchored-parent",
                               "followup-bad-anchor", "followup-missing-anchor"):
                    reply["commit_id"] = SHA
                if failure == "followup-reanchored-parent":
                    original["commit_id"] = HEAD
                if failure == "followup-bad-anchor":
                    original["original_commit_id"] = "c" * 40
                if failure == "followup-missing-anchor":
                    del original["original_commit_id"]
                if failure == "followup-wrong-parent-author":
                    original["user"]["id"] = 123
                if failure == "followup-wrong-path":
                    reply["path"] = "other.py"
                if failure == "followup-new-thread":
                    del reply["in_reply_to_id"]
                if failure == "followup-missing-parent":
                    reply["in_reply_to_id"] = 999
                if failure == "followup-wrong-author":
                    reply["user"]["id"] = 123
                if failure == "followup-wrong-head":
                    reply["commit_id"] = "d" * 40
                if failure == "followup-new-parent":
                    original["pull_request_review_id"] = 3
                return [original] if failure == "followup-no-replies" else [original, reply]
            raise AssertionError(path)
        self.assertEqual(gate.verify_code_review(prefix, 11, HEAD, get, actor_id=gate.OWNER_ID), "CodeRabbit")
        self.assertEqual(gate.verify_code_review(prefix, 11, HEAD,
                                                lambda path: get(path, "owner-commented"),
                                                actor_id=gate.OWNER_ID), "CodeRabbit (owner accepted comments)")
        for failure in ("owner-commented-unmerged", "owner-commented-wrong-owner",
                        "owner-commented-early-merge", "owner-commented-wrong-head",
                        "owner-commented-empty", "owner-commented-stale-review",
                        "owner-commented-change-request", "owner-commented-dismissed"):
            with self.subTest(failure=failure), self.assertRaises(RuntimeError):
                gate.verify_code_review(prefix, 11, HEAD, lambda path: get(path, failure),
                                        actor_id=gate.OWNER_ID)
        self.assertEqual(gate.verify_code_review(prefix, 11, HEAD,
                                                lambda path: get(path, "empty-association"),
                                                actor_id=gate.OWNER_ID), "CodeRabbit")
        self.assertEqual(gate.verify_code_review(prefix, 11, HEAD,
                                                lambda path: get(path, "followup-reply"),
                                                actor_id=gate.OWNER_ID), "CodeRabbit")
        self.assertEqual(gate.verify_code_review(prefix, 11, HEAD,
                                                lambda path: get(path, "followup-anchored-reply"),
                                                actor_id=gate.OWNER_ID), "CodeRabbit")
        self.assertEqual(gate.verify_code_review(prefix, 11, HEAD,
                                                lambda path: get(path, "followup-reanchored-parent"),
                                                actor_id=gate.OWNER_ID), "CodeRabbit")
        for failure in ("followup-bad-anchor", "followup-missing-anchor",
                        "followup-wrong-parent-author", "followup-wrong-path",
                        "followup-substantive", "followup-stale", "followup-dismissed",
                        "followup-changes-requested", "followup-new-thread",
                        "followup-missing-parent", "followup-wrong-author",
                        "followup-wrong-head", "followup-new-parent", "followup-no-replies"):
            with self.subTest(failure=failure), self.assertRaises(RuntimeError):
                gate.verify_code_review(prefix, 11, HEAD, lambda path: get(path, failure),
                                        actor_id=gate.OWNER_ID)
        with self.assertRaisesRegex(RuntimeError, "requires repository owner"):
            gate.verify_code_review(prefix, 11, HEAD, get, actor_id="42")
        for failure in ("wrong-app", "wrong-check-head", "wrong-pr", "wrong-repo", "pending-check",
                        "failed-check", "skipped-review", "missing-check", "fake-bot", "human",
                        "stale-approval", "old-approval", "dismissed", "findings", "missing-approval",
                        "codex-finding", "codex-finding-then-failed", "codex-finding-then-other-head",
                        "codex-missing-fields", "changed-policy", "changed-agents-policy", "missing-associations", "ambiguous-check",
                        "empty-wrong-url-pr", "empty-wrong-url-repo", "empty-wrong-url-host",
                        "empty-wrong-url-scheme", "empty-missing-url", "empty-wrong-pr-number",
                        "empty-unmerged", "empty-wrong-pr-head", "empty-wrong-head-repo",
                        "empty-wrong-base", "empty-wrong-base-repo", "empty-stale-approval"):
            with self.subTest(failure=failure), self.assertRaises(RuntimeError):
                gate.verify_code_review(prefix, 11, HEAD, lambda path: get(path, failure),
                                        actor_id=gate.OWNER_ID)

if __name__ == "__main__":
    unittest.main()
