extends RefCounted

# Share the channel grid with the surface. Vary the depth independently of waves.
const SOURCE = """
shader_type spatial;
render_mode unshaded,cull_disabled;
varying vec3 bottom;
varying float shelf;
"""+preload("res://river_garden.gd").BED_NOISE+"""
void vertex(){
	float across=fract(UV.y);
	float bar=grain(VERTEX.xz*.03)*.58+grain(VERTEX.xz*.074)*.27+.15*grain(VERTEX.xz*.19);
	float edge=min(across,1.-across);
	shelf=clamp(1.-smoothstep(.025,.39,edge)+bar*.82-.21,.02,1.);
	float relief=mix(.68,2.43,smoothstep(1360.,1550.,-VERTEX.x));
	VERTEX.y-=mix(relief,.455,shelf);
	bottom=VERTEX;
}
// Rounded cobbles with an offset shadow in bands of gravel.
vec3 cobbles(vec3 sand,vec2 uv,float coverage){
	vec2 id=floor(uv);
	float a=hash(id), b=hash(id+18.7);
	vec2 v=fract(uv)-.5+.41*(vec2(a,b)-.5);
	v.y+=.31*v.x*(a-.5);
	v.x*=.83+.51*b;
	float radius=.09+.22*hash(id-33.);
	float edge=length(v)/radius;
	float m=coverage*smoothstep(.14,.52,a);
	sand*=1.-.38*m*(1.-smoothstep(.71,1.23,length(v-vec2(.044,.055))/radius));
	vec3 stone=mix(vec3(.094,.154,.15),vec3(.58,.54,.41),b);
	stone*=clamp(1.-dot(v,vec2(1.3,1.7))-.34*edge*edge,.36,1.3);
	return mix(sand,stone*.65+sand*.35,m*(1.-smoothstep(.87,1.,edge)));
}
void fragment(){
	vec2 p=bottom.xz;
	if(p.x < -3020. && p.x > -3160. && p.y > 209. && p.y < 345.) discard;
	float d=distance(CAMERA_POSITION_WORLD,bottom);
	float t=TIME*.41;
	float patchiness=grain(p*.14)*.58+grain(p*.58)*.29+grain(p*2.54)*.13;
	float f=clamp(shelf*.64+.84*patchiness-.21,0.,1.);
	vec3 color=mix(vec3(.012,.209,.269),vec3(.082,.63,.565),smoothstep(.01,.75,f));
	color=mix(color,vec3(.85,.854,.67),smoothstep(.52,1.1,f));
	if(d<85.){
		if(d<31.){
			float coverage=smoothstep(.41,.68,grain(p*.31)+.14*grain(p*1.65))*(1.-smoothstep(14.,31.,d));
			p+=.17*vec2(grain(p*2.3),grain(p.yx*2.4));
			color=cobbles(color,p*6.7,coverage*.68);
			color=cobbles(color,mat2(vec2(1.46,.82),vec2(-.82,1.46))*p,coverage);
		}
		vec2 q=p*1.55+.43*vec2(sin(p.y*2.1+t),cos(p.x*2.36-t))+.24*grain(p+t);
		float lens=pow(max(0.,1.-abs(grain(q+t*.62)-grain(q.yx*1.14-t*.49))),13.);
		float grains=(grain(p*24.)-.5)*(1.-smoothstep(6.,22.,d));
		color+=((.18*grains)+vec3(.44,.69,.62)*lens*(.24+.36*f))*(1.-smoothstep(12.,85.,d));
	}
	ALBEDO=color;
}
"""
