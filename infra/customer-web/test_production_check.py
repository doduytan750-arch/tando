import json
import unittest
from unittest.mock import patch
from production_check import verify_live_api, verify_edge_proof

SHA = "a" * 40

class ReleaseProofTests(unittest.TestCase):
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

if __name__ == "__main__":
    unittest.main()
