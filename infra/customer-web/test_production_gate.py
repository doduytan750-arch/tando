import unittest
from unittest.mock import patch
from production_gate import verify_api_receipt, verify_web_release, expected_push_state
from gate import REPO, OWNER_ID

SHA = "a" * 40
PREFIX = "repos/" + REPO

class ProductionGateTests(unittest.TestCase):
    def test_requires_matching_api_receipt(self):
        run = {"id": 1, "path": ".github/workflows/api-production.yml", "head_sha": SHA,
               "head_branch": "main", "event": "issue_comment", "run_attempt": 1,
               "status": "completed", "conclusion": "success"}
        jobs = [{"name": name, "status": "completed", "conclusion": "success"}
                for name in ("gate", "deploy", "api-release-proof")]
        def get(path):
            if "/actions/runs?" in path:
                return {"workflow_runs": [run]}
            if "/jobs?" in path:
                return {"jobs": jobs}
            if path == PREFIX + "/git/ref/heads/main":
                return {"object": {"sha": SHA}}
            raise AssertionError(path)
        verify_api_receipt(SHA, get)
        for key, value in [("head_sha", "b" * 40), ("run_attempt", 2),
                           ("event", "push"), ("head_branch", "preview")]:
            with patch.dict(run, {key: value}), self.assertRaises(RuntimeError):
                verify_api_receipt(SHA, get)
        with patch.dict(jobs[-1], {"conclusion": "skipped"}), self.assertRaises(RuntimeError):
            verify_api_receipt(SHA, get)

    @patch("production_gate.verify_api_receipt")
    @patch("production_gate.verify_release")
    @patch("production_gate.event_authorization")
    def test_owner_and_review_mandatory(self, auth, release, receipt):
        auth.return_value = (SHA, "owner", "1")
        with self.assertRaises(RuntimeError):
            verify_web_release({}, {})
        release.assert_not_called()
        auth.return_value = (SHA, "owner", OWNER_ID)
        self.assertEqual(verify_web_release({}, {}), SHA)
        auth.assert_called_with({}, {}, command="/deploy web production", require_sha=True, suffix="")
        release.assert_called_once()
        receipt.assert_called_once()

    @patch("production_gate.verify_api_receipt")
    @patch("production_gate.verify_release")
    @patch("production_gate.event_authorization")
    def test_pause_requires_exact_explicit_command(self, auth, release, receipt):
        env = {"GITHUB_SHA": SHA}
        event = {"comment": {"body": "/deploy web production " + SHA + " paused"}}
        auth.return_value = (SHA, "owner", OWNER_ID)
        self.assertEqual(expected_push_state(env, event), "paused")
        self.assertEqual(verify_web_release(env, event), SHA)
        auth.assert_called_once_with(env, event, command="/deploy web production", require_sha=True, suffix=" paused")
        for body in ("/deploy web production " + SHA, "/deploy web production " + SHA + " paused ",
                     "/deploy web production " + "b" * 40 + " paused"):
            self.assertEqual(expected_push_state(env, {"comment": {"body": body}}), "ready")

if __name__ == "__main__":
    unittest.main()
