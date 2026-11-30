"""Live probe of the InnerTube API to validate the request/response contract
that the Swift client will implement. Prints facts, not guesses."""
import json, urllib.request, urllib.error, sys

KEY = "AIzaSyB-63vPrdThhKuerbB2N_l7Kwwcxj6yUAc"  # public web innertube key
BASE = "https://www.youtube.com/youtubei/v1"

IOS_CTX = {
    "client": {
        "clientName": "IOS",
        "clientVersion": "20.10.4",
        "deviceMake": "Apple",
        "deviceModel": "iPhone16,2",
        "osName": "iPhone",
        "osVersion": "18.3.2.22D82",
        "hl": "en", "gl": "US",
        "userAgent": "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)",
    }
}

def post(endpoint, body):
    req = urllib.request.Request(
        f"{BASE}/{endpoint}?key={KEY}&prettyPrint=false",
        data=json.dumps(body).encode(),
        headers={
            "Content-Type": "application/json",
            "User-Agent": IOS_CTX["client"]["userAgent"],
            "X-YouTube-Client-Name": "5",
            "X-YouTube-Client-Version": IOS_CTX["client"]["clientVersion"],
            "Accept-Language": "en-US,en;q=0.9",
        },
    )
    with urllib.request.urlopen(req, timeout=30) as r:
        return r.status, json.loads(r.read())

def probe_player(vid):
    body = {"context": IOS_CTX, "videoId": vid,
            "contentCheckOk": True, "racyCheckOk": True}
    st, d = post("player", body)
    print(f"\n=== player {vid} -> HTTP {st} ===")
    ps = d.get("playabilityStatus", {})
    print("playabilityStatus:", ps.get("status"), "|", (ps.get("reason") or "")[:90])
    vd = d.get("videoDetails") or {}
    print("title:", (vd.get("title") or "")[:70])
    print("lengthSeconds:", vd.get("lengthSeconds"), "| author:", vd.get("author"))
    sd = d.get("streamingData") or {}
    print("streamingData keys:", sorted(sd.keys()))
    for label in ("adaptiveFormats", "formats"):
        fmts = sd.get(label) or []
        print(f"  {label}: {len(fmts)}")
        for f in fmts[:60]:
            mime = f.get("mimeType", "")
            kind = mime.split(";")[0]
            url = f.get("url")
            print(f"    itag={f.get('itag'):>4} {kind:<16} "
                  f"br={f.get('bitrate'):>8} "
                  f"ch={f.get('audioChannels','-')} "
                  f"sr={f.get('audioSampleRate','-')} "
                  f"qc={f.get('quality')} "
                  f"url={'DIRECT' if url else ('CIPHER' if f.get('signatureCipher') else 'NONE')}")
    return d

def has_n_param(url):
    if not url: return None
    import urllib.parse as up
    q = up.parse_qs(up.urlparse(url).query)
    return q.get("n", [None])[0]

if __name__ == "__main__":
    vid = sys.argv[1] if len(sys.argv) > 1 else "dQw4w9WgXcQ"
    d = probe_player(vid)
    sd = d.get("streamingData") or {}
    af = [f for f in (sd.get("adaptiveFormats") or [])
          if f.get("mimeType","").startswith("audio/")]
    audio = [f for f in af if f.get("url")]
    print(f"\naudio-only formats with direct URL: {len(audio)}")
    if audio:
        best = max(audio, key=lambda f: f.get("bitrate",0))
        n = has_n_param(best["url"])
        print("best itag:", best["itag"], best["mimeType"], best["bitrate"])
        print("has n param:", bool(n), "| n len:", len(n) if n else 0)
        print("url host:", __import__("urllib.parse",fromlist=["x"]).urlparse(best["url"]).netloc)
