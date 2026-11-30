import json, urllib.request, urllib.parse as up, re
KEY="AIzaSyB-63vPrdThhKuerbB2N_l7Kwwcxj6yUAc"; BASE="https://www.youtube.com/youtubei/v1"
IOS={"client":{"clientName":"IOS","clientVersion":"20.10.4","deviceMake":"Apple",
  "deviceModel":"iPhone16,2","osName":"iPhone","osVersion":"18.3.2.22D82","hl":"en","gl":"US",
  "userAgent":"com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)"}}
UA=IOS["client"]["userAgent"]
def player(vid):
    r=urllib.request.Request(f"{BASE}/player?key={KEY}&prettyPrint=false",
      data=json.dumps({"context":IOS,"videoId":vid,"contentCheckOk":True,"racyCheckOk":True}).encode(),
      headers={"Content-Type":"application/json","User-Agent":UA,"X-YouTube-Client-Name":"5",
               "X-YouTube-Client-Version":IOS["client"]["clientVersion"]})
    with urllib.request.urlopen(r,timeout=30) as x: return json.loads(x.read())

# --- A. does the HLS master carry a muxed audio group? ---
d=player("dQw4w9WgXcQ"); h=d["streamingData"]["hlsManifestUrl"]
m=urllib.request.urlopen(urllib.request.Request(h,headers={"User-Agent":UA}),timeout=30).read().decode()
print("### A. master manifest audio muxing")
print("EXT-X-MEDIA lines:", len([l for l in m.splitlines() if l.startswith("#EXT-X-MEDIA")]))
for l in m.splitlines():
    if l.startswith("#EXT-X-STREAM-INF"):
        print("  STREAM-INF:", l[:200]); break
print("  all STREAM-INF declare AUDIO group:",
      all("AUDIO=" in l for l in m.splitlines() if l.startswith("#EXT-X-STREAM-INF")))

# --- B. live stream handling ---
print("\n### B. live / upcoming / error taxonomy")
for vid,label in [("jfKfPfyJRdk","lofi-live-ish"),("21X5lGlDOfg","nasatv-live"),
                  ("dQw4w9WgXcQ","normal")]:
    try:
        d=player(vid)
        ps=d.get("playabilityStatus",{})
        vd=d.get("videoDetails",{})
        sd=d.get("streamingData") or {}
        print(f"  {label:16} status={ps.get('status'):12} live={vd.get('isLive')} "
              f"hls={'Y' if sd.get('hlsManifestUrl') else 'n'} "
              f"adaptive={len(sd.get('adaptiveFormats') or [])} "
              f"reason={str(ps.get('reason'))[:40]}")
    except Exception as e:
        print(f"  {label}: ERR {e}")

# --- C. AVPlayer-safe stream selection logic ---
print("\n### C. selection rule (must prefer audio/mp4)")
d=player("dQw4w9WgXcQ")
af=[f for f in d["streamingData"]["adaptiveFormats"] if f.get("mimeType","").startswith("audio/")]
naive=max(af,key=lambda f:f.get("bitrate",0))
safe=[f for f in af if "mp4" in f.get("mimeType","")]
picked=max(safe,key=lambda f:f.get("bitrate",0))
print(f"  naive highest-bitrate  -> itag {naive['itag']} {naive['mimeType'][:22]}  PLAYABLE BY AVPlayer: NO")
print(f"  mp4-filtered highest   -> itag {picked['itag']} {picked['mimeType'][:22]}  PLAYABLE: YES")
print(f"  duration={d['videoDetails'].get('lengthSeconds')}s title={d['videoDetails'].get('title')[:40]!r}")
