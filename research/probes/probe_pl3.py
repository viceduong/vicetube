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
# playlist filter param
st,d=post("search",{"context":WEB,"query":"lofi study","params":"EgIQAw%3D%3D"})
print("filtered search HTTP",st)
ids=[]
def w(n):
    if isinstance(n,dict):
        for k in ("playlistRenderer","lockupViewModel","gridPlaylistRenderer"):
            if k in n:
                v=n[k]
                ids.append((k, v.get("playlistId") or v.get("contentId")))
        for v in n.values(): w(v)
    elif isinstance(n,list):
        for v in n: w(v)
w(d); print("playlist-ish:",ids[:5])
if ids:
    pid=[i[1] for i in ids if i[1]][0]
    st,d2=post("browse",{"context":WEB,"browseId":"VL"+pid})
    print(f"browse VL{pid} -> {st}")
    vids=[]
    def w3(n):
        if isinstance(n,dict):
            if "playlistVideoRenderer" in n:
                pv=n["playlistVideoRenderer"]
                vids.append(pv.get("videoId"))
            for v in n.values(): w3(v)
        elif isinstance(n,list):
            for v in n: w3(v)
    w3(d2); print("playlist videos:",len(vids),vids[:5])
    hdr=[]
    def wh(n):
        if isinstance(n,dict):
            if "playlistHeaderRenderer" in n:
                h=n["playlistHeaderRenderer"]
                hdr.append(h.get("title",{}).get("simpleText"))
            for v in n.values(): wh(v)
        elif isinstance(n,list):
            for v in n: wh(v)
    wh(d2); print("title:",hdr)
