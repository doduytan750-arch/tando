import unittest
from scope import classify, outputs, KEYS

class ScopeTests(unittest.TestCase):
    def test_web_only(self):
        for path in ("apps/mobile/web/index.html", "infra/customer-web/proxy.mjs", ".github/workflows/customer-web-production.yml"):
            selected = classify([path])
            self.assertIn("web", selected)
            self.assertFalse(selected & {"backend", "admin", "customer", "release_infra"})

    def test_policy_only(self):
        self.assertEqual(classify(["infra/compute/gate.py", ".github/workflows/ci.yml", ".github/workflows/apk-release.yml", "apps/mobile/scripts/check_release_approval.py"]), {"policy"})

    def test_independent_flavors(self):
        self.assertEqual(classify(["apps/mobile/lib/main_admin.dart"]), {"flutter", "admin"})
        self.assertEqual(classify(["apps/mobile/lib/main_customer.dart"]), {"flutter", "customer", "web"})
        self.assertEqual(classify(["apps/mobile/android_play_source/app/src/main/AndroidManifest.xml"]), {"customer"})
        self.assertEqual(classify(["apps/mobile/android_source/app/src/admin/res/x.png"]), {"admin"})
        self.assertEqual(outputs({"admin"})["matrix"], '{"include":[{"flavor":"admin","target":"lib/main_admin.dart","package":"vn.tando.sales"}]}')
        self.assertEqual(outputs({"web"})["android"], "false")

    def test_shared_android_bootstrap(self):
        selected = classify(["apps/mobile/scripts/bootstrap_android.sh"])
        self.assertEqual(selected, {"admin", "customer", "release_infra"})
        self.assertEqual(outputs(selected)["android"], "true")
        self.assertEqual(classify(["apps/mobile/scripts/test_release_approval.py"]), {"policy"})

    def test_shared_and_unknown_fail_safe(self):
        self.assertEqual(classify(["apps/mobile/lib/core/app.dart"]), {"flutter", "web", "admin", "customer"})
        self.assertEqual(classify(["backend/src/server.ts"]), {"backend"})
        self.assertEqual(classify(["unclassified/new-input"]), set(KEYS))
        self.assertEqual(classify(["docs/release.md"]), set())
        self.assertEqual(classify(["infra/compute/runtime.mjs", "apps/mobile/web/index.html"]), {"backend", "web", "policy"})
