import os
import pathlib
import tempfile
import unittest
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
              "GITHUB_ACTOR_ID":"362975011","CONFIRM":"PUBLISH-admin","PUBLISH_ENABLED":"false"}
        with patch.dict(os.environ,base,clear=True):
            with self.assertRaisesRegex(RuntimeError,"disabled"):
                release.main()
        with patch.dict(os.environ,{**base,"CONFIRM":"PUBLISH-customer"},clear=True):
            with self.assertRaisesRegex(RuntimeError,"confirmation"):
                release.main()
