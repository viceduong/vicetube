import json, urllib.request, urllib.parse as up, sys
import os, sys; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from innertube_probe import post, IOS_CTX

# ---- 1. does the direct URL actually serve bytes? ----
st, d = post("player", {"context": IOS_CTX, "videoId": "dQw4w9WgXcQ",
                        "contentCheckOk": True, "racyCheckOk": True})
sd = d["streamingData"]
print("expiresInSeconds:", sd.get("expiresInSeconds"))
m4a = [f for f in sd["adaptiveFormats"] if f.get("mimeType","").startswith("audio/mp4")]
print("audio/mp4 itags:", [f["itag"] for f in m4a])
best = max(m4a, key=lambda f: f.get("bitrate",0))
print("chosen itag", best["itag"], best["mimeType"], best["bitrate"])

req = urllib.request.Request(best["url"], headers={
    "Range": "bytes=0-1023",
    "User-Agent": IOS_CTX["client"]["userAgent"],
})
with urllib.request.urlopen(req, timeout=30) as r:
    blob = r.read()
    print("HTTP", r.status, "| bytes:", len(blob),
          "| content-type:", r.headers.get("Content-Type"),
          "| content-range:", r.headers.get("Content-Range"))
    print("ftyp box present:", b"ftyp" in blob[:64])
    print("mime from header:", blob[4:12])

# ---- 2. search ----
st, d = post("search", {"context": IOS_CTX, "query": "lofi hip hop"})
print("\n=== search -> keys:", sorted(d.keys()))
secs = (d.get("contents", {}).get("sectionListRenderer", {})
         .get("contents", []))
print("sectionListRenderer items:", len(secs))
def walk(node, out):
    if isinstance(node, dict):
        if "videoRenderer" in node:
            v = node["videoRenderer"]
            out.append(("video", v.get("videoId"),
                        v.get("title",{}).get("runs",[{}])[0].get("text"),
                        v.get("ownerText",{}).get("runs",[{}])[0].get("text")))
        if "channelRenderer" in node:
            c = node["channelRenderer"]
            out.append(("channel", c.get("channelId"), c.get("title",{}).get("simpleText"), None))
        if "playlistRenderer" in node:
            p = node["playlistRenderer"]
            out.append(("playlist", p.get("playlistId"), p.get("title",{}).get("simpleText"), None))
        for v2 in node.values(): walk(v2, out)
    elif isinstance(node, list):
        for v2 in node: walk(v2, out)
hits = []
walk(d, hits)
print("results:", len(hits))
for h in hits[:8]: print("  ", h)

# ---- 3. continuation token shape (paging) ----
cont = []
def find_cont(node):
    if isinstance(node, dict):
        if "continuationCommand" in node: cont.append(node["continuationCommand"].get("token"))
        for v in node.values(): find_cont(v)
    elif isinstance(node, list):
        for v in node: find_cont(v)
find_cont(d)
print("continuation tokens found:", len(cont), "| first len:", len(cont[0]) if cont else 0)
