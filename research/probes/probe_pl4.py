import json, urllib.request
KEY="AIzaSyB-63vPrdThhKuerbB2N_l7Kwwcxj6yUAc"; BASE="https://www.youtube.com/youtubei/v1"
WEB={"client":{"clientName":"WEB","clientVersion":"2.20250101.00.00","hl":"en","gl":"US"}}
UA="Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Safari/605.1.15"
def post(ep,b):
    r=urllib.request.Request(f"{BASE}/{ep}?key={KEY}&prettyPrint=false",data=json.dumps(b).encode(),
      headers={"Content-Type":"application/json","User-Agent":UA,"X-YouTube-Client-Name":"1",
               "X-YouTube-Client-Version":WEB["client"]["clientVersion"],"Origin":"https://www.youtube.com"})
    with urllib.request.urlopen(r,timeout=30) as x: return json.loads(x.read())
d=post("browse",{"context":WEB,"browseId":"VLPLlA3FyqOR5I_phN9S7dRP2mgIFB9YJRdh"})
def sk(n,depth=0,md=5):
    if depth>md: return
    if isinstance(n,dict):
        for k,v in n.items():
            if k in ("trackingParams","frameworkUpdates","responseContext"): continue
            if isinstance(v,dict): print(f"{'  '*depth}{k}"); sk(v,depth+1,md)
            elif isinstance(v,list): 
                print(f"{'  '*depth}{k} [{len(v)}]")
                if v: sk(v[0],depth+1,md)
            else: print(f"{'  '*depth}{k} = {str(v)[:45]}")
sk(d,0,4)
print("\n--- lockupViewModel sample ---")
found=[]
def w(n):
    if isinstance(n,dict):
        if "lockupViewModel" in n: found.append(n["lockupViewModel"])
        for v in n.values(): w(v)
    elif isinstance(n,list):
        for v in n: w(v)
w(d)
print("lockups:",len(found))
if found: print(json.dumps(found[0],indent=1)[:1400])
