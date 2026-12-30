"""Render the measured roof against saved street and elevated controls."""
import argparse

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
from shapely.geometry import shape

from build_facades import capture
from facade_area import OUT, ROOT, read
from facade_batch_delivery import sheet

DEST = OUT/"roof-evidence"
PLAN = ROOT/"godot/station_trial/assets/church_hill_facades/visual_roofs.json"
VIEWS = ROOT/"data/church_hill_roof_views.json"


def roof_plot(addition):
    key = addition["building_id"]
    report = read(DEST/"roof-report.json")
    evidence = next(row for row in report["buildings"] if row["building_id"]==key)
    building = next(row for row in read(OUT/"buildings.json") if row["id"]==key)
    bounds = np.asarray(shape(building["footprint_xz"]).exterior.coords)
    sector = np.asarray(addition["boundary_xz"]+[addition["boundary_xz"][0]])
    samples = np.asarray(evidence["registered_cells_xzy_m"])
    fig,(map_ax,band_ax)=plt.subplots(1,2,figsize=(11.5,4.55),layout="constrained")
    dots=map_ax.scatter(samples[:,0],samples[:,1],c=samples[:,2],s=8,cmap="viridis",vmin=34,vmax=42)
    map_ax.plot(bounds[:,0],bounds[:,1],color="#44444c",linewidth=1,label="Mapped perimeter")
    map_ax.plot(sector[:,0],sector[:,1],color="#c42d38",linewidth=2,label="Measured front sector")
    map_ax.set(xlabel="East in game coordinates (m)",ylabel="South in game coordinates (m)",title="Class-6 roof cells")
    map_ax.set_aspect("equal")
    map_ax.invert_yaxis()
    map_ax.legend(loc="upper left",fontsize=7)
    fig.colorbar(dots,ax=map_ax,label="Elevation in game (m)")
    for wid in addition["front_wall_ids"]:
        bands = evidence["wall_depth_bands"][wid]
        x = [np.mean(row["depth_m"]) for row in bands]
        center = [row["registered_median_m"] for row in bands]
        spread = [[max(0,round(row["median_m"]-row["p10_m"],3)) for row in bands],
                  [max(0,round(row["p90_m"]-row["median_m"],3)) for row in bands]]
        band_ax.errorbar(x,center,yerr=spread,marker="o",capsize=2,
                         label="Front edge "+wid.rsplit("/",1)[-1])
    band_ax.axhline(addition["prior_roof_m"],color="#676767",linestyle="--",label="Prior shell roof")
    band_ax.axhline(addition["roof_m"],color="#c42d38",linestyle=":",label="Fitted front roof")
    band_ax.set(xlabel="Depth behind wall (m)",ylabel="Elevation in game (m)",title="Roof bands behind the two fronts")
    band_ax.legend(fontsize=8)
    band_ax.grid(alpha=.22)
    fig.savefig(DEST/"commercial-roof-survey.png",dpi=155)
    plt.close(fig)


def run(render):
    addition, = read(PLAN)["additions"]
    roof_plot(addition)
    views = read(VIEWS)
    if render:
        capture("hybrid","roof-evidence/after",VIEWS)
        capture("photographic","roof-evidence/photo",VIEWS)
    if not (DEST/"after/render-report.json").is_file():
        return
    pairs = [[(v["name"]+" | prior",DEST/"before"/(v["name"]+".png")),
              ("Measured Hybrid",DEST/"after"/(v["name"]+".png"))] for v in views]
    if all(prior.is_file() and current.is_file() for ((_, prior),(_, current)) in pairs):
        sheet(pairs,DEST/"matched-roof-comparison.jpg")
    corner_views = [name for name in (v["name"] for v in views) if name.startswith("commerce-corner")]
    image_dir = OUT/"openfacades"
    source_names = ["osm_way_207771778_0.jpg","osm_way_207771778_1.jpg"]
    sheet([[("Original street reference",image_dir/source),
            ("Photo mode",DEST/"photo"/(v+".png")),("Measured Hybrid",DEST/"after"/(v+".png"))]
           for source,v in zip(source_names,corner_views,strict=True)],DEST/"commercial-source-comparison.jpg")


def short_roof_review(render):
    destination = OUT/"short-roofs"
    views_path = ROOT/"data/church_hill_short_roof_views.json"
    views = read(views_path)
    if render:
        capture("hybrid","short-roofs/after",views_path)
        capture("procedural","short-roofs/procedural",views_path)
    pairs = [[(view["name"]+" | prior",destination/"before"/(view["name"]+".png")),
              ("Measured Hybrid",destination/"after"/(view["name"]+".png"))] for view in views]
    if all(prior.is_file() and updated.is_file() for ((_,prior),(_,updated)) in pairs):
        sheet(pairs,destination/"matched-comparison.jpg")
    sources = [
        ("WRVA | tree-obscured", "osm_way_365615576_1.jpg", "wrva-street"),
        ("Painted storefront", "osm_way_371544517_0.jpg", "painted-storefront-street"),
    ]
    sheet([[(label,OUT/"openfacades"/source),("Procedural",destination/"procedural"/(view+".png")),
            ("Measured Hybrid",destination/"after"/(view+".png"))]
           for label,source,view in sources],destination/"street-comparison.jpg")


def blue_roof_review(render):
    destination = OUT/"blue-roof"
    views_path = ROOT/"data/church_hill_blue_roof_views.json"
    if render:
        capture("hybrid","blue-roof/after",views_path)
    views = read(views_path)
    pairs = [[(view["name"]+" | prior",destination/"before"/(view["name"]+".png")),
              ("Measured Hybrid",destination/"after"/(view["name"]+".png"))] for view in views]
    if all(path.is_file() for pair in pairs for _,path in pair):
        sheet(pairs,destination/"matched-comparison.jpg")
    sources = [("blue-side--1","osm_way_746447658_1.jpg"),("blue-side-1","osm_way_746447658_0.jpg")]
    sheet([[("Mapillary street crop",OUT/"openfacades"/source),
            ("Prior Hybrid",destination/"before"/(view+".png")),
            ("Measured Hybrid",destination/"after"/(view+".png"))]
           for view,source in sources],destination/"street-comparison.jpg")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--render",action="store_true")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--blue-roof",action="store_true",help="Review the four blue-house roof sections")
    mode.add_argument("--short-roofs",action="store_true",help="Review the two lower roof replacements")
    args = parser.parse_args()
    review = blue_roof_review if args.blue_roof else short_roof_review if args.short_roofs else run
    review(args.render)
