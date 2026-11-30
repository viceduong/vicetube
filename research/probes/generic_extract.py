"""Prototype of the shape-based extractor that will be ported to Swift.
Rules a renderer-agnostic video list extractor must satisfy:
  - find every object that carries a videoId AND a usable title, whatever
    wrapper it lives in (videoRenderer, playlistVideoRenderer, lockupViewModel,
    richItemRenderer content, gridVideoRenderer, ...)
  - dedupe by videoId, preserve document order
"""
import json, urllib.request
KEY="AIzaSyB-63vPrdThhKuerbB2N_l7Kwwcxj6yUAc"; BASE="https://www.youtube.com/youtubei/v1"
WEB={"client":{"clientName":"WEB","clientVersion":"2.20250101.00.00","hl":"en","gl":"US"}}
UA="Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Safari/605.1.15"
def post(ep,b):
    r=urllib.request.Request(f"{BASE}/{ep}?key={KEY}&prettyPrint=false",data=json.dumps(b).encode(),
      headers={"Content-Type":"application/json","User-Agent":UA,"X-YouTube-Client-Name":"1",
               "X-YouTube-Client-Version":WEB["client"]["clientVersion"],"Origin":"https://www.youtube.com"})
    with urllib.request.urlopen(r,timeout=30) as x: return json.loads(x.read())

def text_of(node):
    if isinstance(node,str): return node
    if isinstance(node,list):
        return "".join(text_of(x) for x in node)
    if isinstance(node,dict):
        if isinstance(node.get("simpleText"),str): return node["simpleText"]
        if isinstance(node.get("content"),str): return node["content"]
        if isinstance(node.get("text"),str) and len(node)<3: return node["text"]
        if "runs" in node: return "".join(r.get("text","") for r in node["runs"] or [])
    return ""

def harvest(root):
    out, seen = [], set()
    def walk(node):
        if isinstance(node,dict):
            vid = node.get("videoId")
            if isinstance(vid,str) and len(vid)==11 and vid not in seen:
                title = text_of(node.get("title")) or text_of(node.get("headline"))
                if title:
                    seen.add(vid)
                    out.append({"id":vid,"title":title,
                                "byline":text_of(node.get("longBylineText") or node.get("ownerText") or node.get("shortBylineText")),
                                "length":text_of(node.get("lengthText")) or None})
            for v in node.values(): walk(v)
        elif isinstance(node,list):
            for v in node: walk(v)
    walk(root)
    return out

def search(q, cont=None):
    body={"context":WEB,"query":q}
    if cont: body={"context":WEB,"continuation":cont}
    d=post("search",body)
    conts=[]
    def fc(n):
        if isinstance(n,dict):
            if "continuationCommand" in n: conts.append(n["continuationCommand"]["token"])
            for v in n.values(): fc(v)
        elif isinstance(n,list):
            for v in n: fc(v)
    fc(d)
    return harvest(d), (conts[-1] if conts else None)

r,c = search("lofi hip hop radio")
print(f"search: {len(r)} videos, next={bool(c)}")
for x in r[:4]: print("  ",x)
r2,c2 = search(None,c)
print(f"page2: {len(r2)} videos, next={bool(c2)}")
for x in r2[:2]: print("  ",x)

d=post("browse",{"context":WEB,"browseId":"VLPLlA3FyqOR5I_phN9S7dRP2mgIFB9YJRdh"})
pv=harvest(d)
print(f"\nplaylist: {len(pv)} videos")
for x in pv[:4]: print("  ",x)
