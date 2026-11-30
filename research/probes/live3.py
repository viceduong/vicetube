import json, urllib.request
KEY="AIzaSyB-63vPrdThhKuerbB2N_l7Kwwcxj6yUAc"; BASE="https://www.youtube.com/youtubei/v1"
IOS={"client":{"clientName":"IOS","clientVersion":"20.10.4","deviceMake":"Apple","deviceModel":"iPhone16,2",
  "osName":"iPhone","osVersion":"18.3.2.22D82","hl":"en","gl":"US",
  "userAgent":"com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)"}}
UA=IOS["client"]["userAgent"]
def player(vid):
    r=urllib.request.Request(f"{BASE}/player?key={KEY}&prettyPrint=false",
      data=json.dumps({"context":IOS,"videoId":vid,"contentCheckOk":True,"racyCheckOk":True}).encode(),
      headers={"Content-Type":"application/json","User-Agent":UA,"X-YouTube-Client-Name":"5",
               "X-YouTube-Client-Version":IOS["client"]["clientVersion"]})
    with urllib.request.urlopen(r,timeout=30) as x: return json.loads(x.read())
for vid in ("rFZHOHl-L8A","E2vONfzoyRI"):
    d=player(vid); sd=d.get("streamingData") or {}
    af=sd.get("adaptiveFormats") or []
    print(f"\n{vid}: status={d['playabilityStatus']['status']} "
          f"isLive={d.get('videoDetails',{}).get('isLive')} hls={'Y' if sd.get('hlsManifestUrl') else 'n'}")
    for f in af:
        if f.get("mimeType","").startswith("audio/"):
            print(f"   itag={f['itag']:>4} {f['mimeType'][:20]:22} br={f.get('bitrate')}")
    # confirm an audio URL actually serves
    amp4=[f for f in af if f.get("mimeType","").startswith("audio/mp4")]
    if amp4:
        f=max(amp4,key=lambda x:x.get("bitrate",0))
        rr=urllib.request.Request(f["url"],headers={"User-Agent":UA,"Range":"bytes=0-511"})
        with urllib.request.urlopen(rr,timeout=30) as x:
            print(f"   itag {f['itag']} range fetch: HTTP {x.status} {len(x.read())}B {x.headers.get('Content-Type')}")
