import json, urllib.request
KEY="AIzaSyB-63vPrdThhKuerbB2N_l7Kwwcxj6yUAc"; BASE="https://www.youtube.com/youtubei/v1"
def post(body,ua,xcn,xcv):
    r=urllib.request.Request(f"{BASE}/player?key={KEY}&prettyPrint=false",data=json.dumps(body).encode(),
      headers={"Content-Type":"application/json","User-Agent":ua,"X-YouTube-Client-Name":xcn,
               "X-YouTube-Client-Version":xcv})
    with urllib.request.urlopen(r,timeout=30) as x: return json.loads(x.read())

CLIENTS={
 "TVHTML5":({"client":{"clientName":"TVHTML5_SIMPLY_EMBEDDED_PLAYER","clientVersion":"2.0","hl":"en","gl":"US",
   "userAgent":"Mozilla/5.0 (PlayStation; PlayStation 4/12.00) AppleWebKit/605.1.15 (KHTML, like Gecko)"}},
   "Mozilla/5.0 (PlayStation; PlayStation 4/12.00) AppleWebKit/605.1.15 (KHTML, like Gecko)","85","2.0"),
 "ANDROID_VR":({"client":{"clientName":"ANDROID_VR","clientVersion":"1.62.27","deviceMake":"Oculus",
   "deviceModel":"Quest 3","osName":"Android","osVersion":"12","androidSdkVersion":32,"hl":"en","gl":"US",
   "userAgent":"com.google.android.apps.youtube.vr.oculus/1.62.27 (Linux; U; Android 12; en_US; Quest 3; gzip)"}},
   "com.google.android.apps.youtube.vr.oculus/1.62.27 (Linux; U; Android 12; en_US; Quest 3; gzip)","28","1.62.27"),
 "WEB_EMBEDDED":({"client":{"clientName":"WEB_EMBEDDED_PLAYER","clientVersion":"1.20250101.00.00","hl":"en","gl":"US",
   "userAgent":"Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Safari/605.1.15"}},
   "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Safari/605.1.15","56","1.20250101.00.00"),
}
for vid,kind in (("rFZHOHl-L8A","LIVE"),("dQw4w9WgXcQ","VOD")):
    print(f"\n=== {vid} ({kind}) ===")
    for name,(ctx,ua,xcn,xcv) in CLIENTS.items():
        try:
            r=post({"context":ctx,"videoId":vid,"contentCheckOk":True,"racyCheckOk":True},ua,xcn,xcv)
            ps=r.get("playabilityStatus",{}); sd=r.get("streamingData") or {}
            h=sd.get("hlsManifestUrl")
            af=sd.get("adaptiveFormats") or []
            audio_mp4=[f["itag"] for f in af if f.get("mimeType","").startswith("audio/mp4")]
            print(f"  {name:13} {ps.get('status'):11} hls={'Y' if h else 'n'} ada={len(af):2} "
                  f"audio-mp4={audio_mp4} reason={str(ps.get('reason'))[:35]}")
        except Exception as e:
            print(f"  {name:13} ERR {str(e)[:60]}")
