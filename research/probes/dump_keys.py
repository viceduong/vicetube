import json, sys
import os, sys; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from innertube_probe import post, IOS_CTX, KEY, BASE

def keys(node, depth=0, maxdepth=9, path=""):
    if depth > maxdepth: return
    if isinstance(node, dict):
        for k, v in node.items():
            if k in ("trackingParams","responseContext","frameworkUpdates"): continue
            tag = f"{'  '*depth}{k}"
            if isinstance(v, (dict, list)):
                print(tag + (f"  [{len(v)}]" if isinstance(v,list) else ""))
                keys(v, depth+1, maxdepth, path+"/"+k)
            else:
                s = str(v)
                print(f"{tag} = {s[:60]}")
    elif isinstance(node, list):
        if node: keys(node[0], depth, maxdepth, path+"[0]")

st, d = post("search", {"context": IOS_CTX, "query": "lofi hip hop"})
print("### SEARCH STRUCTURE ###")
keys(d.get("contents",{}), 0, 7)
