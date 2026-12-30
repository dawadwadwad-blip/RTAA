"""Blender background entry point for the Richmond facade tile builder."""

from collections import defaultdict
import hashlib
import json
import math
from pathlib import Path
import sys

import bpy

sys.path.insert(0, str(Path(__file__).resolve().parent))
import blender_sketch_facades


TRIM = "#dfccac"
STONE = "#a79b89"
GLASS = "#53636b"
DOOR = "#395a52"
INK = "#473344"
PAPER = "#e6ccb2"
BOX_FACES = [(0,3,2,1),(4,5,6,7),(0,1,5,4),(1,2,6,5),(2,3,7,6),(3,0,4,7)]


def linear(channel):
    return channel/12.92 if channel <= .04045 else ((channel+.055)/1.055)**2.4


def mix_finish(base, tint, amount):
    channels = [round(int(base[i:i+2],16)*(1-amount) + int(tint[i:i+2],16)*amount)
                for i in (1,3,5)]
    return "#" + "".join(f"{channel:02x}" for channel in channels)


def material():
    result = bpy.data.materials.new("RichmondFacadeMatte")
    result.diffuse_color = (1,1,1,1)
    result.use_nodes = True
    shader = result.node_tree.nodes.get("Principled BSDF")
    vertex_colour = result.node_tree.nodes.new("ShaderNodeVertexColor")
    vertex_colour.layer_name = "FacadeColor"
    result.node_tree.links.new(vertex_colour.outputs["Color"],shader.inputs["Base Color"])
    shader.inputs["Roughness"].default_value = .86
    return result


class Wall:
    def __init__(self,row,parts):
        self.row = row
        self.parts = parts
        self.length = row["wall_length_m"]
        self.ax,self.az = row["wall_a_xz"]
        bx,bz = row["wall_b_xz"]
        self.tx,self.tz = (bx-self.ax)/self.length,(bz-self.az)/self.length
        self.nx,self.nz = row["outward_xz"]
        # Wall-local (u, outward, elevation) to Blender world (east, north, up).
        self.flip = self.tz*self.nx-self.tx*self.nz < 0

    def point(self,u,height,depth):
        return self.ax+self.tx*u+self.nx*depth, -(self.az+self.tz*u+self.nz*depth), height

    def grade(self,u):
        a,b = self.row["base_m"]
        return a+(b-a)*u/self.length

    def prism(self,left,right,bottom_a,bottom_b,top,depth,thickness,finish):
        vertices,faces = self.parts[finish]
        start = len(vertices)
        for z in (depth-thickness/2,depth+thickness/2):
            vertices.extend([self.point(left,bottom_a,z),self.point(right,bottom_b,z),
                             self.point(right,top,z),self.point(left,top,z)])
        # BOX_FACES are oriented for (u,height,depth) and Blender's handedness.
        for indices in BOX_FACES:
            face = tuple(start+i for i in indices)
            faces.append(face if self.flip else face[::-1])

    def box(self,u,y,w,h,depth,thickness,finish):
        self.prism(u-w/2,u+w/2,y-h/2,y-h/2,y+h/2,depth,thickness,finish)

    def surface(self, points, finish):
        vertices,faces = self.parts[finish]
        start = len(vertices)
        vertices.extend(self.point(*point) for point in points)
        face = tuple(range(start,start+len(points)))
        faces.append(face if self.flip else face[::-1])

    def molding(self,left,right,section,finish):
        """Extrude a height/depth profile from left to right."""
        for (y,d),(next_y,next_d) in zip(section,section[1:]+section[:1]):
            self.surface([(left,y,d),(right,y,d),(right,next_y,next_d),(left,next_y,next_d)],finish)
        self.surface([(left,y,d) for y,d in section],finish)
        self.surface([(right,y,d) for y,d in reversed(section)],finish)

    def stroke(self,left,bottom,width,height,finish):
        vertices,faces = self.parts[finish]
        start = len(vertices)
        vertices.extend((self.point(left,bottom,.045), self.point(left+width,bottom,.045),
                         self.point(left+width,bottom+height,.045), self.point(left,bottom+height,.045)))
        faces.append(tuple(start+i for i in ((0,1,2,3) if self.flip else (3,2,1,0))))

    def illustrated(self):
        row = self.row
        family = row["family"]
        roof = row["roof_m"]
        grade = max(row["base_m"])
        centre = self.length/2
        seed = int(hashlib.sha256(row["building_id"].encode()).hexdigest()[:8],16)
        base = row["finish"]
        accent = row.get("accent_hex", ("#376d67","#a14343","#5f648a","#846546")[seed % 4])
        if row["evidence"] == "procedural" and family in {"rowhouse","storefront"}:
            base = mix_finish(base,("#b75648","#c69762","#cfac8b","#9b6867")[seed % 4],.48)
        shade = mix_finish(base,INK,.20)
        light = mix_finish(base,PAPER,.42)
        coping = row.get("coping",shade if family == "warehouse" else PAPER)
        self.prism(.045,self.length-.045,self.grade(.045)-.45,self.grade(self.length-.045)-.45,
                   roof-.025,.025,.035,base)
        self.prism(.06,self.length-.06,self.grade(.06)-.10,self.grade(self.length-.06)-.10,
                   grade+.32,.056,.036,shade)
        self.box(centre,grade+.32,self.length-.12,.07,.077,.08,light)
        self.box(centre,roof-.31,self.length-.12,.055,.08,.10,shade)
        self.box(centre,roof-.19,self.length-.08,.14,.09,.18,coping)
        self.box(centre,roof-.087,self.length-.07,.06,.12,.21,mix_finish(coping,PAPER,.25))
        if family in {"rowhouse","storefront"}:
            bays = max(2,int(self.length/.52))
            for index in range(1,bays):
                self.box(index*self.length/bays,roof-.39,.11,.13,.09,.12,PAPER)
        self.masonry_ink(grade,roof,seed,shade,light)
        for opening in row["openings"]:
            self.illustrated_opening(opening,accent,shade)

    def masonry_ink(self,grade,roof,seed,shade,light):
        family = self.row["family"]
        # Short strokes suggest the bond, with blank areas between them.
        course = {"frame":.32,"warehouse":.44}.get(family,.27)
        span = {"frame":1.55,"warehouse":.92}.get(family,.64)
        for course_index in range(int((roof-grade-.9)/course)):
            y = grade+.44+course_index*course
            for brick in range(int(self.length/span)+1):
                u = .12+(brick+.5*(course_index % 2))*span
                if u+span+.12 > self.length or (brick*5+course_index*3+seed) % 7 > 2:
                    continue
                self.stroke(u,y,span*.87,.022,shade)
                if family != "frame":
                    self.stroke(u,y,.022,course*.43,shade)
                if (seed+brick+course_index) % 5 == 0:
                    self.stroke(u+.045,y+.055,span*.43,.025,light)

    def illustrated_opening(self,opening,accent,wall_shadow):
        w,h = opening["w_m"],opening["h_m"]
        u = opening["u_m"]+w/2
        floor = self.grade(u)+opening["v_m"]
        y = floor+h/2
        kind = opening["kind"]
        margin = min(.24, opening["u_m"], self.length-opening["u_m"]-w)
        self.box(u,y,w+margin*2,h+.10,.081,.068,INK)
        if kind == "loading":
            self.box(u,y,w,h,.125,.040,"#52696b")
            for fraction in (.14,.30,.46,.62,.78,.94):
                self.box(u,floor+h*fraction,w-.10,.037,.150,.018,"#91a39a")
            self.box(u,floor+h+.095,w+margin*2,.13,.12,.15,wall_shadow)
            return
        if kind == "door":
            self.box(u,y,w,h,.125,.042,accent)
            self.box(u,floor+h*.58,w*.67,h*.62,.157,.04,INK)
            self.box(u,floor+h*.58,w*.54,h*.52,.181,.035,"#687d83")
            self.box(u+w*.36,floor+h*.41,.05,.08,.18,.045,PAPER)
            self.box(u,floor+.01,w+margin*2,.11,.13,.23,PAPER)
            return
        self.box(u,y,w+margin,h+.013,.122,.040,PAPER)
        self.box(u,y,w*.86,h*.90,.153,.030,"#485163")
        self.box(u,floor+h*.69,w*.76,h*.34,.174,.024,"#768e96")
        self.box(u,floor+h*.55,w*.92,.048,.190,.032,INK)
        if w > .55:
            self.box(u,y,.047,h*.92,.190,.032,PAPER)
        self.box(u,floor-.035,w+margin*2,.07,.15,.19,PAPER)
        if kind == "display":
            self.box(u,floor+h+.09,w+margin*2,.17,.19,.33,accent)
            self.box(u,floor+h+.015,w+margin*2,.046,.32,.11,INK)
        elif self.row["family"] != "warehouse":
            self.box(u,floor+h+.065,w+margin*2,.10,.13,.15,"#efe0c0")

    def build(self):
        row = self.row
        roof = row["roof_m"]
        # Stop inside the existing shell corner and keep decorative thickness visual only.
        inset = .045
        self.prism(inset,self.length-inset,self.grade(inset)-.45,
                   self.grade(self.length-inset)-.45,roof-.025,.025,.035,row["finish"])
        self.box(self.length/2,roof-.12,self.length-.06,.17,.07,.17,
                 row.get("coping",row["finish"] if row["family"]=="warehouse" else TRIM))
        if row["family"] == "rowhouse":
            self.box(self.length/2,roof-.37,self.length-.12,.07,.06,.09,STONE)
        for opening in row["openings"]:
            w,h = opening["w_m"],opening["h_m"]
            u = opening["u_m"]+w/2
            floor = self.grade(u)+opening["v_m"]
            y = floor+h/2
            kind = opening["kind"]
            if kind == "loading":
                self.box(u,y,w+.16,h+.10,.08,.10,STONE)
                self.box(u,y,w,h,.139,.038,"#494f4c")
                for fraction in (.2,.4,.6,.8):
                    self.box(u,floor+h*fraction,w,.04,.16,.02,"#636863")
                continue
            door = kind == "door"
            self.box(u,y,w+.12,h+.09,.074,.08,TRIM)
            self.box(u,y,w,h,.119,.032,DOOR if door else GLASS)
            if door:
                self.box(u,floor+.04,w+.20,.12,.16,.30,STONE)
                self.box(u+w*.33,y-.13,.05,.075,.15,.035,TRIM)
            else:
                self.box(u,floor-.012,w+.22,.09,.13,.17,STONE)
                if kind == "display":
                    self.box(u,floor+h*.78,w,.055,.15,.035,TRIM)
                    self.box(u,y,.06,h,.15,.035,TRIM)
                    continue
                if row["family"] in {"rowhouse","storefront"}:
                    self.box(u,floor+h+.07,w+.24,.10,.09,.12,TRIM)
                self.box(u,y,w,.042,.141,.025,TRIM)
                self.box(u,y,.037,h,.141,.025,TRIM)


def bake(tile,out):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    parts = defaultdict(lambda:([],[]))
    heights = defaultdict(list)
    look = tile.get("look")
    for row in tile["rows"]:
        wall = Wall(row,parts)
        if look in {"sketch","ink_wash","clear_line","grungy"}:
            blender_sketch_facades.draw(wall, mix_finish, wash=look != "sketch")
        elif look == "illustrated":
            wall.illustrated()
        else:
            wall.build()
        if look == "grungy":
            for finish,(points,_) in parts.items():
                recorded = heights[finish]
                for x,y,z in points[len(recorded):]:
                    u = (x-wall.ax)*wall.tx+(-y-wall.az)*wall.tz
                    recorded.append(max(0.0,z-wall.grade(u))/16.0)
    vertices,faces,colours = [],[],[]
    material_uv = []
    for finish,(points,polygons) in sorted(parts.items()):
        colour, _, surface = finish.partition("/")
        offset = len(vertices)
        vertices.extend(points)
        faces.extend(tuple(vertex+offset for vertex in face) for face in polygons)
        rgba = tuple(linear(int(colour[i:i+2],16)/255) for i in (1,3,5))+(1.0,)
        colours.extend([rgba]*len(points))
        mode = {"brick": 1.0, "block": 2.0, "siding": 3.0, "concrete": 4.0, "painted": 5.0}.get(surface, 0.0)
        # glTF flips Blender's V axis. Godot reads the height above grade from V.
        if look == "grungy":
            material_uv.extend((mode,1-height) for height in heights[finish])
        else:
            material_uv.extend([(mode,0.0)]*len(points))
    if not faces or not all(math.isfinite(value) for point in vertices for value in point):
        raise ValueError("Missing or nonfinite tile geometry")
    mesh = bpy.data.meshes.new("FacadeDetail")
    mesh.from_pydata(vertices,[],faces)
    if mesh.validate():
        raise ValueError("Blender corrected invalid geometry")
    mesh.materials.append(material())
    attribute = mesh.color_attributes.new(name="FacadeColor",type="FLOAT_COLOR",domain="POINT")
    attribute.data.foreach_set("color",[channel for rgba in colours for channel in rgba])
    if look in {"sketch","ink_wash","clear_line","grungy"}:
        uv = mesh.uv_layers.new(name="SketchSurface")
        uv.data.foreach_set("uv", [value for loop in mesh.loops
                                    for value in material_uv[loop.vertex_index]])
    mesh.update()
    detail = bpy.data.objects.new("FacadeTile_"+tile["id"],mesh)
    bpy.context.scene.collection.objects.link(detail)
    glb = out/(tile["id"]+".glb")
    result = bpy.ops.export_scene.gltf(filepath=str(glb),export_format="GLB",
                                      export_yup=True,export_animations=False)
    if "FINISHED" not in result:
        raise RuntimeError("GLB export did not finish")
    data = glb.read_bytes()
    glb.with_suffix(".json").write_text(json.dumps(
        {"sha256":hashlib.sha256(data).hexdigest(),"bytes":len(data),
         "material_groups":1,"palette_colours":len(parts),"triangles":sum(len(face)-2 for face in faces)},
        indent=2),encoding="utf-8")


if __name__ == "__main__":
    plan,out = map(Path,sys.argv[sys.argv.index("--")+1:])
    for tile in json.loads(plan.read_text(encoding="utf-8")):
        bake(tile,out)
