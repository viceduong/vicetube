import json, urllib.request
KEY="AIzaSyB-63vPrdThhKuerbB2N_l7Kwwcxj6yUAc"; BASE="https://www.youtube.com/youtubei/v1"
WEB={"client":{"clientName":"WEB","clientVersion":"2.20250101.00.00","hl":"en","gl":"US"}}
UA="Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Safari/605.1.15"
def post(ep,b):
    r=urllib.request.Request(f"{BASE}/{ep}?key={KEY}&prettyPrint=false",data=json.dumps(b).encode(),
      headers={"Content-Type":"application/json","User-Agent":UA,"X-YouTube-Client-Name":"1",
               "X-YouTube-Client-Version":WEB["client"]["clientVersion"],"Origin":"https://www.youtube.com"})
    with urllib.request.urlopen(r,timeout=30) as x: return json.loads(x.read())
d=post("browse",{"context":WEB,"browseId":"VLPLFgquLnL59alCl_2TQvOiD5Vgm1hCa"})
found={}
def walk(n):
    if isinstance(n,dict):
        for k,v in n.items():
            if k in ("playlistVideoRenderer","lockupViewModel","playlistHeaderRenderer","videoRenderer"):
                found.setdefault(k,[]).append(v)
            walk(v)
    elif isinstance(n,list):
        for v in n: walk(v)
walk(d)
for k,v in found.items(): print(k,"->",len(v))
for pv in found.get("playlistVideoRenderer",[])[:5]:
    print("  ", pv.get("videoId"),
          "|", "".join(r.get("text","") for r in pv.get("title",{}).get("runs",[]))[:50],
          "| idx", pv.get("index",{}).get("simpleText"))
for h in found.get("playlistHeaderRenderer",[])[:1]:
    print("header title:", h.get("title",{}).get("simpleText"),
          "| count:", h.get("numVideosText",{}).get("runs"))
# continuation
c=[]
def fc(n):
    if isinstance(n,dict):
        if "continuationCommand" in n: c.append(n["continuationCommand"]["token"])
        for v in n.values(): fc(v)
    elif isinstance(n,list):
        for v in n: fc(v)
fc(d); print("cont tokens:",len(c))
if c:
    d2=post("browse",{"context":WEB,"continuation":c[0]})
    f2=[]; 
    def w2(n):
        if isinstance(n,dict):
            if "playlistVideoRenderer" in n: f2.append(n["playlistVideoRenderer"].get("videoId"))
            for v in n.values(): w2(v)
        elif isinstance(n,list):
            for v in n: w2(v)
    w2(d2); print("page2 videos:",len(f2), f2[:3])
