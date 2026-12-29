shader_type spatial;
uniform sampler2D stone : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D soil : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D moss : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D basalt : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform float cover_amount = 0.57;
uniform float apron_width = 0.65;
uniform float detail_scale = 1.0;
varying vec3 wp;
varying vec3 wn;
varying vec2 local_pos;
varying flat int mask;
float hash(vec2 p){return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453);}
float noise(vec2 pos){
	vec2 p=floor(pos), f=fract(pos); f=f*f*(3.-2.*f);
	return mix(mix(hash(p),hash(p+vec2(1.,0.)),f.x),mix(hash(p+vec2(0.,1.)),hash(p+vec2(1.)),f.x),f.y);
}
void vertex(){
	wp=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz; wn=MODEL_NORMAL_MATRIX*NORMAL;
	local_pos=VERTEX.xz;
	mask=int(round(INSTANCE_CUSTOM.r*255.)) + 256*int(round(INSTANCE_CUSTOM.g));
}
void fragment(){
	vec2 p=wp.xz*detail_scale;
	if (wn.y>.6){
		float patch=noise(p*.23)*.68+noise(p*.075)*.27+noise(p*1.5)*.05;
		float cover=smoothstep(.92-cover_amount*.83,1.08-cover_amount*.83,patch);
		vec3 earth=texture(soil,p*.088).rgb;
		vec3 wild=mix(earth,texture(moss,p*.115).rgb,cover*.92);
		float edge=4.;
		for (int y=-1;y<=1;y++){
			for (int x=-1;x<=1;x++){
				if ((mask & (1 << ((y+1)*3+x+1))) != 0){
					vec2 q=abs(local_pos-2.*vec2(float(x),float(y)))-1.;
					edge=min(edge,length(max(q,vec2(0.)))+min(max(q.x,q.y),0.));
				}
			}
		}
		float border=apron_width+(noise(p*2.3)-.5)*.26;
		float pad=1.-smoothstep(border-.20,border+.16,edge);
		float broken = noise(p*.82);
		vec3 aggregate = texture(stone,p*.12).rgb*(1.08+.22*patch);
		float margin=4.*pad*(1.-pad);
		ALBEDO=mix(wild,aggregate,pad) * (1.-.24*margin) * (.93 + .14*broken);
		ROUGHNESS=mix(.94,.73,pad);
	}else{
		vec2 face=vec2(abs(wn.x)>.5?wp.z:wp.x,wp.y);
		float wet = 1.-smoothstep(.15,.55,wp.y+.09*noise(face*2.7));
		float strata=.92+.08*sin(wp.y*17.+4.*noise(face*.8));
		ALBEDO=texture(basalt,face*.15).rgb*mix(.86,.43,wet)*strata;
		ALBEDO=mix(ALBEDO,vec3(.047,.14,.088),.32*wet*noise(face*3.));
		ROUGHNESS=mix(.93,.31,wet);
	}
}
