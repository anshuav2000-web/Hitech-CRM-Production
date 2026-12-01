import urllib.request
import json

data = json.dumps({"email": "admin@hitechaudio.in", "password": "Admin@123"}).encode("utf-8")
req = urllib.request.Request("http://localhost:8000/api/auth/login", data=data, headers={"Content-Type": "application/json"}, method="POST")
with urllib.request.urlopen(req) as resp:
    res = json.loads(resp.read().decode())
    token = res["token"]

headers = {"Authorization": f"Bearer {token}"}

for ep in ["/api/dashboard/summary", "/api/dashboard/stats", "/api/brands", "/api/categories", "/api/leads"]:
    try:
        req = urllib.request.Request(f"http://localhost:8000{ep}", headers=headers)
        with urllib.request.urlopen(req) as resp:
            print(ep, resp.status, "SUCCESS")
    except Exception as e:
        print(ep, "ERROR:", e)
