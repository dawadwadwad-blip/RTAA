shader_type spatial;
varying vec2 p;
void vertex(){
	p=(MODEL_MATRIX*vec4(VERTEX,1.)).xz;
	VERTEX.y+=0.032;
}
float grain(vec2 st){
	vec3 v=fract(vec3(st.xyx)*.1031);
	v+=dot(v,v.yzx+33.33);
	return fract((v.x+v.y)*v.z);
}
void fragment(){
	float x=p.x;
	float d=p.y+356.0+0.058*x;
	float s=abs(d);
	bool corner_walk = x>140.2 && x<167.6 && d>6.7 && p.y<(-353.28-.04*(x-142.));
	if((s<9.6 && !corner_walk) || s>32.0 || x<34. || x>504.) discard;
	bool garden=false;
	bool patio=false;
	bool walk=false;
	if(d>0.){
		garden=(x>46. && x<124.) || (x>141. && x<174.) ||
			(x>275. && x<315.) || (x>325. && x<348.) || (x>436. && x<469.);
		patio=(x>59. && x<77. && s>13.) || (x>436. && x<457. && s<19.);
		walk=abs(x-87.)<.82 || abs(x-105.5)<.8 || abs(x-121.)<.8 ||
			abs(x-148.46)<.64 || abs(x-152.46)<.64 || abs(x-160.74)<.64 || abs(x-168.5)<.66;
		if(x>275. && x<348.) walk=abs(mod(x-1.,8.4)-4.2)<.79;
	}else{
		garden=(x>201. && x<270.) || (x>345. && x<369.);
		patio=(x>176. && x<199. && s<22.) || (x>303. && x<330. && s<21.) ||
			(x>390. && x<408. && s<21.) || (x>430. && x<503. && s<17.);
		walk=abs(x-213.4)<.74 || abs(x-216.6)<.74 || abs(x-223.8)<.78 ||
			abs(x-234.4)<.8 || abs(x-248.5)<.8 || abs(x-252.)<.79 ||
			abs(x-262.3)<.78 || abs(x-268.)<.7;
	}
	// 2202 Jefferson. Concrete at the counter and turf behind the slat fence.
	bool court = x>182. && x<203. && p.y<(-375.1-.12*(x-186.)) && p.y>-388.;
	if(!garden && !patio && !court && !corner_walk) discard;
	float n=grain(floor(p*11.));
	vec3 base=mix(vec3(.055,.096,.027),vec3(.15,.175,.049),n);
	if(court){
		if(x<191.7 || p.y> -377.3-.065*(x-191.7)){
			vec2 slab=abs(fract((p-vec2(186.,-375.))/2.1)-.5);
			float seam=smoothstep(.489,.5,max(slab.x,slab.y));
			base=vec3(.42,.339,.258)*(.91+.12*n-.20*seam);
		}
	}else if(patio || corner_walk){
		vec2 uv=vec2(x*3.,d*6.);
		uv.x+=.5*mod(floor(uv.y),2.);
		vec2 joint=fract(uv);
		float bond=smoothstep(.01,.08,min(joint.x,joint.y));
		base=mix(vec3(.095,.078,.06),vec3(.24,.111,.066),bond)*(.73+.31*grain(floor(uv)));
	}else if(walk || s<10.45){
		base=vec3(.32,.284,.236)*(.8+.18*n);
	}
	ALBEDO=base;
	ROUGHNESS=.97;
}
