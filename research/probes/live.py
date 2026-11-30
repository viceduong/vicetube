import json, urllib.request
KEY="AIzaSyB-63vPrdThhKuerbB2N_l7Kwwcxj6yUAc"; BASE="https://www.youtube.com/youtubei/v1"
UA_WEB="Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Safari/605.1.15"
WEB={"client":{"clientName":"WEB","clientVersion":"2.20250101.00.00","hl":"en","gl":"US"}}
def post(ep,body,ua,xcn,xcv):
    r=urllib.request.Request(f"{BASE}/{ep}?key={KEY}&prettyPrint=false",data=json.dumps(body).encode(),
      headers={"Content-Type":"application/json","User-Agent":ua,"X-YouTube-Client-Name":xcn,
               "X-YouTube-Client-Version":xcv,"Accept-Language":"en-US,en;q=0.9"})
    with urllib.request.urlopen(r,timeout=30) as x: return json.loads(x.read())

# find live videos via search live-filter
d=post("search",{"context":WEB,"query":"lofi radio live","params":"EgJAAQ%3D%3D"},UA_WEB,"1",WEB["client"]["clientVersion"])
vids=[]
def w(n):
    if isinstance(n,dict):
        if n.get("videoId") and isinstance(n["videoId"],str) and len(n["videoId"])==11:
            islive = any("LIVE" in json.dumps(v)[:200] for k,v in n.items() if k in ("badges","thumbnailOverlays"))
            vids.append((n["videoId"], islive))
        for v in n.values(): w(v)
    elif isinstance(n,list):
        for v in n: w(v)
w(d)
uniq=[]
for v in vids:
    if v[0] not in [u[0] for u in uniq]: uniq.append(v)
print("candidates:", uniq[:8])

CLIENTS={
 "WEB":(WEB,UA_WEB,"1",WEB["client"]["clientVersion"]),
 "IOS":({"client":{"clientName":"IOS","clientVersion":"20.10.4","deviceMake":"Apple","deviceModel":"iPhone16,2",
        "osName":"iPhone","osVersion":"18.3.2.22D82","hl":"en","gl":"US",
        "userAgent":"com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)"}},
        "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)","5","20.10.4"),
 "MWEB":({"client":{"clientName":"MWEB","clientVersion":"2.20250101.00.00","hl":"en","gl":"US",
        "userAgent":"Mozilla/5.0 (iPhone; CPU iPhone OS 18_3 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Mobile/15E148 Safari/604.1"}},
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_3 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Mobile/15E148 Safari/604.1","2","2.20250101.00.00"),
}
for vid,_ in uniq[:3]:
    print(f"\n--- {vid} ---")
    for name,(ctx,ua,xcn,xcv) in CLIENTS.items():
        try:
            r=post("player",{"context":ctx,"videoId":vid,"contentCheckOk":True,"racyCheckOk":True},ua,xcn,xcv)
            ps=r.get("playabilityStatus",{})
            sd=r.get("streamingData") or {}
            print(f"  {name:5} {ps.get('status'):12} hls={'Y' if sd.get('hlsManifestUrl') else 'n'} "
                  f"adaptive={len(sd.get('adaptiveFormats') or [])} reason={str(ps.get('reason'))[:45]}")
        except Exception as e:
            print(f"  {name:5} ERR {e}")
