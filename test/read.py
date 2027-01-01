"""Reads what the stand-in got."""
import json
import sys

rows = [json.loads(line) for line in open("sent.jsonl") if "test-key" in line]
goals = [row["goal"] for row in rows]
cafe = [goal for goal in goals if "K\u00f6ln" in goal]
checks = {
    "what LaTeX needs is not in the question": len(cafe) == 3 and all("& bar in K\u00f6ln, 50% off?\n\nAnswer with one JSON object" in goal for goal in cafe),
    "the columns are": any("2 values in the order of these columns: River; Length in km." in goal for goal in goals),
    "every question has a number of its own": len({row["idempotencyKey"] for row in rows}) == len(rows),
    "who asks": all(row["agent"] == "automatio-latex/1.0.0" for row in rows),
}
for name, good in checks.items():
    print("ok   " if good else "FAIL ", name)
sys.exit(not all(checks.values()))
