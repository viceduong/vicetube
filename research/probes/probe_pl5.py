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
tab=d["contents"]["twoColumnBrowseResultsRenderer"]["tabs"][0]["tabRenderer"]
print("tab content keys:", list(tab.get("content",{}).keys()))
c=tab["content"]
print(json.dumps(c, indent=1)[:2500])
