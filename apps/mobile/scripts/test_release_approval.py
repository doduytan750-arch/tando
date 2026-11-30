import copy
import unittest
from check_release_approval import protection, verify_actor

ENV = {"id":123,"name":"apk-production",
       "protection_rules":[],
       "deployment_branch_policy":{"custom_branch_policies":True,"protected_branches":False}}
POLICIES = {"total_count":1,"branch_policies":[{"id":456,"node_id":"policy-node","name":"main"}]}

class ApprovalTests(unittest.TestCase):
    def test_main_without_required_reviewers(self):
        self.assertEqual(protection(ENV, POLICIES),123)
        explicit = copy.deepcopy(POLICIES)
        explicit["branch_policies"][0]["type"] = "branch"
        self.assertEqual(protection(ENV, explicit),123)

    def test_wrong_branch_policy(self):
        for change in ("all_branches", "tag", "other", "wildcard", "bad_shape"):
            env, policies = copy.deepcopy(ENV), copy.deepcopy(POLICIES)
            if change == "all_branches":
                env["deployment_branch_policy"]=None
            elif change == "tag":
                policies["branch_policies"][0]["type"]="tag"
            elif change == "wildcard":
                policies["branch_policies"][0]["name"]="*"
            elif change == "bad_shape":
                del policies["branch_policies"][0]["id"]
            elif change == "other":
                policies["total_count"]=2
                policies["branch_policies"].append({"name":"feature/*","type":"branch"})
            with self.subTest(change=change), self.assertRaises(RuntimeError):
                protection(env,policies)

    def test_writer_and_admin_only(self):
        for permission in ("write", "admin"):
            verify_actor("42", {"permission":permission,"user":{"id":42,"type":"User"}})
        for permission in ("read", "none", "triage", None):
            with self.assertRaises(RuntimeError):
                verify_actor("42", {"permission":permission,"user":{"id":42,"type":"User"}})
        for user in ({"id":43,"type":"User"},{"id":42,"type":"Bot"},{},None):
            with self.assertRaises(RuntimeError):
                verify_actor("42", {"permission":"write","user":user})
        with self.assertRaises(RuntimeError):
            verify_actor("", {"permission":"admin","user":{"id":42,"type":"User"}})
