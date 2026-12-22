"""Write Dungeons.lua from EverlookDB's zones.json: which boss belongs to which wing, the wings of each dungeon, and
where the entrances are.

    python tools/make_dungeons.py [zones.json]
"""
import json
import sys
from pathlib import Path

SRC = Path(sys.argv[1] if len(sys.argv) > 1 else r"D:\Dev\Quarry\web\data\zones.json")
OUT = Path(__file__).resolve().parents[1] / "Dungeons.lua"


def short(name: str) -> str | None:
    """The wing's own name: 'Dire Maul (East)', 'Scarlet Monastery - Library' and 'Lower Blackrock Spire'."""
    if name.endswith(")") and "(" in name:
        return name[name.rindex("(") + 1:-1]
    if " - " in name:
        return name.split(" - ", 1)[1]
    if name.endswith("Blackrock Spire") and name != "Blackrock Spire":
        return name.removesuffix(" Blackrock Spire")
    return None


maps: dict[int, dict] = {}
for i in json.loads(SRC.read_text(encoding="utf-8"))["instances"]:
    m = maps.setdefault(i["map"], {"names": [], "wings": [], "boss": {}, "at": None})
    m["names"].append(i["name"])
    if i.get("entrance") and not m["at"]:
        m["at"] = i["entrance"]
    wing = short(i["name"])
    if wing and wing not in m["wings"]:
        m["wings"].append(wing)
    for b in i.get("bosses", []):
        w = short(b["wing"]) if b.get("wing") else None
        for enc in b.get("enc") or []:
            if w:
                m["boss"][enc] = w

q = json.dumps
lines = [
    "-- Made by tools/make_dungeons.py from EverlookDB's data. By instance map ID:",
    "--   at     the entrance outside: continent, x, y (yards)",
    "--   wings  the wings that share this one map ID (one copy holds them all; whether the hourly limit does isn't known)",
    "--   boss   encounter ID -> its wing, for bosses found in one wing only",
    "local _, ns = ...",
    "ns.Dungeons = {",
]
for mid, m in sorted(maps.items()):
    if not (m["at"] or m["wings"]):
        continue
    parts = []
    if m["at"]:
        parts.append("at = { %d, %.0f, %.0f }" % tuple(m["at"]))
    if len(m["wings"]) > 1:
        parts.append("wings = { %s }" % ", ".join(q(w) for w in m["wings"]))
        if m["boss"]:
            parts.append("boss = { %s }" % ", ".join(f"[{e}] = {q(w)}" for e, w in sorted(m["boss"].items())))
    if parts:
        lines.append(f"\t[{mid}] = {{ {', '.join(parts)} }}, -- {m['names'][0]}")
lines.append("}")
OUT.write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
print(OUT, len(maps), "maps")
