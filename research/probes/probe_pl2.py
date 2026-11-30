import json, urllib.request, urllib.error
KEY="AIzaSyB-63vPrdThhKuerbB2N_l7Kwwcxj6yUAc"; BASE="https://www.youtube.com/youtubei/v1"
WEB={"client":{"clientName":"WEB","clientVersion":"2.20250101.00.00","hl":"en","gl":"US"}}
UA="Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Safari/605.1.15"
def post(ep,b):
    r=urllib.request.Request(f"{BASE}/{ep}?key={KEY}&prettyPrint=false",data=json.dumps(b).encode(),
      headers={"Content-Type":"application/json","User-Agent":UA,"X-YouTube-Client-Name":"1",
               "X-YouTube-Client-Version":WEB["client"]["clientVersion"],"Origin":"https://www.youtube.com"})
    try:
        with urllib.request.urlopen(r,timeout=30) as x: return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e:
        return e.code, {"err": e.read()[:200].decode(errors="replace")}
# find a playlist id from search
st,d=post("search",{"context":WEB,"query":"lofi playlist"})
pls=[]
def w(n):
    if isinstance(n,dict):
        if "playlistRenderer" in n: pls.append(n["playlistRenderer"].get("playlistId"))
        for v in n.values(): w(v)
    elif isinstance(n,list):
        for v in n: w(v)
w(d)
print("playlists found in search:", pls[:4])
if not pls:
    # fall back: use a browseId we know renders — try 'FEplaylist_aggregation'
    print("no playlists in search response")
else:
    pid=pls[0]
    st,d2=post("browse",{"context":WEB,"browseId":"VL"+pid})
    print(f"\nbrowse VL{pid} -> HTTP {st}")
    cnt={}
    def w2(n):
        if isinstance(n,dict):
            for k in ("playlistVideoRenderer","videoRenderer","lockupViewModel","playlistHeaderRenderer"):
                if k in n: cnt[k]=cnt.get(k,0)+1
            for v in n.values(): w2(v)
        elif isinstance(n,list):
            for v in n: w2(v)
    w2(d2); print("renderers:",cnt)
    vids=[]
    def w3(n):
        if isinstance(n,dict):
            if "playlistVideoRenderer" in n:
                pv=n["playlistVideoRenderer"]
                vids.append((pv.get("videoId"),
                    "".join(r.get("text","") for r in pv.get("title",{}).get("runs",[]))[:45],
                    pv.get("index",{}).get("simpleText")))
            for v in n.values(): w3(v)
        elif isinstance(n,list):
            for v in n: w3(v)
    w3(d2)
    print("videos:",len(vids))
    for v in vids[:5]: print("  ",v)
