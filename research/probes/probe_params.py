import json, urllib.request, urllib.parse as up

KEY = "AIzaSyB-63vPrdThhKuerbB2N_l7Kwwcxj6yUAc"
CTX = {"client": {"clientName": "WEB", "clientVersion": "2.20250101.00.00", "hl": "en", "gl": "US"}}

def rpc(name, body):
    url = f"https://www.youtube.com/youtubei/v1/{name}?key={KEY}&prettyPrint=false"
    req = urllib.request.Request(url, data=json.dumps(body).encode(),
        headers={"Content-Type": "application/json", "X-YouTube-Client-Name": "1",
                 "X-YouTube-Client-Version": "2.20250101.00.00",
                 "User-Agent": "Mozilla/5.0"})
    return json.load(urllib.request.urlopen(req, timeout=30))

for label, params in [("raw==", "EgIQAQ=="), ("pct", "EgIQAQ%3D%3D")]:
    try:
        r = rpc("search", {"context": CTX, "query": "lofi hip hop radio", "params": params})
        n = json.dumps(r).count('"videoRenderer"')
        print(f"{label:8} videoRenderer count = {n}")
    except Exception as e:
        print(f"{label:8} ERROR {e}")

# also: does streamingData carry expireAtMillis?
ios = {"client": {"clientName": "IOS", "clientVersion": "20.10.4", "deviceMake": "Apple",
                  "deviceModel": "iPhone16,2", "osName": "iPhone", "osVersion": "18.3.2.22D82",
                  "hl": "en", "gl": "US"}}
url = f"https://www.youtube.com/youtubei/v1/player?key={KEY}&prettyPrint=false"
req = urllib.request.Request(url, data=json.dumps({"context": ios, "videoId": "dQw4w9WgXcQ",
    "contentCheckOk": True, "racyCheckOk": True}).encode(),
    headers={"Content-Type": "application/json", "X-YouTube-Client-Name": "5",
             "X-YouTube-Client-Version": "20.10.4", "User-Agent": "com.google.ios.youtube/20.10.4"})
p = json.load(urllib.request.urlopen(req, timeout=30))
sd = p.get("streamingData", {})
print("streamingData keys:", sorted(sd.keys()))
print("expireAtMillis:", sd.get("expireAtMillis"))
audio = [f for f in sd.get("adaptiveFormats", []) if f.get("mimeType","").startswith("audio/mp4")]
if audio:
    q = up.parse_qs(up.urlparse(audio[0]["url"]).query)
    print("audio itag", audio[0].get("itag"), "expire =", q.get("expire"))
