"""Final extractor prototype -> ported verbatim to Swift.

Handles both legacy renderers (videoId/title) and the lockupViewModel shape
(contentId + lockupMetadataViewModel.title.content + thumbnail badge duration).
"""
import json, urllib.request, re
KEY="AIzaSyB-63vPrdThhKuerbB2N_l7Kwwcxj6yUAc"; BASE="https://www.youtube.com/youtubei/v1"
WEB={"client":{"clientName":"WEB","clientVersion":"2.20250101.00.00","hl":"en","gl":"US"}}
UA="Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Safari/605.1.15"
def post(ep,b):
    r=urllib.request.Request(f"{BASE}/{ep}?key={KEY}&prettyPrint=false",data=json.dumps(b).encode(),
      headers={"Content-Type":"application/json","User-Agent":UA,"X-YouTube-Client-Name":"1",
               "X-YouTube-Client-Version":WEB["client"]["clientVersion"],"Origin":"https://www.youtube.com"})
    with urllib.request.urlopen(r,timeout=30) as x: return json.loads(x.read())

def text_of(n):
    if isinstance(n,str): return n
    if isinstance(n,list): return "".join(text_of(x) for x in n)
    if isinstance(n,dict):
        for k in ("simpleText","content","text"):
            if isinstance(n.get(k),str): return n[k]
        if "runs" in n: return "".join(r.get("text","") for r in n["runs"] or [])
    return ""

def deep_get(n,*keys):
    for k in keys:
        if not isinstance(n,dict): return None
        n=n.get(k)
    return n

def find_first(n,pred,depth=0):
    if depth>14: return None
    if isinstance(n,dict):
        if pred(n): return n
        for v in n.values():
            r=find_first(v,pred,depth+1)
            if r is not None: return r
    elif isinstance(n,list):
        for v in n:
            r=find_first(v,pred,depth+1)
            if r is not None: return r
    return None

DUR = re.compile(r"^\d+(:\d{2}){1,2}$")

def harvest(root):
    out, seen = [], set()
    def walk(node):
        if isinstance(node,dict):
            # --- strategy A: legacy renderers keyed on videoId ---
            vid = node.get("videoId")
            if isinstance(vid,str) and len(vid)==11 and vid not in seen:
                title = text_of(node.get("title")) or text_of(node.get("headline"))
                if title:
                    seen.add(vid)
                    length = text_of(node.get("lengthText"))
                    if not DUR.match(length or ""):
                        badge = find_first(node, lambda d: "thumbnailBadgeViewModel" in d)
                        length = text_of(deep_get(badge or {}, "thumbnailBadgeViewModel","text"))
                    out.append({"id":vid,"title":title,
                        "byline": text_of(node.get("longBylineText") or node.get("ownerText")
                                          or node.get("shortBylineText")
                                          or node.get("longBylineText")),
                        "length": length if DUR.match(length or "") else None})
            # --- strategy B: lockupViewModel ---
            lu = node.get("lockupViewModel")
            if isinstance(lu,dict):
                cid = lu.get("contentId")
                if isinstance(cid,str) and len(cid)==11 and cid not in seen:
                    title = text_of(deep_get(lu,"metadata","lockupMetadataViewModel","title","content")) \
                            or text_of(deep_get(lu,"metadata","lockupMetadataViewModel","title"))
                    byline = ""
                    mrows = deep_get(lu,"metadata","lockupMetadataViewModel","metadata","contentMetadataViewModel","metadataRows")
                    if isinstance(mrows,list):
                        byline = " · ".join(filter(None, (text_of(r.get("metadataParts")) for r in mrows)))
                    badge = find_first(lu, lambda d: "thumbnailBadgeViewModel" in d)
                    length = text_of(deep_get(badge or {}, "thumbnailBadgeViewModel","text"))
                    if title:
                        seen.add(cid)
                        out.append({"id":cid,"title":title,"byline":byline,
                                    "length": length if DUR.match(length or "") else None})
                return  # don't descend into lockup twice
            for v in node.values(): walk(v)
        elif isinstance(node,list):
            for v in node: walk(v)
    walk(root)
    return out

def show(label, items, n=4):
    print(f"{label}: {len(items)} items")
    for x in items[:n]:
        print(f"   {x['id']}  {x['length'] or '--':>8}  {x['title'][:44]:<46} | {x['byline'][:28]}")

r,_=harvest(post("search",{"context":WEB,"query":"lofi hip hop radio"})),None
show("search(lofi)", r)
r,_=harvest(post("search",{"context":WEB,"query":"boiler room dj set"})),None
show("search(dj)", r)
show("playlist", harvest(post("browse",{"context":WEB,"browseId":"VLPLlA3FyqOR5I_phN9S7dRP2mgIFB9YJRdh"})))
