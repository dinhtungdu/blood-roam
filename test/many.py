"""Makes a Roam with many chats, to see how fast something is: many.py URL TOKEN DATA_FOLDER CHATS MESSAGES.

Each chat has its own words, some words are common, and a part is Vietnamese. The word "needle" and a number is once in each chat.
"""
import json, random, sys, urllib.request

url, token, data, chats, messages = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4]), int(sys.argv[5])
random.seed(1)
COMMON = "the a to of and is in that report invoice file it for on with this error build test we should have been from".split()
VIET = "tiếng việt bán bạn hàng cần cân khách đường nhà được không những người một các của và cho với là trong có này đã".split()
letters = "bcdfghklmnprstvw"
RARE = ["".join(random.choice(letters) + random.choice("aeiou") for _ in range(random.randint(2, 4))) for _ in range(20000)]


def words(n, viet):
    return " ".join(random.choice(VIET if viet else COMMON) if random.random() < 0.6 else RARE[int(random.random() ** 2 * len(RARE))] for _ in range(n))


for chat in range(chats):
    ask = urllib.request.Request(f"{url}/api/sessions", json.dumps({"cwd": data}).encode(), {"X-Roam": "1", "Cookie": f"roam={token}", "Content-Type": "application/json"})
    id = json.load(urllib.request.urlopen(ask))["id"]
    at = 1_700_000_000_000 + chat * 50_000_000
    lines = []
    for n in range(messages):
        text = words(20 if n % 2 == 0 else 80, chat % 4 == 0) + (f" needle{chat}" if n == messages // 2 else "")
        at += 30_000
        if n % 2 == 0:
            lines.append({"kind": "user", "text": text, "by": {"kind": "person", "id": "1", "name": "Kim"}, "at": at})
        else:
            # A reply is in its pieces first, as in a real log.
            lines += [{"kind": "delta", "text": text[i : i + 40]} for i in range(0, len(text), 40)]
            lines.append({"kind": "assistant", "blocks": [{"kind": "text", "text": text}], "seen": len(lines), "usage": {"input": 1000, "output": 200, "cost": 0.001}, "at": at})
            lines.append({"kind": "done", "at": at})
    with open(f"{data}/sessions/{id}/1/log.jsonl", "a") as log:
        log.write("".join(json.dumps(line, ensure_ascii=False, separators=(",", ":")) + "\n" for line in lines))
