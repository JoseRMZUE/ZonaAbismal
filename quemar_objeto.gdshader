shader_type spatial;
// Calcinado: el cuerpo se quema de abajo hacia arriba hasta quedar en carbón,
// con un borde de brasas. Va ENCIMA del material del modelo (material_overlay),
// igual que efecto_objeto.gdshader. Lo controla control_efectos.gd (quemar).
//
// Basado en "Burn Dissolve" de Francisco Cidade (CC0, dominio público):
// el mismo ruido fbm y la misma cuenta del frente de fuego, pasados de 2D a 3D.
render_mode unshaded, blend_mix, depth_draw_never, cull_back;

// 0 = intacto, 1 = todo carbón.
uniform float progreso : hint_range(0.0, 1.0) = 0.0;
// Altura de los pies y del cuerpo, para que el fuego suba de los pies a la cabeza.
uniform float base_y = 0.0;
uniform float alto = 2.0;
uniform float ancho_brasa : hint_range(0.005, 0.3) = 0.05;
uniform float ancho_carbon : hint_range(0.01, 0.6) = 0.16;

varying vec3 mundo;

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
		f.y);
}

float fbm(vec2 p) {
	float a = 0.5;
	float s = 0.0;
	for (int i = 0; i < 4; i++) {
		s += a * vnoise(p);
		p = p * 2.03 + 17.1;
		a *= 0.5;
	}
	return s;
}

void vertex() {
	mundo = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = mundo.xy * 2.0;
	float n = fbm(p * 1.6 + 1.7);
	float altura = clamp((mundo.y - base_y) / max(alto, 0.1), 0.0, 1.0);
	// d > 0: todavía intacto · d < 0: ya quemado.
	float d = (n * 0.55 + altura * 0.62) - (progreso * 1.75 - 0.2);

	float quemado = 1.0 - smoothstep(0.0, 0.012, d);
	// Las franjas de carbón y de brasa solo van del lado intacto (d > 0), pegadas al frente.
	float lado_intacto = step(0.0, d);
	float carbon = (1.0 - smoothstep(0.0, ancho_carbon, d)) * lado_intacto;
	float brasa = (1.0 - smoothstep(0.0, ancho_brasa, d)) * lado_intacto;

	// Carbón oscuro, con grietas de brasa que se van apagando.
	vec3 col = vec3(0.045, 0.035, 0.04);
	float grietas = smoothstep(0.62, 0.85, fbm(p * 5.0 + vec2(0.0, TIME * 0.6)));
	col += vec3(1.0, 0.3, 0.05) * grietas * quemado * (1.0 - 0.6 * progreso);

	// El borde: rojo oscuro, naranja y amarillo en lo más caliente.
	float parpadeo = 0.6 + 0.4 * vnoise(p * 9.0 + vec2(0.0, TIME * 6.0));
	float x = brasa * parpadeo;
	vec3 fuego = mix(vec3(0.55, 0.04, 0.0), vec3(1.0, 0.5, 0.05), smoothstep(0.0, 0.6, x));
	fuego = mix(fuego, vec3(1.0, 0.95, 0.6), smoothstep(0.6, 1.0, x));
	col = mix(col, fuego * 1.5, brasa);

	float alfa = max(max(quemado, carbon * (0.65 + 0.35 * fbm(p * 8.0)) * 0.9), brasa);
	ALBEDO = col;
	ALPHA = alfa * smoothstep(0.0, 0.02, progreso);
}
