"""End to end on the real server with two new anonymous accounts (유리병 입양 두 계정 검증):
send -> swap -> open -> the new family photographs -> the first family gets the word for its letter.

  python3 supabase/tests/live_adoption_flow.py signup        # makes two accounts, prints their ids
  (mark both as operators in the SQL Editor so the one-minute delivery works, see docs/development.md)
  python3 supabase/tests/live_adoption_flow.py run A B       # A and B are the access tokens printed by signup

Each step prints OK or FAIL. Delete the two accounts afterwards.
"""
import json, sys, time, urllib.error, urllib.request

URL = "https://ofwexbasbwumfvswkixb.supabase.co"
KEY = "sb_publishable_Jmnq2XZohnNY0VnR0X8geQ_LAYusEtr"   # the public key the app ships with


def req(path, body=None, token=None):
    headers = {"apikey": KEY, "Content-Type": "application/json", "Accept": "application/json"}
    if token:
        headers["Authorization"] = "Bearer " + token
    data = json.dumps(body).encode() if body is not None else None
    request = urllib.request.Request(URL + path, data=data, headers=headers, method="POST" if data else "GET")
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            return response.status, json.loads(response.read() or b"null")
    except urllib.error.HTTPError as error:
        return error.code, error.read().decode(errors="replace")[:300]


def check(name, ok, detail=""):
    print(("OK   " if ok else "FAIL ") + name + (f"  ({detail})" if detail and not ok else ""))
    return ok


def signup():
    for who in ("A", "B"):
        code, out = req("/auth/v1/signup", {"data": {}})
        if code != 200:
            print("signup failed", code, out)
            return
        print(who, out["user"]["id"], out["access_token"])


def run(a, b):
    code, sent = req("/rest/v1/rpc/send_bottle", {"p_parent_a": "mello", "p_parent_b": "mello", "p_origin": "서울 마포구",
                                                  "p_wants_news": True, "p_fast": True}, a)
    check("A가 멜로를 소식 받기로 띄움", code == 200, sent)
    code, rows = req("/rest/v1/rpc/my_bottles?select=id,direction,arrives_at", token=a)
    check("A의 병은 바다에서 짝을 기다림", code == 200 and rows and rows[0]["arrives_at"] is None, rows)
    code, _ = req("/rest/v1/rpc/send_bottle", {"p_parent_a": "luna", "p_parent_b": "luna", "p_origin": "부산 해운대구",
                                              "p_wants_news": False, "p_fast": True}, b)
    check("B가 루나를 띄움", code == 200)
    code, rows_b = req("/rest/v1/rpc/my_bottles?select=id,direction,parent_a,arrives_at,opened", token=b)
    incoming = [r for r in rows_b if r["direction"] == "incoming"] if code == 200 else []
    check("서로 바뀜: B에게 A의 멜로가 감", len(incoming) == 1 and incoming[0]["parent_a"] == "mello", rows_b)
    code, rows_a = req("/rest/v1/rpc/my_bottles?select=id,direction,parent_a,arrives_at", token=a)
    check("서로 바뀜: A에게 B의 루나가 옴", code == 200 and any(r["direction"] == "incoming" and r["parent_a"] == "luna" for r in rows_a), rows_a)
    if not incoming:
        return
    code, early = req("/rest/v1/rpc/open_bottle", {"p_id": incoming[0]["id"]}, b)
    check("도착 전에는 못 엶", code == 200 and early is False, early)
    print("…1분 배송을 기다려요")
    time.sleep(65)
    code, opened = req("/rest/v1/rpc/open_bottle", {"p_id": incoming[0]["id"]}, b)
    check("B가 도착한 병을 엶", code == 200 and opened is True, opened)
    code, kept = req("/rest/v1/rpc/share_moment", {"p_subjects": ["flower", "sky", "nonsense"]}, b)
    check("B가 꽃·하늘을 찍음 (정해진 단어만 남음)", code == 200 and kept == 2, kept)
    mine = [r["id"] for r in rows_a if r["direction"] == "outgoing"]
    code, moments = req("/rest/v1/bottle_moments?select=bottle_id,subject", token=a)
    words = sorted(m["subject"] for m in moments if m["bottle_id"] in mine) if code == 200 else []
    check("A가 보낸 멜로의 소식 단어를 받음", words == ["flower", "sky"], moments)
    code, other = req("/rest/v1/bottle_moments?select=bottle_id", token=b)
    check("B는 A의 소식 단어를 못 봄", code == 200 and not [m for m in other if m["bottle_id"] in mine], other)


if __name__ == "__main__":
    if sys.argv[1:2] == ["signup"]:
        signup()
    elif sys.argv[1:2] == ["run"] and len(sys.argv) == 4:
        run(sys.argv[2], sys.argv[3])
    else:
        print(__doc__)
