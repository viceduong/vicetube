import json, urllib.request, urllib.parse as up
KEY="AIzaSyB-63vPrdThhKuerbB2N_l7Kwwcxj6yUAc"; BASE="https://www.youtube.com/youtubei/v1"
IOS={"client":{"clientName":"IOS","clientVersion":"20.10.4","deviceMake":"Apple",
  "deviceModel":"iPhone16,2","osName":"iPhone","osVersion":"18.3.2.22D82","hl":"en","gl":"US",
  "userAgent":"com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)"}}
UA=IOS["client"]["userAgent"]
r=urllib.request.Request(f"{BASE}/player?key={KEY}&prettyPrint=false",
  data=json.dumps({"context":IOS,"videoId":"dQw4w9WgXcQ","contentCheckOk":True,"racyCheckOk":True}).encode(),
  headers={"Content-Type":"application/json","User-Agent":UA,"X-YouTube-Client-Name":"5",
           "X-YouTube-Client-Version":IOS["client"]["clientVersion"]})
d=json.loads(urllib.request.urlopen(r,timeout=30).read())
h=d["streamingData"]["hlsManifestUrl"]
print("MASTER MANIFEST:"); 
body=urllib.request.urlopen(urllib.request.Request(h, headers={"User-Agent":UA}),timeout=30).read().decode()
print(body[:900])
# follow first variant
import re
lines=body.splitlines()
variants=[l for l in lines if l.startswith("#EXT-X-STREAM-INF")]
uris=[l for l in lines if l and not l.startswith("#")]
print(f"\nvariant count={len(variants)} uris={len(uris)}")
if uris:
    vurl=uris[0]
    if not vurl.startswith("http"):
        vurl=up.urljoin(h, vurl)
    print("variant url host:", up.urlparse(vurl).netloc)
    vb=urllib.request.urlopen(urllib.request.Request(vurl, headers={"User-Agent":UA}),timeout=30).read().decode()
    print("VARIANT MANIFEST (first 700):")
    print(vb[:700])
    segs=[l for l in vb.splitlines() if l and not l.startswith("#")]
    print(f"\nsegments={len(segs)}")
    if segs:
        s=segs[0]
        s = up.urljoin(vurl,s)
        rr=urllib.request.Request(s, headers={"User-Agent":UA,"Range":"bytes=0-255"})
        with urllib.request.urlopen(rr,timeout=30) as x:
            b=x.read()
            print("first segment HTTP", x.status, "| bytes", len(b),
                  "| type", x.headers.get("Content-Type"), "| head", b[:16])
