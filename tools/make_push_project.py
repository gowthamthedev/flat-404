"""Write build/push.project.json: a Rojo project that holds ONLY the scripts that differ
from the Studio snapshot (git branch studio-snapshot), so `rojo serve build/push.project.json`
updates just those scripts in Studio and leaves everything else (map, assets, other scripts) alone.
Usage: python3 tools/make_push_project.py [base-branch]"""
import json, os, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
base = sys.argv[1] if len(sys.argv) > 1 else "studio-snapshot"
out = subprocess.run(["git", "diff", "--name-status", base, "--", "src"], cwd=ROOT,
                     capture_output=True, text=True, check=True).stdout
files = []
for line in out.splitlines():
    status, path = line.split("\t")[0], line.split("\t")[-1]
    if status.startswith("D") or "/._" in path or not path.endswith(".luau"):
        continue
    files.append(path)
files += [p for p in subprocess.run(["git", "ls-files", "--others", "--exclude-standard", "src"], cwd=ROOT,
          capture_output=True, text=True).stdout.splitlines() if p.endswith(".luau") and "/._" not in p]

tree = {"$className": "DataModel", "$ignoreUnknownInstances": True}
for path in sorted(set(files)):
    parts = path.split("/")[1:]  # drop "src"
    node = tree
    for i, name in enumerate(parts[:-1]):
        if name not in node:
            node[name] = {"$ignoreUnknownInstances": True}
            if i >= 1:  # below a service: a Folder (or StarterPlayerScripts, a service-like child)
                node[name]["$className"] = "StarterPlayerScripts" if name == "StarterPlayerScripts" else "Folder"
        node = node[name]
    leaf = parts[-1]
    for ext in (".server.luau", ".client.luau", ".luau"):
        if leaf.endswith(ext):
            leaf = leaf[: -len(ext)]
            break
    node[leaf] = {"$path": os.path.join("..", path)}
    print("push:", path)

os.makedirs(os.path.join(ROOT, "build"), exist_ok=True)
with open(os.path.join(ROOT, "build", "push.project.json"), "w") as f:
    json.dump({"name": "Flat404-push", "servePort": 34872, "tree": tree}, f, indent=2)
print("wrote build/push.project.json")
