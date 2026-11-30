import copy
import unittest
from check_release_approval import protection, verify_approval, OWNER_ID

ENV = {"id":123,"name":"apk-production",
       "protection_rules":[{"type":"required_reviewers","prevent_self_review":True,
                            "reviewers":[{"type":"User","reviewer":{"id":42}}]}],
       "deployment_branch_policy":{"custom_branch_policies":True,"protected_branches":False}}
POLICIES = {"total_count":1,"branch_policies":[{"id":456,"node_id":"policy-node","name":"main"}]}

class ApprovalTests(unittest.TestCase):
    def test_protected_main(self):
        self.assertEqual(protection(ENV, POLICIES),(123,{42}))
        explicit = copy.deepcopy(POLICIES)
        explicit["branch_policies"][0]["type"] = "branch"
        self.assertEqual(protection(ENV, explicit),(123,{42}))

    def test_missing_reviewers_self_review_wrong_branch(self):
        for change in ("missing", "self", "owner_only", "all_branches", "tag", "other", "wildcard", "bad_shape"):
            env, policies = copy.deepcopy(ENV), copy.deepcopy(POLICIES)
            if change == "missing":
                env["protection_rules"]=[]
            elif change == "self":
                env["protection_rules"][0]["prevent_self_review"]=False
            elif change == "owner_only":
                env["protection_rules"][0]["reviewers"][0]["reviewer"]["id"]=OWNER_ID
            elif change == "all_branches":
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

    def test_review_history(self):
        good={"state":"approved","user":{"id":42},
              "environments":[{"id":123,"name":"apk-production"}]}
        verify_approval([good],123,{42})
        for history in ([],[{**good,"user":{"id":OWNER_ID}}],
                        [{**good,"user":{"id":99}}],
                        [{**good,"environments":[{"id":999,"name":"apk-production"}]}],
                        [good,{**good,"state":"rejected"}]):
            with self.subTest(history=history), self.assertRaises(RuntimeError):
                verify_approval(history,123,{42})
