import copy
import json
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPTS = os.path.join(ROOT, "scripts")
sys.path.insert(0, SCRIPTS)
LEASE = os.path.join(ROOT, "Sample_Leases", "fictional_lease.txt")
GOLD = os.path.join(ROOT, "Sample_Leases", "gold_output.json")


def gold():
    with open(GOLD, encoding="utf-8") as f:
        return copy.deepcopy(json.load(f))


def lease_text():
    with open(LEASE, encoding="utf-8") as f:
        return f.read()


def run(args, cwd=ROOT, env=None, input_text=None):
    e = dict(os.environ)
    e.update(env or {})
    return subprocess.run(args, cwd=cwd, env=e, input=input_text, capture_output=True, text=True)


def py(script, *args, **kw):
    return run([sys.executable, os.path.join(SCRIPTS, script), *args], **kw)
