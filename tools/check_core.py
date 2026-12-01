"""Static package boundaries and metadata checks; not a Luau type checker."""
from pathlib import Path
import json
import re
import tomllib

ROOT=Path(__file__).resolve().parents[1]
package=ROOT/"packages/synmode-core"
metadata=tomllib.loads((package/"package.toml").read_text("utf-8"))
assert metadata["package"]["version"]=="0.1.0"
assert metadata["dependencies"]=={}
files=list((package/"src").rglob("*.luau"))
for path in files:
    source=path.read_text("utf-8-sig")
    assert source.startswith("--!strict"),f"Missing strict directive: {path}"
    assert not re.search(r"Junkyard|Abyss|framework-demo|games[/\\]",source,re.I),f"Game coupling: {path}"
    if "shared" in path.relative_to(package).parts:
        assert not re.search(r"ServerScriptService|ServerStorage|SYNMODECoreClient|LocalPlayer",source),f"Shared realm leak: {path}"
    if "client" in path.relative_to(package).parts:
        assert "ServerScriptService" not in source and "DataStoreService" not in source,f"Client realm leak: {path}"
    assert not re.search(r"require\s*\(\s*\d",source),f"External asset require: {path}"
for project in [ROOT/"core-tests.project.json",ROOT/"games/framework-demo/default.project.json",package/"default.project.json"]:
    json.loads(project.read_text("utf-8"))
tools=tomllib.loads((ROOT/"rokit.toml").read_text("utf-8"))
assert tools["tools"]["rojo"]=="rojo-rbx/rojo@7.6.1"
print(f"PASS: {len(files)} strict modules; realm/game boundaries; version 0.1.0; zero dependencies; project JSON; pinned installed Rojo")
