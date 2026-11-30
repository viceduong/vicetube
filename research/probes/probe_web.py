import json, urllib.request, sys
KEY="AIzaSyB-63vPrdThhKuerbB2N_l7Kwwcxj6yUAc"; BASE="https://www.youtube.com/youtubei/v1"
WEB={"client":{"clientName":"WEB","clientVersion":"2.20250101.00.00","hl":"en","gl":"US"}}
UA="Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Safari/605.1.15"
def post(ep, body):
    r=urllib.request.Request(f"{BASE}/{ep}?key={KEY}&prettyPrint=false",
        data=json.dumps(body).encode(),
        headers={"Content-Type":"application/json","User-Agent":UA,
                 "X-YouTube-Client-Name":"1","X-YouTube-Client-Version":WEB["client"]["clientVersion"],
                 "Accept-Language":"en-US,en;q=0.9","Origin":"https://www.youtube.com"})
    with urllib.request.urlopen(r, timeout=30) as x: return x.status, json.loads(x.read())

def walk(n,out):
    if isinstance(n,dict):
        for key in ("videoRenderer","channelRenderer","playlistRenderer","lockupViewModel"):
            if key in n:
                v=n[key]
                if key=="videoRenderer":
                    out.append(("video", v.get("videoId"),
                        "".join(r.get("text","") for r in v.get("title",{}).get("runs",[])),
                        "".join(r.get("text","") for r in v.get("ownerText",{}).get("runs",[])),
                        v.get("lengthText",{}).get("simpleText")))
                elif key=="channelRenderer":
                    out.append(("channel", v.get("channelId"), v.get("title",{}).get("simpleText"),"", ""))
                elif key=="playlistRenderer":
                    out.append(("playlist", v.get("playlistId"), v.get("title",{}).get("simpleText"),"", v.get("videoCount")))
        for v in n.values(): walk(v,out)
    elif isinstance(n,list):
        for v in n: walk(v,out)

st,d=post("search",{"context":WEB,"query":"lofi hip hop radio"})
out=[]; walk(d,out)
print(f"web search HTTP {st} -> results {len(out)}")
for o in out[:6]: print("  ",o)

# continuation paging
def find_cont(n,acc):
    if isinstance(n,dict):
        if "continuationCommand" in n: acc.append(n["continuationCommand"]["token"])
        for v in n.values(): find_cont(v,acc)
    elif isinstance(n,list):
        for v in n: find_cont(v,acc)
c=[]; find_cont(d,c); print("cont tokens:",len(c))
if c:
    st,d2=post("search",{"context":WEB,"continuation":c[0]})
    o2=[]; walk(d2,o2); print(f"continuation page -> {len(o2)} more results")

# channel browse
st,d=post("browse",{"context":WEB,"browseId":"UC38IQsAvIsxxjztdMZQtwHA"})  # Rick Astley
out=[]; walk(d,out)
print(f"\nbrowse channel HTTP {st} -> videos {len(out)}")
for o in out[:5]: print("  ",o)
