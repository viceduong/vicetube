import json, urllib.request, urllib.parse as up
KEY="AIzaSyB-63vPrdThhKuerbB2N_l7Kwwcxj6yUAc"; BASE="https://www.youtube.com/youtubei/v1"
IOS={"client":{"clientName":"IOS","clientVersion":"20.10.4","deviceMake":"Apple",
  "deviceModel":"iPhone16,2","osName":"iPhone","osVersion":"18.3.2.22D82","hl":"en","gl":"US",
  "userAgent":"com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)"}}
AND={"client":{"clientName":"ANDROID","clientVersion":"20.10.38","androidSdkVersion":34,
  "osName":"Android","osVersion":"14","hl":"en","gl":"US",
  "userAgent":"com.google.android.youtube/20.10.38 (Linux; U; Android 14) gzip"}}
def player(ctx, vid, name):
    body={"context":ctx,"videoId":vid,"contentCheckOk":True,"racyCheckOk":True}
    ua=ctx["client"]["userAgent"]
    r=urllib.request.Request(f"{BASE}/player?key={KEY}&prettyPrint=false",data=json.dumps(body).encode(),
      headers={"Content-Type":"application/json","User-Agent":ua,
               "X-YouTube-Client-Name":"5" if name=="IOS" else "3",
               "X-YouTube-Client-Version":ctx["client"]["clientVersion"]})
    with urllib.request.urlopen(r,timeout=30) as x: return json.loads(x.read())
for name,ctx in (("IOS",IOS),("ANDROID",AND)):
    for vid,kind in (("dQw4w9WgXcQ","vod"),("jfKfPfyJRdk","live")):
        try:
            d=player(ctx,vid,name)
        except Exception as e:
            print(f"{name}/{kind} {vid}: ERROR {e}"); continue
        ps=d.get("playabilityStatus",{}).get("status")
        sd=d.get("streamingData") or {}
        h=sd.get("hlsManifestUrl")
        print(f"{name}/{kind:4} {vid} status={ps} hls={'YES' if h else 'no'}", end="")
        if h:
            q=up.parse_qs(up.urlparse(h).query)
            print(f" | host={up.urlparse(h).netloc} | n={'YES' if 'n' in q else 'no'}"
                  f" | exp={q.get('expire',['?'])[0]} | len={len(h)}")
        else:
            print(f" | adaptive={len(sd.get('adaptiveFormats') or [])}")
