import urllib.request, xml.etree.ElementTree as ET
UA="Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Safari/605.1.15"
for ch in ["UC38IQsAvIsxxjztdMZQtwHA","UCJ5v_MCY6GNUBTO8-D3XoAg"]:
    url=f"https://www.youtube.com/feeds/videos.xml?channel_id={ch}"
    r=urllib.request.Request(url, headers={"User-Agent":UA})
    with urllib.request.urlopen(r, timeout=30) as x: data=x.read()
    root=ET.fromstring(data)
    ns={"a":"http://www.w3.org/2005/Atom","yt":"http://www.youtube.com/xml/schemas/2015","m":"http://search.yahoo.com/mrss/"}
    title=root.find("a:title",ns).text
    entries=root.findall("a:entry",ns)
    print(f"\n{ch} -> '{title}' entries={len(entries)}")
    for e in entries[:3]:
        print("   ", e.find("yt:videoId",ns).text,
              "|", e.find("a:title",ns).text[:55],
              "|", e.find("a:published",ns).text)
