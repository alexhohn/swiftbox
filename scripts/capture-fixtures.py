#!/usr/bin/env python3
"""Capture API responses from your own Homebox server as test fixtures.

Usage:  python3 scripts/capture-fixtures.py http://homebox.local:7745 [out_dir]

Credentials are asked interactively and never written to disk. Tokens, user
name and e-mail are redacted; review item names/notes before committing.
"""
import getpass, json, re, sys, urllib.request, urllib.error
from pathlib import Path

base = sys.argv[1].rstrip("/") + "/api"
out = Path(sys.argv[2] if len(sys.argv) > 2 else "captured-fixtures")
out.mkdir(parents=True, exist_ok=True)

def call(method, path, body=None, token=None):
    req = urllib.request.Request(base + path, method=method,
                                 data=json.dumps(body).encode() if body else None)
    req.add_header("Content-Type", "application/json")
    if token:
        req.add_header("Authorization", token)
    with urllib.request.urlopen(req) as r:
        ctype = r.headers.get("Content-Type", "")
        data = r.read()
        if "json" not in ctype:
            sys.exit(f"{path}: not JSON ({ctype}) - a proxy/auth page is probably in front of Homebox (e.g. Umbrel app proxy)")
        return json.loads(data)

status = call("GET", "/v1/status")
print("Server version:", status.get("build", {}).get("version"))
user = input("Username (email): ")
token = call("POST", "/v1/users/login",
             {"username": user, "password": getpass.getpass(), "stayLoggedIn": True})["token"]

secrets = {token, token.removeprefix("Bearer ")}
me = call("GET", "/v1/users/self", token=token)["item"]
replacements = {me["email"]: "demo@example.com", me["name"]: "Demo User"}

def scrub(obj):
    text = json.dumps(obj, indent=2, ensure_ascii=False)
    for s in secrets:
        text = text.replace(s, "REDACTED")
    for k, v in replacements.items():
        if k:
            text = text.replace(k, v)
    return re.sub(r'"attachmentToken": "[^"]+"', '"attachmentToken": "REDACTED"', text) + "\n"

page = call("GET", "/v1/entities?pageSize=5", token=token)
captures = {
    "status": status,
    "users-self": {"item": me},
    "entity-types": call("GET", "/v1/entity-types", token=token),
    "tags": call("GET", "/v1/tags", token=token),
    "entities-page": page,
    "entities-tree": call("GET", "/v1/entities/tree", token=token),
}
if page["items"]:
    captures["entity-item"] = call("GET", f"/v1/entities/{page['items'][0]['id']}", token=token)
for name, obj in captures.items():
    (out / f"{name}.json").write_text(scrub(obj))
    print("wrote", out / f"{name}.json")
