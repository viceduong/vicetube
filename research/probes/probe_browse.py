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

def sk(n, depth=0, md=6):
    if depth>md: return
    if isinstance(n,dict):
        for k,v in n.items():
            if k in ("trackingParams","frameworkUpdates","responseContext"): continue
            if isinstance(v,dict):
                print(f"{'  '*depth}{k}"); sk(v,depth+1,md)
            elif isinstance(v,list):
                print(f"{'  '*depth}{k} [{len(v)}]"); 
                if v: sk(v[0],depth+1,md)
            else:
                print(f"{'  '*depth}{k} = {str(v)[:50]}")

st,d=post("browse",{"context":WEB,"browseId":"UC38IQsAvIsxxjztdMZQtwHA"})
print("### CHANNEL BROWSE ###"); sk(d,0,5)

def walk(n,out):
    if isinstance(n,dict):
        if "videoRenderer" in n:
            v=n["videoRenderer"]
            out.append((v.get("videoId"),
                "".join(r.get("text","") for r in v.get("title",{}).get("runs",[])),
                v.get("lengthText",{}).get("simpleText")))
        for v in n.values(): walk(v,out)
    elif isinstance(n,list):
        for v in n: walk(v,out)
o=[]; walk(d,o); print(f"\n### channel videos found: {len(o)}")
for x in o[:5]: print("  ",x)

# playlist
st,d2=post("browse",{"context":WEB,"browseId":"VLPLFgquLnL59alCl_2TQvOiD5Vgm1hCa"})
o2=[]; walk(d2,o2)
print(f"\n### playlist browse -> {len(o2)} videos, HTTP {st}")
for x in o2[:4]: print("  ",x)
# playlist title
def g(n):
    if isinstance(n,dict):
        if "playlistHeaderRenderer" in n:
            return n["playlistHeaderRenderer"].get("title",{}).get("simpleText")
        for v in n.values():
            r=g(v)
            if r: return r
    elif isinstance(n,list):
        for v in n:
            r=g(v)
            if r: return r
print("playlist title:", g(d2))
