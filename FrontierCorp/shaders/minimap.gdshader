shader_type canvas_item;
// Миникарта и большая карта: рисует землю, воду, холмы, руду и лес прямо из карт мира.
uniform sampler2D splat : filter_linear, repeat_enable;
uniform sampler2D water : filter_linear, repeat_enable;
uniform sampler2D height_map : filter_linear, repeat_enable;
uniform sampler2D ore_map : filter_linear, repeat_enable;
uniform sampler2D occ : filter_linear, repeat_enable;
uniform vec2 center = vec2(0.0);
uniform float view_m = 200.0;
uniform float rot = 0.0;
uniform float world_size = 768.0;
uniform float cell = 2.0;
uniform vec2 chart_origin;
uniform bool ocean=false;

uniform bool wrap = false;
uniform bool round_mask = true;
uniform float aspect = 1.0;
uniform vec3 c_grass : source_color = vec3(0.30, 0.52, 0.2);
uniform vec3 c_dirt : source_color = vec3(0.5, 0.36, 0.22);
uniform vec3 c_sand : source_color = vec3(0.85, 0.77, 0.54);
uniform vec3 c_rock : source_color = vec3(0.55, 0.53, 0.5);
uniform vec3 c_snow : source_color = vec3(0.93, 0.95, 0.97);
uniform vec3 c_water : source_color = vec3(0.16, 0.45, 0.68);
uniform vec3 c_tree : source_color = vec3(0.12, 0.3, 0.12);
uniform sampler2D fog_tex : filter_linear, repeat_enable;
uniform bool fog_on = false;
// 13.10: открытая зона — снаружи буря (тёмно-фиолетовая рябь)
#include "res://shaders/zone.gdshaderinc"

float hgt(vec2 p) { return texture(height_map, fract(p / world_size)).r; }
float grain(vec2 p) {
	vec2 q = fract(p);
	q=q*q*(3.-2.*q);
	vec2 i=floor(p);
	vec4 z=vec4(0.,13.,71.,84.)+dot(i,vec2(13.,71.));
	vec4 v=fract(sin(z)*4375.5);
	return mix(mix(v.x,v.y,q.x),mix(v.z,v.w,q.x),q.y);
}
vec3 sea(vec2 p) {
	float n=grain(p*.038);
	return mix(vec3(.045,.15,.235),vec3(.075,.29,.36),n);
}

void fragment() {
	vec2 u = UV - 0.5;
	float r = length(u);
	u.y *= aspect;
	float feather=max(fwidth(r),.0001);
	if (round_mask && r > 0.5) discard;
	float c = cos(rot);
	float s = sin(rot);
	vec2 d = vec2(c * u.x + s * u.y, -s * u.x + c * u.y) * view_m;
	vec2 p = center + d;
	vec2 wuv = (p-chart_origin) / world_size;
	if (!wrap && (wuv.x < 0.0 || wuv.y < 0.0 || wuv.x > 1.0 || wuv.y > 1.0)) {
		COLOR = ocean ? vec4(sea(p),1.) : vec4(0.06,0.07,0.09,1.);
	} else {
		wuv = fract(wuv);
		vec4 sp = texture(splat, wuv);
		vec3 col = c_grass;
		col = mix(col, c_dirt, smoothstep(0.1, 0.6, sp.r));
		col = mix(col, c_sand, smoothstep(0.1, 0.6, sp.g));
		col = mix(col, c_rock, smoothstep(0.1, 0.6, sp.b));
		col = mix(col, c_snow, smoothstep(0.1, 0.6, sp.a));
		float n=grain(p*.18);
		float w=texture(water,wuv).r;
		if (ocean) {
			col=mix(vec3(.54,.42,.29),vec3(.75,.63,.41),.35*n+.65*grain(p*.06));
		} else {
			float h=hgt(p);
			float hx=hgt(p+vec2(cell,0.))-hgt(p-vec2(cell,0.));
			float hz=hgt(p+vec2(0.,cell))-hgt(p-vec2(0.,cell));
			col*=clamp(1.+(-hx-hz)*.35,.6,1.35)*(.92+h*.025);
		}
		float woods=texture(occ,wuv).r;
		col=mix(col,mix(vec3(.06,.24,.20),vec3(.18,.47,.29),n),smoothstep(.07,.87,woods));
		vec4 ore=texture(ore_map,wuv);
		col=mix(col,ore.rgb,ore.a*.92);
		vec2 step_uv=vec2(cell/world_size,0.);
		float nearby=(texture(water,wuv+step_uv.xy).r+texture(water,wuv-step_uv.xy).r+
			texture(water,wuv+step_uv.yx).r+texture(water,wuv-step_uv.yx).r)*.25;
		float aa=clamp(.65*fwidth(w),.05,.31);
		vec3 blue=mix(sea(p),vec3(.12,.58,.61),smoothstep(0.,.32,1.-nearby));
		col=mix(col,blue,smoothstep(.48-aa,.48+aa,w));
		col=mix(col,vec3(.89,.94,.77),.84*(1.-smoothstep(.03,.07+aa,abs(w-.5))));
		if (fog_on && !ocean) {
			// туман войны: неоткрытое тёмное, с лёгкой рябью облаков
			float f = texture(fog_tex, wuv).r;

			vec3 fogc = vec3(0.07, 0.08, 0.1) + n * 0.025;
			col = mix(fogc, col, smoothstep(0.15, 0.85, f));
		}
		if (zone_on > 0.5) {
			float out_d = zone_sd(p);
			float n2=grain(p*.09);
			vec3 stormc = vec3(0.09, 0.08, 0.13) + n2 * 0.035;
			col = mix(col, stormc, smoothstep(-0.5, 1.5, out_d));
			col = mix(col, vec3(0.6, 0.7, 1.0), (1.0 - smoothstep(0.0, 1.2, abs(out_d))) * 0.6);
		}
		COLOR = vec4(col, 1.0);
	}
	if (round_mask) {
		COLOR.rgb = mix(COLOR.rgb, vec3(.04,.09,.13), smoothstep(.47, .485, r));
		COLOR.rgb=mix(COLOR.rgb,vec3(.46,.79,.80),1.-smoothstep(.001,.001+feather,abs(r-.485)));
		COLOR.a*=1.-smoothstep(.5-feather,.5,r);
	}
}
