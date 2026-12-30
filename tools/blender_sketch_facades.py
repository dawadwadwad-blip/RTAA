"""Wall-local geometry for Richmond's ink-and-wash façade preview."""

import hashlib
import math


WALL_FACE = .23
RECESS = .075
INK = "#392f3b"
CREAM = "#dbc3a2"
GLAZING = "#435662"
BRICK_STUDY_WALL = "osm/way/207710041/ring/0/edge/0"


def wall_panels(wall, low, high, openings, finish):
    """Build solid wall panels around the opening envelopes, in front of the GIS shell."""
    left, right = .035, wall.length-.035
    cuts = sorted({left,right} | {max(left,min(right,u))
                                  for a,b,_,_ in openings for u in (a,b)})
    for a,b in zip(cuts,cuts[1:]):
        y = low
        centre = (a+b)/2
        holes = sorted((bottom,top) for x1,x2,bottom,top in openings if x1 < centre < x2)
        for bottom,top in holes:
            if bottom > y:
                wall.prism(a,b,y,y,bottom,.14,.18,finish)
            y = max(y,top)
        if y < high:
            wall.prism(a,b,y,y,high,.14,.18,finish)


def aperture(wall, opening, bounds, trim, accent, warehouse, wash, arch_transom=False):
    a,b,low,high = bounds
    u,w,h = (a+b)/2,b-a,high-low
    mid = (low+high)/2
    clearance = max(0,min(.12,a-.035,wall.length-.035-b))
    # Glazing and slab sit behind the wall face. The dark side planes are the drawn jambs.
    wall.surface([(a,low,RECESS),(a,low,WALL_FACE),(a,high,WALL_FACE),(a,high,RECESS)],INK)
    wall.surface([(b,low,WALL_FACE),(b,low,RECESS),(b,high,RECESS),(b,high,WALL_FACE)],INK)
    wall.surface([(a,high,WALL_FACE),(b,high,WALL_FACE),(b,high,RECESS),(a,high,RECESS)],INK)
    kind = opening["kind"]
    industrial = opening.get("pattern") == "industrial_grid"
    shop_glazing = opening.get("pattern") == "shop_glazing"
    if industrial or shop_glazing:
        trim = accent
    if kind == "loading":
        wall.box(u,mid,w,h,RECESS,.018,"#536065")
        for index in range(1,max(2,int(h/.20))):
            wall.box(u,low+index*.20,w,.013,RECESS+.013,.018,"#8a9691")
        wall.molding(a-clearance,b+clearance,[(high-.05,.225),(high-.01,.32),
                     (high+.095,.27),(high+.095,.215)],trim)
        return
    jamb = min(.054,w*.09)
    wall.box(a+jamb*.5,mid,jamb,h,RECESS+.02,.044,trim)
    wall.box(b-jamb*.5,mid,jamb,h,RECESS+.02,.044,trim)
    wall.box(u,high-.032,w,.064,RECESS+.02,.044,trim)
    if kind == "door":
        wall.box(u,mid,w-2*jamb,h,RECESS,.017,accent)
        for fraction in (.20,.59):
            centre = low+h*fraction
            wall.box(u,centre,w*.60,h*.24,RECESS+.016,.016,INK)
            wall.box(u,centre,w*.49,h*.19,RECESS+.026,.016,accent)
        wall.box(u,low+h*.87,w*.72,h*.10,RECESS+.026,.017,GLAZING)
        wall.box(u+w*.32,low+h*.48,.035,.058,RECESS+.04,.025,"#d5ad76")
        wall.molding(a-clearance,b+clearance,[(low-.11,.21),(low-.11,.40),
                     (low-.045,.40),(low-.012,.21)],trim)
        return
    wall.box(u,mid,w,h,RECESS,.018,GLAZING)
    for offset in (() if industrial else (.31,) if wash else (.18,.39)):
        # Uneven diagonal streaks on the glass sit behind the wooden sash.
        x = a+w*offset
        wall.surface([(x,low+h*.17,.086),(x+w*.07,low+h*.17,.086),
                      (x+w*.36,high-h*.09,.086),(x+w*.25,high-h*.09,.086)],
                     "#60747d" if wash else "#768993")
    rows, columns = (3, 4) if industrial else (2, 3)
    for index in range(1, rows):
        fraction = index / rows if industrial else .47
        wall.box(u,low+h*fraction,w,.038,.112,.035,trim)
    for index in range(1, columns):
        wall.box(a+w*index/columns,mid,.027,h,.113,.033,trim)
    wall.molding(a-clearance,b+clearance,[(low-.094,.22),(low-.070,.32),
                 (low+.015,.37),(low+.040,.22)],trim)
    if kind == "display" and not shop_glazing:
        if wash:
            # Curved canvas eave with an inset valance and printed cloth panels.
            section = [(high+.17,.21),(high+.044,.47),(high+.139,.47),
                       (high+.196,.434),(high+.235,.377),(high+.262,.315),(high+.273,.21)]
            wall.molding(a-clearance,b+clearance,section,accent)
            for i in (1,3,5):
                start = a+i*w/7
                wall.molding(start,start+w*.082,[(y+.003,d+.002) for y,d in section],"#a39b77")
            wall.box(u,high+.049,w+2*clearance,.045,.461,.027,INK)
            return
        # A real pitched canopy and valance with returns, inside the existing wall span.
        wall.molding(a-clearance,b+clearance,[(high+.045,.21),(high+.045,.46),
                     (high+.15,.46),(high+.29,.22)],accent)
        wall.box(u,high+.058,w+2*clearance,.025,.452,.028,trim)
    elif not warehouse and not arch_transom:
        if (wash and wall.row.get("window_head") != "flat" and opening.get("evidence") != "observed"
                and w > .65 and high > wall.grade(u)+3.5):
            radius_y = .17
            def ring(index, outer):
                angle = math.pi * index/10
                return (u+math.cos(angle)*(w/2+(.09 if outer else 0)),
                        high+math.sin(angle)*(radius_y+(.075 if outer else 0)), .269 if outer else .286)
            for i in range(10):
                wall.surface([ring(i+1,False),ring(i,False),ring(i,True),ring(i+1,True)],
                             "#bca08a" if i % 3 else trim)
            return
        # Angled stone lintel with a darker underside. Exact molding is an art estimate.
        wall.molding(a-clearance,b+clearance,[(high-.020,.22),(high+.015,.31),
                     (high+.14,.27),(high+.14,.22)],trim)


def facade_relief(wall, base, accent, mix):
    """Draw the shallow brick arches or iron balcony found in street evidence."""
    row = wall.row
    span = row["roof_m"] - sum(row["base_m"]) / 2
    for arch in row.get("relief_arches", []):
        center = arch["center"] * wall.length
        width = arch["width"] * wall.length
        spring = wall.grade(center) + arch["spring"] * span
        rise = arch["rise"] * span
        angles = [math.pi * step / 20 for step in range(21)]
        for start, end in zip(angles, angles[1:]):
            def rim(angle, band):
                return (center + (width / 2 + band) * math.cos(angle),
                        spring + (rise + band) * math.sin(angle), WALL_FACE + .03)
            wall.surface([rim(end, 0), rim(start, 0), rim(start, .115), rim(end, .115)],
                         mix(base, INK, .32))
    balcony = row.get("balcony")
    if balcony:
        left, right = [wall.length * balcony[key] for key in ("left", "right")]
        center = (left + right) / 2
        y = wall.grade(center) + span * balcony["height_fraction"]
        width = right - left
        wall.box(center, y, width, .15, .32, .29, accent)
        for height in (.24, .91):
            wall.box(center, y + height, width, .043, .437, .045, INK)
        posts = max(2, math.ceil(width / .27))
        for index in range(posts + 1):
            wall.box(left + index * width / posts, y + .53, .038, .82, .437, .045, INK)


def arched_aperture(wall, opening, bounds, trim, accent, warehouse, wash, finish):
    """Cap a rectangular opening with a recessed arched transom and masonry."""
    left, right, low, top = bounds
    centre = (left + right) / 2
    radius = (right - left) / 2
    rise = min(radius, (top - low) * .34)
    spring = top - rise
    aperture(wall, opening, (left, right, low, spring), trim, accent, warehouse, wash,
             arch_transom=True)
    angles = [math.pi * (1 - step / 12) for step in range(13)]
    curve = [(centre + radius * math.cos(angle), spring + rise * math.sin(angle)) for angle in angles]
    surround = min(.09, left - .035, wall.length - .035 - right)
    for index, ((a, y_a), (b, y_b)) in enumerate(zip(curve, curve[1:])):
        wall.surface([(a, spring, RECESS), (b, spring, RECESS), (b, y_b, RECESS), (a, y_a, RECESS)],
                     GLAZING)
        wall.surface([(a, y_a, RECESS), (b, y_b, RECESS), (b, y_b, WALL_FACE), (a, y_a, WALL_FACE)],
                     INK)
        if min(y_a, y_b) < top - .001:
            wall.surface([(a, y_a, WALL_FACE), (b, y_b, WALL_FACE), (b, top, WALL_FACE), (a, top, WALL_FACE)],
                         finish)
        if surround > 0:
            outer = [(centre + (radius + surround) * math.cos(angle),
                      spring + (rise + surround) * math.sin(angle), WALL_FACE + .045)
                     for angle in angles[index:index + 2]]
            wall.surface([(a, y_a, WALL_FACE + .045), (b, y_b, WALL_FACE + .045), *reversed(outer)], trim)


def brick_pier(wall, openings, base, mix):
    """Use actual shallow beveled bricks on the storefront's narrow pier."""
    door_left = next(a for item,(a,_,_,_) in openings if item["kind"] == "door")
    window_right = max((b for item,(_,b,_,_) in openings
                        if item["kind"] == "display" and b < door_left),default=door_left)
    left, right = window_right+.09, door_left-.09
    if right-left < .20:
        return
    grade = wall.grade((left+right)/2)
    wall.prism(left,right,grade,grade,grade+2.33,.243,.034,mix(base,INK,.36))
    for row in range(29):
        y = grade+.02+row*.078
        for column in range(-1,4):
            start = left+(column+.5*(row%2))*.213
            a,b = max(left,start)+.004,min(right,start+.213)-.004
            if b-a < .018:
                continue
            finish = mix(base,("#dec3a0","#764740","#b26d52")[(row+column*2)%3],.19)
            wall.molding(a,b,[(y,.258),(y+.006,.284),(y+.059,.284),
                         (y+.067,.266),(y+.067,.258)],finish)


def draw_wrva_entry(wall):
    """Build the concrete North 22nd entrance of the former WRVA studio."""
    concrete = "#bbbdb0/concrete"
    jamb = "#87877c"
    glass = "#39444a"
    frame = "#292a24"
    front, recess = .29, .08
    bottom = min(wall.row["base_m"]) - .35
    roof = wall.row["roof_m"]
    cursor = .035
    for item in wall.row["openings"]:
        left = item["u_m"]
        right = left + item["w_m"]
        centre = (left + right) / 2
        low = wall.grade(centre) + item["v_m"]
        high = low + item["h_m"]
        radius = min(.25, item["w_m"] * .27)
        wall.prism(cursor, left, bottom, bottom, roof, .20, .18, concrete)
        wall.prism(left, right, bottom, bottom, low, .20, .18, concrete)
        wall.prism(left, right, high, high, roof, .20, .18, concrete)
        arcs = [(radius - radius * math.sin(i * math.pi / 16),
                 radius - radius * math.cos(i * math.pi / 16)) for i in range(9)]
        rows = [(low + y, inset) for inset, y in arcs]
        rows += [(high - y, inset) for inset, y in reversed(arcs)]
        for (y0, inset0), (y1, inset1) in zip(rows, rows[1:]):
            a0, a1 = left + inset0, left + inset1
            b0, b1 = right - inset0, right - inset1
            if inset0 > .0001 or inset1 > .0001:
                wall.surface([(left,y0,front),(a0,y0,front),(a1,y1,front),(left,y1,front)],concrete)
                wall.surface([(b0,y0,front),(right,y0,front),(right,y1,front),(b1,y1,front)],concrete)
            wall.surface([(a0,y0,recess),(a0,y0,front),(a1,y1,front),(a1,y1,recess)],jamb)
            wall.surface([(b0,y0,front),(b0,y0,recess),(b1,y1,recess),(b1,y1,front)],jamb)
            wall.surface([(a0,y0,recess),(b0,y0,recess),(b1,y1,recess),(a1,y1,recess)],glass)
        wall.surface([(left+radius,low,recess),(right-radius,low,recess),
                      (right-radius,low,front),(left+radius,low,front)],jamb)
        wall.surface([(left+radius,high,front),(right-radius,high,front),
                      (right-radius,high,recess),(left+radius,high,recess)],jamb)
        if item["kind"] == "door":
            for fraction in (.22,.50,.78):
                wall.box(left + item["w_m"]*fraction, (low+high)/2, .052, high-low-.18, .11, .035, frame)
            wall.box(centre, high-.63, item["w_m"]-.11, .055, .11, .035, frame)
            wall.box(centre, low+1.02, .62, .047, .135, .034, "#aaa69a")
            sidewalk = wall.grade(centre)
            rise = (low - sidewalk) / 5
            width = item["w_m"] + 1.6
            for step in range(5):
                depth = 1.22 - step*.205
                wall.box(centre, sidewalk+(step+0.5)*rise, width, rise,
                         front+depth, depth*2, ("#8e8d81/concrete", "#a5a495/concrete")[step%2])
            wall.molding(centre-.027,centre+.027,
                         [(sidewalk+.93,2.64),(sidewalk+.99,2.64),(low+.98,.57),(low+.92,.57)],frame)
            for depth, grade in ((2.53,sidewalk),(.63,low)):
                wall.box(centre, grade+.46, .052, .92, depth, .052, frame)
        cursor = right
    wall.prism(cursor, wall.length-.035, bottom, bottom, roof, .20, .18, concrete)
    wall.box(wall.length/2, roof-.055, wall.length-.05, .11, .215, .20, "#a8aa9e/concrete")


def column(wall, centre, depth, bottom, top, radius, color):
    for index in range(12):
        a, b = [index*math.tau/12, (index+1)*math.tau/12]
        ua, ub = centre+radius*math.cos(a), centre+radius*math.cos(b)
        da, db = depth+radius*math.sin(a), depth+radius*math.sin(b)
        wall.surface([(ub,bottom,db),(ua,bottom,da),(ua,top,da),(ub,top,db)],color)


def entry_portico(wall, door, style):
    """Model the landing, stair and roof for a reference-matched entrance."""
    a, b, low, high = door
    centre = (a+b)/2
    half_span = min(1.30, centre-.065, wall.length-centre-.065)
    left, right = centre-half_span, centre+half_span
    front = style["projection_m"]
    ground = wall.grade(centre)
    steps = math.ceil((low-ground)/.185)
    tread = .275
    base_color = "#8e8175/concrete"
    trim = "#ded2b7"
    wall.prism(left, right, ground-.12, ground-.12, low, front/2, front, base_color)
    stair_width = min(b-a+.45, half_span*1.78)
    for index in range(steps):
        top = ground+(low-ground)*(index+1)/steps
        depth = (steps-index)*tread
        wall.prism(centre-stair_width/2, centre+stair_width/2, ground-.15, ground-.15,
                   top, front+depth/2, depth, base_color)
    ceiling = high+.26
    wall.box(centre, ceiling, 2*half_span, .24, front/2, front, trim)
    wall.box(centre, ceiling+.16, 2*half_span+.07, .085, front/2, front+.12, "#c4aa89")
    for u in (left+.19, right-.19):
        depths = (front-.19, .36) if style.get("pediment") else (front-.19,)
        for depth in depths:
            column(wall,u,depth,low,ceiling,.079,trim)
            for height in (low+.057, ceiling-.147):
                wall.box(u,height,.205,.092,depth,.205,"#f0dfbd")
        rail = centre + math.copysign(stair_width*.50, u-centre)
        wall.molding(rail-.024, rail+.024, [(low+.86,front-.07),
                     (low+.91,front-.07),(ground+.91,front+steps*tread),
                     (ground+.86,front+steps*tread)], "#45413f")
        for index in range(0,steps,2):
            floor = ground+(low-ground)*(index+1)/steps
            wall.box(rail, floor+.40, .038, .80, front+(steps-index)*tread-.04, .038, "#45413f")
    if style.get("pediment"):
        peak = ceiling+.64
        wall.surface([(left,ceiling+.22,front),(centre,peak,front),
                      (right,ceiling+.22,front)],trim)
        roof = "#64504c"
        wall.surface([(left-.08,ceiling+.23,.09),(centre,peak+.05,.09),
                      (centre,peak+.05,front+.08),(left-.08,ceiling+.23,front+.08)],roof)
        wall.surface([(centre,peak+.05,.09),(right+.08,ceiling+.23,.09),
                      (right+.08,ceiling+.23,front+.08),(centre,peak+.05,front+.08)],roof)


def projecting_bay(wall, specification, brick, trim):
    """Build the projecting three visible facets of an octagonal bay."""
    centre = specification["centre"]*wall.length
    half = min(1.55, centre-.075, wall.length-centre-.075)
    outline = [(centre-half,.22),(centre-half*.52,.96),
               (centre+half*.52,.96),(centre+half,.22)]
    ground = wall.grade(centre)
    eave = wall.row["roof_m"]-.19
    peak = specification["peak_y"]
    for (a,d0),(b,d1) in zip(outline,outline[1:]):
        def band(low, high, color, offset=0, begin=0, end=1):
            left,right = a+(b-a)*begin,a+(b-a)*end
            near,far = d0+(d1-d0)*begin+offset,d0+(d1-d0)*end+offset
            wall.surface([(left,low,near),(right,low,far),
                          (right,high,far),(left,high,near)],color)

        band(ground-.34,eave,brick+"/brick")
        for bottom in (ground+1.32, eave-2.12):
            top = bottom+1.42
            band(bottom-.04,top+.045,trim,.026,.10,.90)
            band(bottom,top,"#485d69",.038,.16,.84)
            band(bottom+.09,top-.07,"#596d73",.043,.19,.26)
            band(bottom+.65,bottom+.70,trim,.049,.15,.85)
            band(bottom,top,trim,.048,.48,.52)
            band(bottom-.075,bottom+.015,trim,.046,.074,.926)
        band(eave-.14,eave+.04,trim,.048)
        wall.surface([(a,eave+.04,d0),(b,eave+.04,d1),(centre,peak,.28)],"#6f5457")


def draw(wall, mix, wash=False):
    if (wall.row["wall_id"] == "osm/way/371544516/ring/0/edge/2"
            and wall.row.get("evidence") == "photo_guided_estimate"
            and abs(wall.row["roof_m"] - 31.864) < .02):
        return north_21_entry(wall)
    row = wall.row
    if row.get("facade_design") == "wrva_entry":
        draw_wrva_entry(wall)
        return
    roof = row["roof_m"]
    ground = max(row["base_m"])
    length = wall.length
    family = row["family"]
    warehouse = family == "warehouse"
    dressed = family in {"rowhouse","storefront","frame"}
    seed = int(hashlib.sha256(row["building_id"].encode()).hexdigest()[:8],16)
    palette = ("#ad7a67","#b48268","#bd9d80","#89676d") if wash else (
        "#a75e50","#bb8366","#b58768","#a16663")
    base = row["finish"]
    if row["evidence"] == "procedural" and dressed:
        base = mix(base,palette[seed%4],.65)
    trim = mix(CREAM,base,.36 if warehouse else .20)
    accent = row.get("accent_hex") or (("#4e6767","#75514e","#595a72","#746047")[seed%4] if wash else (
        "#426b61","#9b5148","#5a627a","#806645")[seed%4])
    material = "block" if warehouse else "siding" if family == "frame" else "brick"
    openings = []
    registered = []
    for item in row["openings"]:
        left = max(.035,item["u_m"])
        right = min(length-.035,item["u_m"]+item["w_m"])
        if right-left < .12:
            continue
        sill = wall.grade((left+right)/2) + item["v_m"]
        bounds = left,right,sill,sill+item["h_m"]
        openings.append(bounds)
        registered.append((item,bounds))
    base_elevation = min(row["base_m"])-.40
    surface = row.get("wall_surface", material)
    finish = base if surface == "plain" else base + "/" + surface
    wall_panels(wall,base_elevation,roof-.028,openings,finish)
    coping = row.get("coping",mix(base,INK,.20) if warehouse else trim)
    projection = .34 if warehouse else .43
    steps = row.get("parapet_steps")
    if steps:
        left = .035
        for fraction, rise in steps:
            right = min(length - .035, length * fraction)
            wall.prism(left, right, roof - .028, roof - .028, roof + rise, .14, .18, finish)
            wall.box((left + right) / 2, roof + rise, right - left, .10, .14, .25, mix(base, INK, .68))
            left = right
    else:
        wall.molding(.035,length-.035,[(roof-.38,.22),(roof-.32,projection-.07),
                     (roof-.15,projection-.07),(roof-.09,projection),
                     (roof+.045,projection),(roof+.045,.16)],coping)
    if dressed and row.get("cornice") != "plain":
        bays = max(2,int(length/.68))
        for index in range(1,bays):
            u = length*index/bays
            wall.molding(u-.06,u+.06,[(roof-.51,.225),(roof-.42,.33),
                         (roof-.28,.37),(roof-.28,.225)],trim)
        for u in (.13,length-.13) if not wash else ():
            # Corner trim catches the silhouette at the turn of a terraced frontage.
            wall.box(u,(ground+roof)/2,.14,roof-ground-.82,.24,.044,mix(trim,base,.42))
            for course in range(math.floor((roof-ground-.88)/.43)):
                wall.box(u,ground+.52+course*.43,.21,.17,.268,.075,trim)
    for item,bounds in registered:
        if item.get("head") == "round_arch":
            arched_aperture(wall,item,bounds,trim,accent,warehouse,wash,finish)
        else:
            aperture(wall,item,bounds,trim,accent,warehouse,wash)
        if item["kind"] == "door" and "portico" in row:
            entry_portico(wall,bounds,row["portico"])
    facade_relief(wall, base, accent, mix)
    if "projecting_bay" in row:
        projecting_bay(wall,row["projecting_bay"],base,trim)
    if row["wall_id"] == BRICK_STUDY_WALL and {item["kind"] for item,_ in registered} >= {"door","display"}:
        brick_pier(wall,registered,base,mix)


def north_21_entry(wall):
    """RichmondVA 1194893784941455 and 474242511651195. Dimensions in metres."""
    opening, = wall.row["openings"]
    a = opening["u_m"]
    b = a + opening["w_m"]
    u = (a+b)/2
    base = wall.grade(u)
    sill = base + opening["v_m"]
    head = sill + opening["h_m"]
    top = wall.row["roof_m"]
    width = wall.length
    blue, pale = "#35b8d0", "#edece4"
    # A shallow false reveal keeps the dark inner leaf clear of the existing shell.
    wall.box(u, (head+sill)/2, b-a, head-sill, .024, .038, "#263141")
    wall.box(u, sill+1.02, 1.02, 2.04, .055, .048, "#425062")
    wall.box(u, sill+1.45, .86, .83, .087, .022, "#202c38")
    for x in [a,b]:
        wall.box(x,(head+sill)/2,.092,head-sill,.222,.41,"#314657")
    wall.box(u,head-.04,b-a,.085,.22,.4,"#233342")
    for j in range(2):
        wall.box(u,sill-.075-j*.15,b-a,.15,.37+j*.155,.68+j*.31,blue)
    for left,right,y0,y1,color,grout in [
        (0,a,base-.35,head,blue,"#308fa6"),(b,width,base-.35,head,blue,"#308fa6"),
        (0,width,head,head+.18,blue,"#308fa6"),(0,width,head+.18,top,pale,"#b8bab7")]:
        wall.box((left+right)/2,(y0+y1)/2,right-left,y1-y0,.215,.39,grout)
        courses = max(1,round((y1-y0)/.21))
        columns = max(1,round((right-left)/.42))
        for j in range(courses):
            h=(y1-y0)/courses
            w=(right-left)/columns
            for i in range(columns):
                wall.box(left+(i+.5)*w,y0+(j+.5)*h,w-.011,h-.012,.417,.025,color)
    wall.box(width/2,top-.035,width,.085,.20,.53,"#bcbebd")
