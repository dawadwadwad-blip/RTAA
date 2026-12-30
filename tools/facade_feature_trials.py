"""Measure window-edge refinement and cross-view correspondence on reviewed sources."""
import cv2
import numpy as np
from PIL import Image
from scipy.optimize import linear_sum_assignment

from facade_area import ROOT,OUT,read,write
from fit_facade_openings import ANNOTATIONS


# Hand-read outer frame widths in the original crops, held out of edge finding.
WIDTHS = {"3788059554801533": {0:76,1:78,2:77,3:80,5:74,6:78},
          "1970510093416374": {0:81,1:82,2:82,3:84,5:69,6:72},
          "1224731928777903": {0:30,1:36,2:43,3:47,4:54}}


def adjust(box,gray):
    x0,y0,x1,y1=box
    gx=np.abs(cv2.Sobel(gray,cv2.CV_32F,1,0))
    gy=np.abs(cv2.Sobel(gray,cv2.CV_32F,0,1))
    def edge(signal,center,size):
        radius=max(2,int(size*0.12))
        lo=max(0,round(center)-radius)
        hi=min(len(signal),round(center)+radius+1)
        return lo+int(np.argmax(signal[lo:hi])) if hi>lo else center
    h,w=gray.shape
    xlo,xhi=max(0,int(x0+(x1-x0)*0.15)),min(w,int(x1-(x1-x0)*0.15)+1)
    ylo,yhi=max(0,int(y0+(y1-y0)*0.15)),min(h,int(y1-(y1-y0)*0.15)+1)
    sx=np.mean(gx[ylo:yhi,:],axis=0)
    sy=np.mean(gy[:,xlo:xhi],axis=1)
    return np.array([edge(sx,x0,x1-x0),edge(sy,y0,y1-y0),edge(sx,x1,x1-x0),edge(sy,y1,y1-y0)])


def run():
    batch=OUT/"ten-building-batch"
    records={r["building_id"]:r for r in read(OUT/"openfacades-report.json")["buildings"]}
    rows=read(batch/"rectified-evaluation/report.json")
    errors=[]
    locations={}
    for row in rows:
        pid=row["source_id"]
        view=next(v for v in records[row["building_id"]]["views"] if str(v["pid"])==pid)
        with Image.open(ROOT/view["path"]) as raw:
            gray=np.array(raw.convert("L"))
        anchors=np.array(ANNOTATIONS[row["building_id"].split("/")[-1]]["sources"][pid])
        for matched in row["raw"]["matches"]:
            i=matched["reference"]
            if i not in WIDTHS.get(pid,{}):
                continue
            before=np.array(matched["box"])
            after=adjust(before,gray)
            result={"pid":pid,"reference":i}
            for name,box in (("detector",before),("edge",after)):
                result[name]={"center_error_px":float(np.linalg.norm((box[:2]+box[2:])/2-anchors[i])),
                              "width_error_px":abs(float(box[2]-box[0])-WIDTHS[pid][i])}
            errors.append(result)
        points=[]
        for matched in row["rectified"]["matches"]:
            box=np.array(matched["box"])
            xy=(box[:2]+box[2:])/2/np.array(row["raster_wh"])*[row["width_m"],row["height_m"]]
            points.append((matched["reference"],xy))
        locations[pid]=points
    left=locations["3788059554801533"]
    right=locations["1970510093416374"]
    distances=np.array([[np.linalg.norm(a-b) for _,b in right] for _,a in left])
    pairs=[]
    for i,j in zip(*linear_sum_assignment(distances)):
        margin=sorted(distances[i])[1]-distances[i,j]
        pairs.append(dict(first=left[i][0],second=right[j][0],distance_m=float(distances[i,j]),
                          margin_m=float(margin),accepted=bool(distances[i,j]<0.8 and margin>0.3)))
    medians={name:{metric:float(np.median([r[name][metric] for r in errors])) for metric in
                    ("center_error_px","width_error_px")} for name in ("detector","edge")}
    write(batch/"feature-trials.json",{"individual":errors,"median_errors":medians,"matched_blue":pairs,
          "unpaired_in_second_view":[idx for idx,_ in right if idx not in [p["second"] for p in pairs]],
          "metal_independent_view_count":1})
    print(medians,pairs)


if __name__=="__main__":
    run()
