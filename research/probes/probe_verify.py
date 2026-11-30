"""Verify the three remaining unknowns before finalising the Swift sources.

1. `params` encoding in a JSON POST body: raw base64 ("EgIQAQ==") or
   percent-encoded ("EgIQAQ%3D%3D"). The web UI sends it in a URL, which is why
   the percent form appeared in an earlier probe.
2. Whether a channel `UC...` id is reachable inside each item shape, so
   MediaItem can carry channelID instead of resolving a channel by display name.
3. Which URL parameter carries the signed-stream expiry.
"""

import json
import urllib.request
import urllib.parse as up

KEY = "AIzaSyB-63vPrdThhKuerbB2N_l7Kwwcxj6yUAc"
BASE = "https://www.youtube.com/youtubei/v1/"

WEB_CTX = {
    "client": {
        "clientName": "WEB",
        "clientVersion": "2.20250101.00.00",
        "hl": "en",
        "gl": "US",
    }
}
WEB_UA = (
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 "
    "(KHTML, like Gecko) Version/18.3 Safari/605.1.15"
)
IOS_CTX = {
    "client": {
        "clientName": "IOS",
        "clientVersion": "20.10.4",
        "deviceMake": "Apple",
        "deviceModel": "iPhone16,2",
        "osName": "iPhone",
        "osVersion": "18.3.2.22D82",
        "hl": "en",
        "gl": "US",
    }
}
IOS_UA = "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)"


def call(rpc, body, ua, client_name):
    data = json.dumps(body).encode()
    req = urllib.request.Request(
        BASE + rpc + "?key=" + KEY + "&prettyPrint=false",
        data=data,
        headers={
            "Content-Type": "application/json",
            "Accept": "application/json",
            "User-Agent": ua,
            "X-YouTube-Client-Name": client_name,
            "Accept-Language": "en-US,en;q=0.9",
        },
    )
    with urllib.request.urlopen(req, timeout=30) as resp:
        return json.loads(resp.read().decode("utf-8"))


def video_renderers(node, out):
    if isinstance(node, dict):
        if "videoRenderer" in node:
            out.append(node["videoRenderer"])
        for value in node.values():
            video_renderers(value, out)
    elif isinstance(node, list):
        for value in node:
            video_renderers(value, out)
    return out


def lockups(node, out):
    if isinstance(node, dict):
        if "lockupViewModel" in node:
            out.append(node["lockupViewModel"])
        for value in node.values():
            lockups(value, out)
    elif isinstance(node, list):
        for value in node:
            lockups(value, out)
    return out


def text_of(node):
    if not isinstance(node, dict):
        return None
    if "simpleText" in node:
        return node["simpleText"]
    if "runs" in node:
        return "".join(r.get("text", "") for r in node["runs"])
    if "content" in node:
        return node["content"]
    return None


def find_uc(node, out):
    """Depth-first harvest of any UC-prefixed browseId."""
    if isinstance(node, dict):
        for key, value in node.items():
            if key == "browseId" and isinstance(value, str) and value.startswith("UC"):
                out.append(value)
            else:
                find_uc(value, out)
    elif isinstance(node, list):
        for value in node:
            find_uc(value, out)
    return out


print("=" * 70)
print("1. Search `params` encoding")
for label, params in [
    ("raw base64", "EgIQAQ=="),
    ("percent-encoded", "EgIQAQ%3D%3D"),
    ("none", None),
]:
    body = {"context": WEB_CTX, "query": "lofi hip hop radio"}
    if params is not None:
        body["params"] = params
    try:
        resp = call("search", body, WEB_UA, "1")
        vids = video_renderers(resp, [])
        chips = []
        # count chip names to see whether a filter was applied
        print(f"  {label:18} -> videoRenderer count = {len(vids)}")
    except Exception as exc:  # noqa: BLE001
        print(f"  {label:18} -> ERROR {exc}")

print()
print("=" * 70)
print("2. Channel id reachability")
resp = call("search", {"context": WEB_CTX, "query": "boiler room dj set", "params": "EgIQAQ=="}, WEB_UA, "1")
vids = video_renderers(resp, [])
print(f"  videoRenderer items: {len(vids)}")
for v in vids[:3]:
    uc = find_uc(v, [])
    byline = text_of(v.get("longBylineText")) or text_of(v.get("ownerText"))
    print(f"    {v.get('videoId')}  byline={byline!r}  uc={uc[:2]}")

pl = call("search", {"context": WEB_CTX, "query": "lofi", "params": "EgIQAw=="}, WEB_UA, "1")
pls = lockups(pl, [])
print(f"  playlist lockups: {len(pls)}")
if pls:
    print("    sample keys:", sorted(pls[0].keys()))
    print("    contentId:", pls[0].get("contentId"))

# Playlist browse -> video lockups and whether they carry a channel id
try:
    plb = call("browse", {"context": WEB_CTX, "browseId": "VLPLFgquLnL59alCl_2TQvOiD5Vgm1hCaGSI"}, WEB_UA, "1")
    vids2 = lockups(plb, [])
    print(f"  playlist browse lockups: {len(vids2)}")
    for lv in vids2[:2]:
        meta = lv.get("metadata", {}).get("lockupMetadataViewModel", {})
        title = meta.get("title", {}).get("content")
        uc = find_uc(lv, [])
        print(f"    {lv.get('contentId')}  title={title!r}  uc={uc[:2]}")
        rows = (
            meta.get("metadata", {})
            .get("contentMetadataViewModel", {})
            .get("metadataRows", [])
        )
        for row in rows:
            for part in row.get("metadataParts", []):
                print("      part:", json.dumps(part)[:220])
except Exception as exc:  # noqa: BLE001
    print("  playlist browse ERROR", exc)

print()
print("=" * 70)
print("3. Signed URL expiry parameter")
player = call(
    "player",
    {
        "context": IOS_CTX,
        "videoId": "dQw4w9WgXcQ",
        "contentCheckOk": True,
        "racyCheckOk": True,
    },
    IOS_UA,
    "5",
)
print("  playability:", player.get("playabilityStatus", {}).get("status"))
sd = player.get("streamingData", {})
print("  streamingData keys:", sorted(sd.keys()))
hls = sd.get("hlsManifestUrl")
audio = None
for f in sd.get("adaptiveFormats", []):
    if f.get("mimeType", "").startswith("audio/mp4") and f.get("url"):
        audio = f
        break
for label, url in [("hls", hls), ("audio", audio.get("url") if audio else None)]:
    if not url:
        print(f"  {label}: NONE")
        continue
    q = up.parse_qs(up.urlparse(url).query)
    print(f"  {label}: expire={q.get('expire')} keys={sorted(q.keys())}")
