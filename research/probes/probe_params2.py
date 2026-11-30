import json, urllib.request, re
KEY = "AIzaSyB-63vPrdThhKuerbB2N_l7Kwwcxj6yUAc"
CTX = {"client": {"clientName": "WEB", "clientVersion": "2.20250101.00.00", "hl": "en", "gl": "US"}}
def rpc(name, body):
    url = f"https://www.youtube.com/youtubei/v1/{name}?key={KEY}&prettyPrint=false"
    req = urllib.request.Request(url, data=json.dumps(body).encode(),
        headers={"Content-Type": "application/json", "X-YouTube-Client-Name": "1",
                 "X-YouTube-Client-Version": "2.20250101.00.00", "User-Agent": "Mozilla/5.0"})
    return json.load(urllib.request.urlopen(req, timeout=30))
def summary(r):
    s = json.dumps(r)
    return {k: s.count(f'"{k}"') for k in ["videoRenderer","channelRenderer","playlistRenderer","lockupViewModel"]}
cases = {
 "none":      {},
 "videos ==": {"params": "EgIQAQ=="},
 "videos pct":{"params": "EgIQAQ%3D%3D"},
 "chan ==":   {"params": "EgIQAg=="},
 "chan pct":  {"params": "EgIQAg%3D%3D"},
}
for label, extra in cases.items():
    body = {"context": CTX, "query": "boiler room dj set"}; body.update(extra)
    try:
        print(f"{label:12}", summary(rpc("search", body)))
    except Exception as e:
        print(f"{label:12} ERROR {e}")
