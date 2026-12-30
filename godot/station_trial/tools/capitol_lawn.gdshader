shader_type spatial;
render_mode unshaded, depth_draw_opaque;
uniform sampler2D grain : source_color, repeat_enable, filter_linear_mipmap;
float segment(vec2 p, vec2 a, vec2 b){
	vec2 d=b-a;
	return length(p-a-d*clamp(dot(p-a,d)/dot(d,d),0.,1.));
}
void fragment(){
	vec2 p=UV;
	float x=p.x, y=p.y;
	if(x < -28. || x>112. || y< -8. || y>105.) discard;
	float g = texture(grain,p*.19).r;
	float mottling = texture(grain,p*.038).r;
	vec3 color = mix(vec3(.15,.26,.10),vec3(.49,.59,.24),mottling)*(.77+.44*g);
	float walk = abs(y-(43.+6.*cos((x-51.)*.07)+3.*sin(x*.11)));
	walk=min(walk,segment(p,vec2(57.8,47.),vec2(57.8,90.))+.46);
	walk=min(walk,segment(p,vec2(-17.,51.),vec2(-17.,105.)));
	walk=min(walk,segment(p,vec2(-17.,51.),vec2(12.,21.))+.35);
	walk=min(walk,segment(p,vec2(-17.,51.),vec2(3.,38.)));
	walk=min(walk,length(p-vec2(-17.,51.))-6.);
	walk=min(walk,abs(length(p-vec2(58.,125.))-40.)-.6);
	if(y<7.5) color=vec3(.245,.249,.26)*(.84+g*.35);
	if((y>7.5 && y<10.5) || (y<8. && abs(x)<2.9) || (y>10.&&walk<1.93)){
		vec2 brick=p*vec2(3.7,7.4);
		brick.x+=.5*mod(floor(brick.y),2.);
		float seam=step(.06,fract(brick.x))*step(.09,fract(brick.y));
		color=vec3(.58,.305,.217)*(.73+g*.44+.13*seam);
		if(abs(x-57.8)<1.7 && y>51. && y<82. && mod(y,2.3)<.23) color=vec3(.75,.69,.59);
	}
	vec2 delta=p-vec2(12.,18.);
	vec2 local=vec2(dot(delta,vec2(.923,-.385)),dot(delta,vec2(-.385,-.923)));
	if(local.y<12. && local.y> -2. && abs(local.x)<min(10.4,4.1+local.y*.8)){
		color=vec3(.76,.72,.63)*(.85+.24*g);
	}
	if(!OUTPUT_IS_SRGB) color=pow(color,vec3(2.2));
	ALBEDO=color;
	float margin = min(min(x+28.,112.-x),min(y+8.,105.-y));
	ALPHA = smoothstep(0.,y<0. ? 2. : 7.,margin);
}
