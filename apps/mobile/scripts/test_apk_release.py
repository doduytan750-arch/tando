import os
import pathlib
import tempfile
import unittest
from types import SimpleNamespace
from unittest.mock import patch
import apk_release as release

class ReleaseTests(unittest.TestCase):
    def test_digest(self):
        with tempfile.TemporaryDirectory() as directory:
            p=pathlib.Path(directory)/"file"
            p.write_bytes(b"abc")
            self.assertEqual(release.digest(p),"ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    def test_origin_rejects_redirect_hosts_and_http(self):
        for url in ["http://tando-apk-release.example.workers.dev",
                    "https://evil.example","https://tando-apk-release.example.workers.dev.evil.example",
                    "https://tando-apk-release.example.workers.dev/path"]:
            with patch.dict(os.environ,{"TANDO_APK_RELEASE_URL":url}):
                with self.assertRaises(RuntimeError):
                    release.origin()
        with patch.dict(os.environ,{"TANDO_APK_RELEASE_URL":"https://tando-apk-release.example.workers.dev"}):
            self.assertEqual(release.origin(),"tando-apk-release.example.workers.dev")
    def test_release_gate_fails_before_network(self):
        base={"CHANNEL":"admin","OPERATION":"publish","GITHUB_REF":"refs/heads/main",
              "GITHUB_EVENT_NAME":"workflow_dispatch","GITHUB_REPOSITORY":"doduytan750-arch/tando",
              "GITHUB_ACTOR_ID":"42","GITHUB_RUN_ATTEMPT":"1","CONFIRM":"PUBLISH-admin","PUBLISH_ENABLED":"false"}
        with patch.dict(os.environ,base,clear=True):
            with self.assertRaisesRegex(RuntimeError,"disabled"):
                release.main()
        with patch.dict(os.environ,{**base,"CONFIRM":"PUBLISH-customer"},clear=True):
            with self.assertRaisesRegex(RuntimeError,"confirmation"):
                release.main()

    def test_each_production_mutation_rechecks_main(self):
        with tempfile.TemporaryDirectory() as directory:
            apk = pathlib.Path(directory) / "test.apk"
            apk.write_bytes(b"apk")
            cases = [
                ("PUT", "/internal/v1/admin/signing", {"payload": {"key": "test"}}),
                ("PUT", "/internal/v1/admin/releases/1/apk", {"upload": apk, "sha": "a"*64}),
                ("POST", "/internal/v1/admin/releases/1/promote", {"payload": {"versionCode": 1}}),
            ]
            with patch.dict(os.environ, {"GITHUB_SHA":"a"*40, "GH_TOKEN":"test"}), \
                    patch.object(release, "token", return_value="test"), \
                    patch.object(release, "origin", return_value="example.invalid"):
                for method, path, kwargs in cases:
                    with self.subTest(path=path), \
                            patch.object(release.subprocess, "run", return_value=SimpleNamespace(stdout="b"*40+"\n")) as gh, \
                            patch.object(release.http.client, "HTTPSConnection") as connection:
                        with self.assertRaisesRegex(RuntimeError, "main advanced"):
                            release.request(method, path, **kwargs)
                        gh.assert_called_once()
                        connection.return_value.request.assert_not_called()
                with patch.object(release.subprocess, "run", side_effect=release.subprocess.CalledProcessError(1, ["gh"])), \
                        patch.object(release.http.client, "HTTPSConnection") as connection:
                    with self.assertRaises(release.subprocess.CalledProcessError):
                        release.request("POST", cases[-1][1], **cases[-1][2])
                    connection.return_value.request.assert_not_called()

    def test_main_check_accepts_exact_sha(self):
        with patch.dict(os.environ, {"GITHUB_SHA":"a"*40, "GH_TOKEN":"test"}), \
                patch.object(release.subprocess, "run", return_value=SimpleNamespace(stdout="a"*40+"\n")) as gh:
            release.require_current_main()
            self.assertIn("repos/doduytan750-arch/tando/git/ref/heads/main", gh.call_args.args[0])
