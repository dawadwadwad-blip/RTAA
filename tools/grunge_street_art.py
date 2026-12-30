"""Generate original wheatpaste art for two reviewed blank wall intervals."""

from random import Random

from PIL import Image, ImageChops, ImageDraw, ImageFont

from tools.facade_pilot import common


SIZE = (480, 570)
SITES = (
    ("osm/way/207710041/ring/0/edge/0", 3.76, 1.48, .306, .65, .77, "repair"),
    ("osm/way/207710033/ring/0/edge/0", 3.75, 1.41, .247, 1.04, 1.24, "after-hours"),
)


def paper(fill, bounds, rng):
    left, top, right, bottom = bounds
    points = [(x, top+rng.randint(-8,7)) for x in range(left,right,18)]
    points += [(right+rng.randint(-7,8), y) for y in range(top,bottom,22)]
    points += [(x, bottom+rng.randint(-11,7)) for x in range(right,left,-12)]
    points += [(left+rng.randint(-7,7), y) for y in range(bottom,top,-17)]
    mask = Image.new("L",SIZE)
    marks = ImageDraw.Draw(mask)
    marks.polygon(points,fill=255)
    for _ in range(95):
        x,y = rng.randrange(left,right),rng.randrange(top,bottom)
        marks.line((x,y,x+rng.randrange(1,13),y+rng.randrange(-2,4)),fill=rng.choice((0,52,154)),width=2)
    layer = Image.new("RGBA",SIZE,fill)
    layer.putalpha(mask)
    return layer


def collage(variant):
    rng = Random(23 if variant == "repair" else 51)
    base = paper("#ad9c79",(28,106,451,535),rng)
    middle = paper("#706b5a",(44,43,393,497),rng)
    if variant == "repair":
        top = paper("#d8c6a3",(92,63,449,494),rng)
        accent, ink = "#8f4e47","#403a39"
        heading, subline = ("SIDEWALK","REPAIR"), "RVA  /  NORTH 18TH"
    else:
        top = paper("#8d8670",(67,60,439,482),rng)
        accent, ink = "#343f48","#f1d9a1"
        heading, subline = ("AFTER","HOURS"), "SHOCKOE  /  ALL AGES"
    alpha = top.getchannel("A")
    layer = Image.new("RGBA",SIZE)
    mark = ImageDraw.Draw(layer)
    x = 108 if variant == "repair" else 91
    mark.rectangle((x,97,421,136),fill=accent)
    mark.text((x+14,100),subline,font=ImageFont.load_default(size=21),fill="#eee0ac")
    for index, line in enumerate(heading):
        mark.text((x,166+index*85),line,font=ImageFont.load_default(size=65),fill=ink,stroke_width=1)
    mark.polygon([(x,391),(x+216,391),(x+198,363),(x+280,407),(x+198,450),
                  (x+213,421),(x,421)],fill=accent)
    layer.putalpha(ImageChops.multiply(layer.getchannel("A"),alpha))
    return Image.alpha_composite(Image.alpha_composite(base,middle),Image.alpha_composite(top,layer))


def build_posters(out, profiles):
    by_wall = {row["wall_id"]:row for row in profiles}
    result = []
    for wall_id,u,v,depth,width,height,variant in SITES:
        row = by_wall.get(wall_id)
        if row is None:
            continue
        if u-width/2 <= 0 or u+width/2 >= row["wall_length_m"] or any(
                u-width/2 < opening["u_m"]+opening["w_m"] and u+width/2 > opening["u_m"]
                and v-height/2 < opening["v_m"]+opening["h_m"] and v+height/2 > opening["v_m"]
                for opening in row["openings"]):
            continue
        folder = out/"paper"
        folder.mkdir(exist_ok=True)
        target = folder/(variant+".png")
        collage(variant).save(target)
        fraction = u/row["wall_length_m"]
        nx,nz = row["outward_xz"]
        a,b = row["wall_a_xz"],row["wall_b_xz"]
        grade = common.wall_base({"base_m":row["base_m"]},fraction)
        result.append({"file":target.relative_to(out).as_posix(),"sha256":common.sha(target),
                       "position":[a[0]+fraction*(b[0]-a[0])+nx*depth,grade+v,
                                   a[1]+fraction*(b[1]-a[1])+nz*depth],
                       "normal":[nx,nz],"size":[width,height],"wall_id":wall_id})
    return result
