import json, urllib.request, urllib.error, urllib.parse as up
KEY="AIzaSyB-63vPrdThhKuerbB2N_l7Kwwcxj6yUAc"; BASE="https://www.youtube.com/youtubei/v1"
IOS={"client":{"clientName":"IOS","clientVersion":"20.10.4","deviceMake":"Apple","deviceModel":"iPhone16,2",
  "osName":"iPhone","osVersion":"18.3.2.22D82","hl":"en","gl":"US",
  "userAgent":"com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)"}}
UA=IOS["client"]["userAgent"]
d=json.loads(urllib.request.urlopen(urllib.request.Request(
  f"{BASE}/player?key={KEY}&prettyPrint=false",
  data=json.dumps({"context":IOS,"videoId":"rFZHOHl-L8A","contentCheckOk":True,"racyCheckOk":True}).encode(),
  headers={"Content-Type":"application/json","User-Agent":UA,"X-YouTube-Client-Name":"5",
           "X-YouTube-Client-Version":IOS["client"]["clientVersion"]}),timeout=30).read())
sd=d["streamingData"]; af=sd["adaptiveFormats"]
print("status:", d["playabilityStatus"]["status"])
print("isLive:", d.get("videoDetails",{}).get("isLive"))
amp4=[f for f in af if f.get("mimeType","").startswith("audio/mp4")]
print("audio/mp4 itags:", [f["itag"] for f in amp4])
f=max(amp4,key=lambda x:x.get("bitrate",0))
u=f["url"]; q=up.parse_qs(up.urlparse(u).query)
print("chosen itag:", f["itag"], f["bitrate"])
print("has n:", "n" in q, "| has sig:", "sig" in q or "signature" in q)
print("host:", up.urlparse(u).netloc)
print("query keys:", sorted(q.keys())[:25])
for label,hdrs in (("plain",{}),("ua+range",{"User-Agent":UA,"Range":"bytes=0-511"}),
                   ("range-only",{"Range":"bytes=0-511"})):
    try:
        r=urllib.request.Request(u,headers=hdrs)
        with urllib.request.urlopen(r,timeout=30) as x:
            b=x.read(); print(f"  {label:12} -> HTTP {x.status} {len(b)}B {x.headers.get('Content-Type')}")
    except urllib.error.HTTPError as e:
        body=e.read()[:200]
        print(f"  {label:12} -> HTTP {e.code} body={body!r}")
