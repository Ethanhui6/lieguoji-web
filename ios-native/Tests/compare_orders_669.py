"""Compare full 365-day traces produced by ArmyRetarget658Probe with identical seeds."""
import argparse
import json
from pathlib import Path


def rows(path):
    with path.open(encoding="utf-8-sig") as fp:
        for line in fp:
            frame = json.loads(line)
            if "d" in frame:
                yield frame


def guard_changes(frame, last):
    count = 0
    for e in frame["orders"]:
        a = last.get(e["id"])
        if (a and a["decision"] == "guarding" and a["tr"] == "moving" and a["status"] == "idle"
                and a["sup"] > 0 and e["src"] == "auto" and e["kind"] == "move"
                and e["from"] and e["to"] and e["from"] != e["to"] and "分兵把守边境" in e["why"]):
            count += 1
    return count


def compare(before, after, only_notes=False):
    old, new = iter(rows(before)), iter(rows(after))
    first = None
    guard_a = guard_b = 0
    prev_a, prev_b = {}, {}
    changed = 0
    report = []
    days = []
    for a, b in zip(old, new, strict=True):
        assert a["d"] == b["d"]
        day = a["d"]
        days.append(day)
        guard_a += guard_changes(a, prev_a)
        guard_b += guard_changes(b, prev_b)
        prev_a = {x["id"]: x for x in a["army"]}
        prev_b = {x["id"]: x for x in b["army"]}
        if a["orders"] != b["orders"] and first is None:
            first = day
        if only_notes:
            for left, right in zip(a["army"], b["army"], strict=True):
                l, r = left["routeNote"], right["routeNote"]
                if l == r:
                    continue
                assert r.startswith("回撤受阻 · ") and not l
                assert right["decision"] == "no-route" and right["tr"] in ("arrived", "halted")
                assert right["status"] == "retreating" and right["dest"] < 0 and right["tgt"] < 0
                assert not right["manual"]
                left["routeNote"] = r
                changed += 1
            assert a == b, f"Unexpected simulation change on day {day}"
        for army in b["army"]:
            if army["id"] == "force-291" and 147 <= day <= 225:
                report.append((day, army["sup"], army["enc"], army["strength"], army.get("routeNote", "").startswith("回撤受阻 · ")))
    assert days == list(range(days[0], 366)) and days[0] in (0, 1)
    print(f"{after.parent.name} {after.name} through D{days[-1]}, first different order {first}, notes {changed}")
    print(f"Guard changes {guard_a} -> {guard_b}")
    if only_notes:
        blocked = [d for d, _, _, _, issue in report if issue]
        starving = [d for d, supply, _, _, _ in report if supply == 0]
        surrounded = [d for d, _, enc, _, _ in report if enc]
        falling = [row[0] for prev, row in zip(report, report[1:]) if row[3] < prev[3]]
        assert blocked == list(range(151, 226)), blocked
        assert starving == list(range(188, 226)), starving
        assert surrounded == list(range(212, 226)), surrounded
        assert falling[0] == 215, falling
        print("PASS Warsaw: route D151, empty D188, encircled D212, first loss D215, all other observed fields identical")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("before", type=Path)
    parser.add_argument("after", type=Path)
    parser.add_argument("--warsaw-notes-only", action="store_true")
    args = parser.parse_args()
    compare(args.before, args.after, args.warsaw_notes_only)
