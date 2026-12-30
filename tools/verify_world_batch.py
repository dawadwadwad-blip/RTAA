"""Offline checks for the Richmond street review batch. Run from the checkout root."""
import json
import math
from pathlib import Path
import subprocess
import sys
import xml.etree.ElementTree as ET

def read(name):
    return json.loads(Path(name).read_text(encoding="utf-8-sig"))

def data(name):
    return read("data/" + name + ".json")

def close(x,y):
    assert math.isfinite(x) and abs(x-y) <= .005, (x,y)

def edge(row):
    pts = row["b"]["pts_xz_world"]
    i = row["edge"]
    return pts[i], pts[(i+1)%len(pts)]

def check(key, rows):
    if key == "n21_stops":
        line, = [s for s in Path("outputs/n21/verify_north21_mobility.txt").read_text(encoding="utf8").splitlines() if s.startswith("PASS:")]
        stops = json.loads(line[5:])["stops"]
        assert len(rows)==len(stops)>0
        for i,s in enumerate(stops):
            r=rows[str(i)]
            a,b=s["exit_xyz"],s["frontage_xyz"]
            close(r["exit_to_front_m"],math.dist(a[::2],b[::2]))
            close(r["rise_m"],b[1]-a[1])
            close(r["nominal_m"],s["truck_clearance_m_nominal"])
    elif key == "n21_walls":
        walls=[w for w in read("outputs/n21/rows.json") if w["street"]=="North 21st Street"]
        assert len(rows)==len(walls)>0
        for w in walls:
            r=rows[w["wall_id"]]
            a,b,p=w["wall_a_xz"],w["wall_b_xz"],w["road_xz"]
            d=math.dist(a,b)
            close(r["width_m"],d)
            u,v=math.dist(p,a),math.dist(p,b)
            x=max(0,min(d,(u*u+d*d-v*v)/(2*d)))
            close(r["setback_m"],math.dist(p,[i+(j-i)*x/d for i,j in zip(a,b)]))
            assert r["side"]==w["side"]
    elif key in ("n21_views","n26_views"):
        n21=key=="n21_views"
        template=data("route_compare_church_hill" if n21 else "route_compare_n21")
        for k,v in template.items():
            if k not in ("description","route_name","points"):
                assert rows[k]==v,k
        assert rows["route_name"]==("n21_return" if n21 else "n26_1200")
        points=rows["points"]
        if n21:
            src=template["points"][::-1]
            assert len(points)==len(src)
            for i,(p,s) in enumerate(zip(points,src)):
                assert p["name"]=="return_"+s["name"] and p["position"]==s["position"]
                target=src[i+1]["position"] if i+1<len(src) else [2*x-y for x,y in zip(s["position"],src[i-1]["position"])]
                close(math.dist(p["target"],target),0)
        else:
            ledger=data("ch_exterior_review")
            houses={k:v for k,v in data("ch_26_massing").items() if v["address"].startswith("12") and ledger.get(k,{}).get("status")=="verified_exterior" and ledger[k]["edge"]==v["edge"]}
            assert len(points)==2*len(houses)>0
            lookup={p["name"]:p for p in points}
            for k,v in houses.items():
                a,b=edge(v)
                x,z=[(i+j)/2 for i,j in zip(a,b)]
                g=v["b"]["ground_y"]
                for prefix,shift in [("front_",0),("oblique_",6)]:
                    p=lookup[prefix+k]
                    close(math.dist(p["target"],[x,g+3,z]),0)
                    X,Y,Z=p["position"]
                    close(Y,g+1.7)
                    close(math.hypot(X-x,Z-z),math.hypot(12,shift))
                    dx,dz=[(j-i)/math.dist(a,b) for i,j in zip(a,b)]
                    close(dx*(X-x)+dz*(Z-z),shift)
                    assert ((X-x)*dz-(Z-z)*dx)*((x-v["b"]["world_cx"])*dz-(z-v["b"]["world_cz"])*dx)>0
    elif key in ("n26_grade","n26_evidence","n26_road"):
        houses=data("ch_26_massing")
        if key!="n26_road":
            other=data("ch_reconstruction/street26")
            assert not houses.keys() & other.keys()
            houses.update(other)
        assert rows.keys()==houses.keys()
        if key=="n26_evidence":
            ledger=data("ch_exterior_review")
        if key=="n26_road":
            roads=[(w["id"],p[::2],q[::2]) for w in data("target_area_roads")["ways"] if not w["br"] and w["hw"] in ("residential","tertiary") for p,q in zip(w["pts"],w["pts"][1:])]
        for k,v in houses.items():
            r=rows[k]
            if key=="n26_road":
                x,z=[sum(pair)/2 for pair in zip(*edge(v))]
                best=(math.inf,)
                for wid,(a,b),(c,d) in roads:
                    dx,dz=c-a,d-b
                    t=min(1,max(0,((x-a)*dx+(z-b)*dz)/(dx*dx+dz*dz or 1)))
                    p=(a+t*dx,b+t*dz)
                    best=min(best,(math.dist((x,z),p),wid,p))
                close(r["distance_m"],best[0])
                assert r["way_id"]==best[1],k
                close(math.dist(r["nearest_xz"],best[2]),0)
                continue
            assert r["address"]==v["address"]
            if key=="n26_grade":
                close(r["spread_m"],v["b"]["ground_y"]-v["b"]["ground_y_min"])
                close(r["frontage_m"],math.dist(*edge(v)))
            else:
                e=ledger.get(k,{})
                ok=e.get("status")=="verified_exterior" and e.get("edge")==v["edge"] and all(e.get(f,"").strip() for f in ("source","match"))
                assert r["mode"]==("reviewed_front" if ok else "shell"),k
                assert r["edge"]==v["edge"] and r["listed_photos"]==len(v["photos"])
    elif key=="jp_profile":
        ways=data("jefferson_park_stairs_route")["ways"]
        assert len(rows)==len(ways)>0
        for w in ways:
            p=w["points_xyz"]
            r=rows[str(w["osm_id"])]
            assert r["kind"]==w["highway"]
            close(r["rise_m"],abs(p[-1][1]-p[0][1]))
            for name,step in [("run_m",2),("length_m",1)]:
                close(r[name],sum(math.dist(a[::step],b[::step]) for a,b in zip(p,p[1:])))
    elif key=="jp_views":
        a,b=[data("route_compare_jefferson_park"+s) for s in ("_before","")]
        assert len(rows)==len(a["points"])==len(b["points"])
        for p in a["points"]:
            q,=[v for v in b["points"] if v["name"]==p["name"]]
            r=rows[p["name"]]
            d,e=[math.dist(p[f],q[f]) for f in ("position","target")]
            close(r["eye_delta_m"],d)
            close(r["target_delta_m"],e)
            assert r["matched"] is (max(d,e,abs(p.get("fov",a["fov"])-q.get("fov",b["fov"])))<=.01)
    else:
        raise ValueError(key)

if __name__=="__main__":
    if not __debug__:
        raise RuntimeError("Enable Python assertions")
    key=sys.argv[1]
    base=Path("reports/street_review")/key
    paths=[base.with_suffix(s) for s in (".json",".svg")]
    original=[p.read_bytes() for p in paths]
    subprocess.run([sys.executable,"-B","tools/street_"+key+".py"],check=True,timeout=60)
    assert original==[p.read_bytes() for p in paths],"Outputs changed on rerun"
    check(key,read(paths[0]))
    root=ET.parse(paths[1]).getroot()
    tags=[e.tag.split("}")[-1] for e in root.iter()]
    assert tags[0]=="svg" and "viewBox" in root.attrib and tags.count("text")>=3
    assert not {"script","image","foreignObject"} & set(tags)
    assert sum(tags.count(t) for t in ("path","polygon","circle","polyline","line","rect"))>=2
    print(key,"passed data, repeatability and SVG structure checks. Visual review pending.")
