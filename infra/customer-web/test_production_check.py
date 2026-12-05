import json
import unittest
from unittest.mock import patch
from production_check import verify_live_api, verify_edge_proof, verify_automatic_push_preflight, request as http_request, ORIGIN, PAGE_USER_AGENT

SHA = "a" * 40

class ReleaseProofTests(unittest.TestCase):
    @patch("production_check.urllib.request.build_opener")
    def test_pages_smoke_headers_only_for_exact_public_host(self, build_opener):
        opener = build_opener.return_value
        response = opener.open.return_value.__enter__.return_value
        response.read.return_value = b"fixture"
        response.status = 200
        for url in (ORIGIN + "/", ORIGIN + "/api/v1/release-check"):
            http_request(url, {"X-Tando-Client": "web"})
            req = opener.open.call_args.args[0]
            self.assertEqual(req.get_header("User-agent"), PAGE_USER_AGENT)
            self.assertEqual(req.get_header("Accept-encoding"), "identity")
            self.assertEqual(req.get_header("Cache-control"), "no-cache")
            self.assertEqual(req.get_header("X-tando-client"), "web")
        for url in ("https://api.example.prisma.build/healthz", ORIGIN + ".invalid/"):
            http_request(url)
            req = opener.open.call_args.args[0]
            self.assertIsNone(req.get_header("User-agent"))
            self.assertIsNone(req.get_header("Accept-encoding"))

    @patch("production_check.request")
    def test_live_revision(self, request):
        body = b'{"status":"ok","service":"tando-api"}'
        request.return_value = (200, {"X-Tando-Revision": SHA}, body)
        verify_live_api("https://api.example.prisma.build", SHA)
        for headers in ({}, {"X-Tando-Revision": "b" * 40}):
            request.return_value = (200, headers, body)
            with self.assertRaisesRegex(RuntimeError, "revision"):
                verify_live_api("https://api.example.prisma.build", SHA)

    @patch("production_check.request")
    def test_edge_proof(self, request):
        headers = {"Cache-Control": "no-store"}
        def reply(revision=SHA, state="ready", status=200):
            request.return_value = (status, headers, json.dumps(
                {"revision": revision, "webPush": state}).encode())
        reply()
        verify_edge_proof(SHA)
        reply(state="paused")
        verify_edge_proof(SHA, "paused")
        reply()
        with self.assertRaisesRegex(RuntimeError, "state differs"):
            verify_edge_proof(SHA, "paused")
        for revision, state, status, error in [
            ("b" * 40, "ready", 200, "revision"),
            (SHA, "paused", 200, "state differs"),
            (SHA, "ready", 503, "authentication"),
        ]:
            reply(revision, state, status)
            with self.assertRaisesRegex(RuntimeError, error):
                verify_edge_proof(SHA)

    @patch("production_check.verify_edge_proof")
    def test_automatic_upload_requires_ready_before_activation(self, proof):
        verify_automatic_push_preflight({"GITHUB_EVENT_NAME": "workflow_run"}, SHA)
        proof.assert_called_once_with(SHA, "ready")
        proof.side_effect = RuntimeError("paused or unavailable")
        with self.assertRaisesRegex(RuntimeError, "paused"):
            verify_automatic_push_preflight({"GITHUB_EVENT_NAME": "workflow_run"}, SHA)
        proof.reset_mock()
        # Explicit owner-authorized recovery can repair the old edge.
        verify_automatic_push_preflight({"GITHUB_EVENT_NAME": "issue_comment"}, SHA)
        proof.assert_not_called()

if __name__ == "__main__":
    unittest.main()
