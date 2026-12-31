"""Extract direct Wikimedia Commons URLs for HABS VA,44-RICH,24- sheets from downloaded category HTML."""
import os
import re
import json
import html

tmp = os.path.join(os.environ["TEMP"], "mc_commons.html")
with open(tmp, encoding="utf-8", errors="replace") as f:
    text = f.read()

# Find all upload.wikimedia.org/wikipedia/commons/thumb/...tif URLs containing sheet_N_of_21
pattern = re.compile(r'https://upload\.wikimedia\.org/wikipedia/commons/thumb/([0-9a-f]/[0-9a-f]{2}/[^"/]*sheet_(\d+)_of_21[^"/]*\.tif)/')
found = {}
for m in pattern.finditer(text):
    rel_path = html.unescape(m.group(1))
    sheet_num = int(m.group(2))
    # Original TIFF URL removes /thumb/ and trailing /WxH...
    orig_url = f"https://upload.wikimedia.org/wikipedia/commons/{rel_path}"
    thumb_base = f"https://upload.wikimedia.org/wikipedia/commons/thumb/{rel_path}"
    found[sheet_num] = {
        "sheet": sheet_num,
        "orig_tif": orig_url,
        "thumb_base": thumb_base,
        "filename": rel_path.split("/")[-1],
    }

out = [found[k] for k in sorted(found.keys())]
out_path = os.path.join(os.environ["TEMP"], "mc_habs_sheets.json")
with open(out_path, "w", encoding="utf-8") as f:
    json.dump(out, f, indent=2)

print(f"Found {len(out)} HABS drawing sheets:")
for item in out:
    print(f"  Sheet {item['sheet']:2d}: {item['orig_tif']}")
