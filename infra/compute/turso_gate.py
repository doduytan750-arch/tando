#!/usr/bin/env python3
"""First-schema operation, separately authorized by the repository owner."""
import json
import os
import sys

import gate

OWNER = "doduytan750-arch"
OWNER_ID = "362975011"

def authorize(env, event):
    gate.require(env.get("GITHUB_ACTOR") == OWNER and env.get("GITHUB_ACTOR_ID") == OWNER_ID,
                 "only the repository owner may authorize Turso maintenance")
    sha = env.get("GITHUB_SHA", "")
    body = (event.get("comment") or {}).get("body")
    if body == "/turso inspect " + sha:
        mode = "inspect"
        args = gate.event_authorization(env, event, command="/turso inspect", require_sha=True)
    elif body == "/turso initialize-empty " + sha:
        mode = "initialize-empty"
        args = gate.event_authorization(env, event, command="/turso initialize-empty", require_sha=True)
    elif body == "/turso initialize " + sha + " backup-confirmed":
        mode = "initialize"
        args = gate.event_authorization(env, event, command="/turso initialize",
                                        require_sha=True, suffix=" backup-confirmed")
    elif body == "/turso migrate-catalog " + sha + " backup-confirmed":
        mode = "migrate-catalog"
        args = gate.event_authorization(env, event, command="/turso migrate-catalog",
                                        require_sha=True, suffix=" backup-confirmed")
    elif body == "/turso migrate-ordering " + sha + " backup-confirmed":
        mode = "migrate-ordering"
        args = gate.event_authorization(env, event, command="/turso migrate-ordering",
                                        require_sha=True, suffix=" backup-confirmed")
    elif body == "/turso migrate-ordering " + sha + " no-backup-accepted":
        # Explicit owner waiver applies only to the pinned LOT 05 additive migration.
        # All owner, exact-main, CI, Codex, schema and transaction checks remain mandatory.
        mode = "migrate-ordering"
        args = gate.event_authorization(env, event, command="/turso migrate-ordering",
                                        require_sha=True, suffix=" no-backup-accepted")
    else:
        raise RuntimeError("exact Turso command and current main SHA required")
    return mode, args

if __name__ == "__main__":
    try:
        with open(os.environ["GITHUB_EVENT_PATH"], encoding="utf-8") as f:
            event = json.load(f)
        mode, args = authorize(os.environ, event)
        gate.verify_release(*args)
        with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as f:
            f.write("mode=" + mode + "\n")
        if mode == "migrate-ordering" and event["comment"]["body"].endswith(" no-backup-accepted"):
            print("Owner explicitly accepted migration without a new backup; no backup claimed.")
        print("Owner, exact main CI and Codex verified for Turso " + mode)
    except Exception as exc:
        print("Turso maintenance blocked:", str(exc) if type(exc) is RuntimeError else type(exc).__name__)
        sys.exit(1)
