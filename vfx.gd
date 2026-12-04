class_name Vfx
extends RefCounted
# Efectos visuales del juego (mejora 4). Todo se arma en código, sin imágenes:
# cada función crea sus partículas, anillos o luces sueltos en la escena y se
# borran solos al terminar, como hace Chispas.parry().
#
#     Vfx.golpe(self, punto, hacia)          chispas al pegarle a un enemigo (EdgeFlux)
#     Vfx.tajo(self, pecho, lado)            arco de luz de la espada (EdgeFlux)
#     Vfx.parry_anillo(self, punto)          onda dorada del parry (va con Chispas.parry)
#     Vfx.muerte(self, punto, escala)        el cuerpo se deshace en ceniza y brasas
#     Vfx.aterrizaje(self, pies, fuerza)     polvo a los lados al caer
#     Vfx.paso(self, pies, lado)             polvito al correr
#     Vfx.fervor(self, pos)                  motas violeta al ganar fervor
#     Vfx.salto(self, pies)                  polvo al despegar
#     Vfx.onda_suelo(self, pies, radio)      onda del jefe al caer al suelo
#     Vfx.rugido(self, pies)                 polvo y temblor del rugido del jefe
#     Vfx.sacudir(self, amplitud, segundos)  temblor de cámara
#
# Solo cambian lo que se VE: ninguno toca vida, daño ni colisiones.

# Los efectos salen un poco hacia la cámara para no quedar metidos en el cuerpo.
const Z_FRENTE = 0.35

const COLOR_POLVO = Color(0.82, 0.76, 0.88)
const COLOR_HUMO = Color(0.55, 0.5, 0.6)   # ceniza y humo: lo bastante claros para verse sobre el fondo oscuro

# Anillo que se expande: una franja brillante que crece y se apaga. Con "media"
# solo dibuja la mitad de arriba (una cúpula que sale del piso).
const SHADER_ANILLO = """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;
uniform vec4 color : source_color = vec4(1.0, 0.8, 0.35, 1.0);
uniform float progreso : hint_range(0.0, 1.0) = 0.0;
uniform float grosor = 0.12;
uniform float media = 0.0;
void fragment() {
	vec2 p = (UV - vec2(0.5)) * 2.0;
	if (media > 0.5 && p.y > 0.0) {
		discard;
	}
	float d = length(p);
	float g = grosor * (1.0 - 0.5 * progreso);
	float borde = smoothstep(g, 0.0, abs(d - progreso));
	float relleno = smoothstep(progreso, 0.0, d) * 0.12;
	float apagado = 1.0 - progreso;
	ALBEDO = color.rgb;
	ALPHA = clamp(borde + relleno, 0.0, 1.0) * apagado * color.a;
}
"""

static var _suave: Texture2D = null
static var _shader_anillo: Shader = null


# ---------------------------------------------------------------------------
# Piezas comunes
# ---------------------------------------------------------------------------

static func _escena(desde: Node) -> Node:
	if desde == null or not desde.is_inside_tree():
		return null
	return desde.get_tree().current_scene


# Círculo blando (blanco al centro, transparente en el borde): sirve para polvo,
# humo y chispas según el color y el tamaño que se le dé.
static func _textura_suave() -> Texture2D:
	if _suave == null:
		var degradado = Gradient.new()
		degradado.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
		degradado.colors = PackedColorArray([Color(1, 1, 1, 1.0), Color(1, 1, 1, 0.55), Color(1, 1, 1, 0.0)])
		var textura = GradientTexture2D.new()
		textura.gradient = degradado
		textura.width = 64
		textura.height = 64
		textura.fill = GradientTexture2D.FILL_RADIAL
		textura.fill_from = Vector2(0.5, 0.5)
		textura.fill_to = Vector2(1.0, 0.5)
		_suave = textura
	return _suave


static func _curva(inicio: float, fin: float) -> Curve:
	var curva = Curve.new()
	curva.min_value = 0.0
	curva.max_value = maxf(maxf(inicio, fin), 1.0)
	curva.add_point(Vector2(0.0, inicio))
	curva.add_point(Vector2(1.0, fin))
	return curva


# Una ráfaga de partículas. Opciones (todas opcionales):
#   cantidad, vida, direccion, apertura (grados), v_min, v_max, gravedad,
#   freno (amortiguación), tam_min, tam_max, tam_inicio, tam_fin (cómo cambia el
#   tamaño), desde_color, hasta_color, brillo (true = se suma a la luz),
#   caja (Vector3: zona de salida en vez de un punto).
static func _rafaga(escena: Node, posicion: Vector3, o: Dictionary) -> void:
	var emisor = CPUParticles3D.new()
	# local_coords: si no, las partículas salen del (0, 0, 0) del mundo y no de
	# donde se puso el emisor (pasa al colocarlo y emitir en el mismo cuadro).
	emisor.local_coords = true
	emisor.one_shot = true
	emisor.explosiveness = o.get("explosividad", 1.0)
	emisor.amount = maxi(int(o.get("cantidad", 10)), 1)
	emisor.lifetime = o.get("vida", 0.6)
	emisor.lifetime_randomness = 0.3
	emisor.direction = o.get("direccion", Vector3.UP)
	emisor.spread = o.get("apertura", 45.0)
	emisor.initial_velocity_min = o.get("v_min", 1.0)
	emisor.initial_velocity_max = o.get("v_max", 3.0)
	emisor.gravity = o.get("gravedad", Vector3.ZERO)
	emisor.damping_min = o.get("freno", 0.0)
	emisor.damping_max = o.get("freno", 0.0)
	emisor.scale_amount_min = o.get("tam_min", 0.2)
	emisor.scale_amount_max = o.get("tam_max", 0.4)
	emisor.scale_amount_curve = _curva(o.get("tam_inicio", 1.0), o.get("tam_fin", 1.0))
	emisor.angle_min = 0.0
	emisor.angle_max = 360.0
	if o.has("caja"):
		emisor.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		emisor.emission_box_extents = o["caja"]

	var malla = QuadMesh.new()
	malla.size = Vector2(1.0, 1.0)
	var material = StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	material.billboard_keep_scale = true
	material.vertex_color_use_as_albedo = true
	material.albedo_texture = _textura_suave()
	if o.get("brillo", false):
		material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	malla.material = material
	emisor.mesh = malla

	var degradado = Gradient.new()
	degradado.colors = PackedColorArray([o.get("desde_color", Color.WHITE), o.get("hasta_color", Color(1, 1, 1, 0))])
	emisor.color_ramp = degradado

	emisor.finished.connect(emisor.queue_free)
	escena.add_child(emisor)
	emisor.global_position = posicion
	emisor.emitting = true


# Anillo (o cúpula, con media = true) que crece hasta "radio" metros.
static func anillo(desde: Node, posicion: Vector3, color: Color, radio: float, segundos: float, media: bool = false, grosor: float = 0.12) -> void:
	var escena = _escena(desde)
	if escena == null:
		return
	if _shader_anillo == null:
		_shader_anillo = Shader.new()
		_shader_anillo.code = SHADER_ANILLO
	var cuadro = QuadMesh.new()
	cuadro.size = Vector2(radio * 2.0, radio * 2.0)
	var material = ShaderMaterial.new()
	material.shader = _shader_anillo
	material.set_shader_parameter("color", color)
	material.set_shader_parameter("grosor", grosor)
	material.set_shader_parameter("media", 1.0 if media else 0.0)
	material.set_shader_parameter("progreso", 0.0)
	var malla = MeshInstance3D.new()
	malla.mesh = cuadro
	malla.material_override = material
	malla.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	escena.add_child(malla)
	malla.global_position = posicion + Vector3(0.0, 0.0, Z_FRENTE)
	var tween = malla.create_tween()
	tween.tween_method(func(v): material.set_shader_parameter("progreso", v), 0.0, 1.0, segundos).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_callback(malla.queue_free)


# Temblor de la cámara. Usa h_offset / v_offset, que camera_sigue.gd no toca.
static func sacudir(desde: Node, amplitud: float, segundos: float) -> void:
	if desde == null or not desde.is_inside_tree():
		return
	var camara = desde.get_viewport().get_camera_3d()
	if camara == null:
		return
	if camara.has_meta("vfx_temblor"):
		var anterior = camara.get_meta("vfx_temblor")
		if anterior is Tween and anterior.is_valid():
			anterior.kill()
	var tween = camara.create_tween()
	camara.set_meta("vfx_temblor", tween)
	var mover = func(t: float) -> void:
		var fuerza = (1.0 - t) * (1.0 - t) * amplitud
		camara.h_offset = randf_range(-1.0, 1.0) * fuerza
		camara.v_offset = randf_range(-1.0, 1.0) * fuerza
	var quieta = func() -> void:
		camara.h_offset = 0.0
		camara.v_offset = 0.0
	tween.tween_method(mover, 0.0, 1.0, segundos)
	tween.tween_callback(quieta)


# ---------------------------------------------------------------------------
# Combate
# ---------------------------------------------------------------------------

# Chispas donde pega la espada (efecto EdgefluxHit3D, del paquete EDGEFLUX Lite).
# "hacia" = hacia dónde iba el tajo.
# tipo: "normal", "fuerte" (el contragolpe de doble daño: dorado, con anillos) o
# "bloqueo" (el jefe protegido: chispas azules, para que se vea que la guardia aguantó).
# retraso: segundos de espera, para que las chispas salgan cuando la espada
# toca en la animación y no cuando se aprieta el botón.
static func golpe(desde: Node, posicion: Vector3, hacia: Vector3 = Vector3.ZERO, tipo: String = "normal", retraso: float = 0.0) -> void:
	var escena = _escena(desde)
	if escena == null:
		return
	if retraso > 0.001:
		desde.get_tree().create_timer(retraso).timeout.connect(func() -> void:
			if is_instance_valid(desde):
				golpe(desde, posicion, hacia, tipo, 0.0))
		return
	var impacto = EdgefluxHit3D.new()
	impacto.free_when_finished = true
	match tipo:
		"fuerte":
			impacto.palette = _paleta("res://vfx_paletas/dorado.tres")
			impacto.style = EdgefluxHit3D.Style.CRITICAL
			impacto.size = 1.1
		"bloqueo":
			impacto.palette = _paleta("res://addons/edgeflux_fx/palettes/azure.tres")
			impacto.style = EdgefluxHit3D.Style.SPARK
			impacto.size = 0.9
		_:
			impacto.palette = _paleta("res://addons/edgeflux_fx/palettes/steel.tres")
			impacto.style = EdgefluxHit3D.Style.SPARK
			impacto.size = 0.9
	impacto.light_energy = 1.5     # la luz del paquete es fuerte para un golpe normal
	escena.add_child(impacto)
	# La normal apunta hacia afuera del cuerpo golpeado: de vuelta hacia el jugador.
	var normal = -hacia
	normal.z = 0.0
	if normal.length() < 0.01:
		normal = Vector3.LEFT
	impacto.hit(posicion + Vector3(0.0, 0.0, Z_FRENTE), normal.normalized() + Vector3(0.0, 0.25, 0.0))


# Las paletas se cargan una sola vez.
static var _paletas: Dictionary = {}

static func _paleta(ruta: String) -> EdgefluxPalette:
	if not _paletas.has(ruta):
		_paletas[ruta] = load(ruta)
	return _paletas[ruta]


# El tajo de la espada: un arco de luz que cruza delante del jugador.
# lado = hacia dónde mira (+1 o -1). Cada tajo cambia de sentido (de arriba a
# abajo y luego de abajo a arriba), como el combo.
# retraso: espera para que el arco cruce justo cuando la espada pega.
static func tajo(desde: Node, pecho: Vector3, lado: float, retraso: float = 0.0, radio: float = 1.5, segundos: float = 0.24, paleta: String = "res://addons/edgeflux_fx/palettes/steel.tres") -> void:
	var escena = _escena(desde)
	if escena == null:
		return
	if retraso > 0.001:
		desde.get_tree().create_timer(retraso).timeout.connect(func() -> void:
			if is_instance_valid(desde):
				tajo(desde, pecho, lado, 0.0, radio, segundos, paleta))
		return
	var arco = EdgefluxSlash3D.new()
	arco.free_when_finished = true
	arco.palette = _paleta(paleta)
	arco.radius = radio
	arco.duration = segundos
	arco.light_enabled = false
	# El arco del paquete está tendido en el piso: se levanta para que quede de
	# frente a la cámara y apunte hacia donde mira el jugador.
	arco.basis = Basis(Vector3(0, 0, 1), -signf(lado) * PI / 2.0) * Basis(Vector3(1, 0, 0), PI / 2.0)
	escena.add_child(arco)
	arco.global_position = pecho + Vector3(signf(lado) * 0.1, 0.0, Z_FRENTE)
	var contador = int(desde.get_meta("vfx_tajos", 0))
	desde.set_meta("vfx_tajos", contador + 1)
	arco.slash(contador % 2 == 1)


# Al apretar el parry (acierte o no): un arco dorado delante del jugador, un
# anillo y un destello de luz. Dura lo que dura la ventana del parry.
static func parry_inicio(desde: Node) -> void:
	var escena = _escena(desde)
	if escena == null:
		return
	var pecho = desde.global_position + Vector3(0.0, 1.1, 0.0)
	var lado = signf(-desde.global_basis.z.x)
	if lado == 0.0:
		lado = 1.0
	# El escudo: una media luna dorada que se abre delante del jugador.
	_escudo(escena, pecho + Vector3(lado * 0.45, 0.0, Z_FRENTE), lado)
	tajo(desde, pecho, lado, 0.0, 1.5, 0.22, "res://vfx_paletas/dorado.tres")
	anillo(desde, pecho + Vector3(lado * 0.6, 0.0, 0.0), Color(1.0, 0.8, 0.35, 0.95), 1.3, 0.3, false, 0.12)
	_luz_destello(escena, pecho + Vector3(lado * 0.5, 0.2, Z_FRENTE), Color(1.0, 0.82, 0.4), 4.0, 5.0, 0.25)


static func _escudo(escena: Node, centro: Vector3, lado: float) -> void:
	if _shader_frente == null:
		_shader_frente = Shader.new()
		_shader_frente.code = SHADER_FRENTE
	var cuadro = QuadMesh.new()
	cuadro.size = Vector2(1.7, 2.3)
	var material = ShaderMaterial.new()
	material.shader = _shader_frente
	material.set_shader_parameter("color", Color(1.0, 0.62, 0.12))
	material.set_shader_parameter("nucleo", Color(1.0, 0.97, 0.78))
	material.set_shader_parameter("lado", lado)
	material.set_shader_parameter("simetrica", 1.0)
	material.set_shader_parameter("grueso", 0.34)
	material.set_shader_parameter("brillo", 2.1)
	var malla = MeshInstance3D.new()
	malla.mesh = cuadro
	malla.material_override = material
	malla.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	escena.add_child(malla)
	malla.global_position = centro
	malla.scale = Vector3(0.55, 0.7, 1.0)
	var tween = malla.create_tween().set_parallel(true)
	tween.tween_property(malla, "scale", Vector3(1.0, 1.0, 1.0), 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(malla, "global_position:x", centro.x + lado * 0.35, 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_method(func(valor): material.set_shader_parameter("alfa", valor), 1.0, 0.0, 0.34).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.chain().tween_callback(malla.queue_free)


# Onda dorada del parry: va junto a Chispas.parry (que ya hace chispas y luz).
static func parry_anillo(desde: Node, posicion: Vector3) -> void:
	anillo(desde, posicion, Color(1.0, 0.82, 0.38, 1.0), 1.5, 0.32, false, 0.1)
	anillo(desde, posicion, Color(1.0, 1.0, 0.9, 0.8), 0.8, 0.2, false, 0.16)
	sacudir(desde, 0.05, 0.14)


# El enemigo deja de existir: se deshace en ceniza oscura con brasas que suben.
# "escala" 1 = enemigo normal, 2 o más = jefe.
static func muerte(desde: Node, posicion: Vector3, escala: float = 1.0) -> void:
	var escena = _escena(desde)
	if escena == null:
		return
	var sitio = posicion + Vector3(0.0, 0.3 * escala, Z_FRENTE)
	_rafaga(escena, sitio, {
		"cantidad": int(48.0 * escala), "vida": 1.8, "direccion": Vector3.UP, "apertura": 35.0,
		"v_min": 0.6, "v_max": 1.8 * sqrt(escala), "gravedad": Vector3(0, 0.3, 0), "freno": 0.8,
		"tam_min": 0.5 * escala, "tam_max": 0.9 * escala, "tam_inicio": 0.5, "tam_fin": 1.8,
		"caja": Vector3(0.8 * escala, 0.2 * escala, 0.2),
		"desde_color": Color(COLOR_HUMO.r, COLOR_HUMO.g, COLOR_HUMO.b, 0.9),
		"hasta_color": Color(0.38, 0.33, 0.42, 0.0)})
	_rafaga(escena, sitio, {
		"cantidad": int(22.0 * escala), "vida": 1.4, "direccion": Vector3.UP, "apertura": 40.0,
		"v_min": 0.8, "v_max": 2.6, "gravedad": Vector3(0, 0.6, 0), "freno": 0.6,
		"tam_min": 0.08, "tam_max": 0.15, "tam_fin": 0.1,
		"caja": Vector3(0.7 * escala, 0.15 * escala, 0.15),
		"desde_color": Color(1.0, 0.65, 0.25, 1.0), "hasta_color": Color(1.0, 0.2, 0.05, 0.0),
		"brillo": true})
	_polvo_lados(escena, posicion + Vector3(0.0, 0.05, Z_FRENTE), 5.0 * escala, 1.4 * escala, 0.7, 0.4 * escala)


# ---------------------------------------------------------------------------
# Movimiento del jugador
# ---------------------------------------------------------------------------

# Dos chorros de polvo, uno a cada lado, pegados al piso.
static func _polvo_lados(escena: Node, pies: Vector3, cantidad: float, rapidez: float, segundos: float, tam: float) -> void:
	for lado in [-1.0, 1.0]:
		_rafaga(escena, pies, {
			"cantidad": int(maxf(cantidad, 2.0)), "vida": segundos, "direccion": Vector3(lado, 0.18, 0.0),
			"apertura": 20.0, "v_min": rapidez * 0.5, "v_max": rapidez,
			"freno": 3.0, "tam_min": tam * 0.6, "tam_max": tam, "tam_inicio": 0.5, "tam_fin": 1.8,
			"desde_color": Color(COLOR_POLVO.r, COLOR_POLVO.g, COLOR_POLVO.b, 0.75),
			"hasta_color": Color(COLOR_POLVO.r, COLOR_POLVO.g, COLOR_POLVO.b, 0.0)})


# Cae al piso: más polvo cuanto más duro cae. fuerza va de 0 a 1.
static func aterrizaje(desde: Node, pies: Vector3, fuerza: float) -> void:
	var escena = _escena(desde)
	if escena == null:
		return
	var f = clampf(fuerza, 0.0, 1.0)
	_polvo_lados(escena, pies + Vector3(0.0, 0.05, Z_FRENTE), 5.0 + 9.0 * f, 1.6 + 2.2 * f, 0.55 + 0.2 * f, 0.35 + 0.25 * f)


# Despega con el salto: un resoplido de polvo bajo los pies.
static func salto(desde: Node, pies: Vector3) -> void:
	var escena = _escena(desde)
	if escena == null:
		return
	_polvo_lados(escena, pies + Vector3(0.0, 0.05, Z_FRENTE), 4.0, 1.4, 0.45, 0.3)


# Un polvito detrás del pie mientras corre. lado = hacia dónde avanza (+1 o -1).
static func paso(desde: Node, pies: Vector3, lado: float) -> void:
	var escena = _escena(desde)
	if escena == null:
		return
	_rafaga(escena, pies + Vector3(0.0, 0.05, Z_FRENTE), {
		"cantidad": 4, "vida": 0.45, "direccion": Vector3(-signf(lado), 0.4, 0.0), "apertura": 25.0,
		"v_min": 0.6, "v_max": 1.5, "freno": 2.0, "tam_min": 0.18, "tam_max": 0.32,
		"tam_inicio": 0.6, "tam_fin": 1.7,
		"desde_color": Color(COLOR_POLVO.r, COLOR_POLVO.g, COLOR_POLVO.b, 0.65),
		"hasta_color": Color(COLOR_POLVO.r, COLOR_POLVO.g, COLOR_POLVO.b, 0.0)})


# ---------------------------------------------------------------------------
# Jefe
# ---------------------------------------------------------------------------

# El jefe cae al suelo con el golpe fuerte: una cúpula de energía que sale de sus
# pies, dos chorros de polvo que corren por el piso, escombros, luz y temblor.
# "radio" son los metros que alcanza la onda.
static func onda_suelo(desde: Node, pies: Vector3, radio: float) -> void:
	var escena = _escena(desde)
	if escena == null:
		return
	var base = pies + Vector3(0.0, 0.04, 0.0)
	var sitio = base + Vector3(0.0, 0.0, Z_FRENTE)

	# 1. Destello del impacto: estallido azul-blanco y una luz que se apaga rápido.
	var estallido = EdgefluxHit3D.new()
	estallido.style = EdgefluxHit3D.Style.CRITICAL
	estallido.size = 1.8
	estallido.palette = _paleta("res://addons/edgeflux_fx/palettes/azure.tres")
	estallido.free_when_finished = true
	estallido.light_energy = 3.0
	escena.add_child(estallido)
	estallido.hit(sitio + Vector3(0.0, 0.3, 0.0), Vector3(0.0, 0.0, 1.0))
	_luz_destello(escena, sitio + Vector3(0.0, 1.0, 0.4), COLOR_ONDA, 7.0, radio * 2.2, 0.35)

	# 2. El rayo que cae sobre el punto de impacto.
	_rayo(escena, sitio + Vector3(0.15, 7.0, 0.0), sitio, 0.34, 0.16, 5.0)

	# 3. Los dos frentes de la onda de choque corren por el piso.
	for lado in [-1.0, 1.0]:
		_frente_onda(escena, sitio, lado, radio)

	# 4. Grietas de energía: un rayo rasante a cada lado y chispazos que brotan del piso.
	for lado in [-1.0, 1.0]:
		_rayo(escena, sitio + Vector3(0.3 * lado, 0.05, 0.0), sitio + Vector3(radio * lado, 0.05, 0.0), 0.11, 0.5, 3.0)
		for i in range(1, 5):
			var x = float(i) * radio * 0.24 * lado
			var tiempo = 0.05 + float(i) * 0.06
			var alto = 1.7 - float(i) * 0.25
			escena.get_tree().create_timer(tiempo).timeout.connect(func():
				if is_instance_valid(escena):
					_rayo(escena, sitio + Vector3(x, 0.02, 0.0), sitio + Vector3(x + 0.25 * lado, alto, 0.0), 0.1, 0.35, 2.0))

	# 5. Una hilera de púas de roca revienta el piso y barre hacia los lados.
	for lado in [-1.0, 1.0]:
		_puas_de_piso(escena, sitio, lado, radio * 1.9)

	# 6. El piso se fragmenta: trozos de roca que saltan y motas de energía.
	_rafaga_rocas(escena, sitio, radio)
	_rafaga(escena, sitio, {
		"cantidad": 34, "vida": 0.7, "direccion": Vector3.UP, "apertura": 70.0,
		"v_min": 4.0, "v_max": 11.0, "gravedad": Vector3(0, -16, 0), "brillo": true,
		"tam_min": 0.06, "tam_max": 0.16, "tam_fin": 0.2,
		"desde_color": Color(0.7, 0.9, 1.0, 1.0), "hasta_color": Color(0.2, 0.45, 1.0, 0.0)})
	sacudir(desde, 0.24, 0.5)


const COLOR_ONDA = Color(0.12, 0.45, 1.0)
const COLOR_ONDA_NUCLEO = Color(0.88, 0.96, 1.0)
const PALETA_RAYO = "res://addons/arcflux_fx/palettes/blue.tres"

# Frente de la onda: una media luna vertical, pegada al piso, que corre hacia un lado.
# Es más gruesa abajo y se afina hacia arriba, como la onda de choque de un golpe al suelo.
const SHADER_FRENTE = """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;
uniform vec4 color : source_color = vec4(0.25, 0.55, 1.0, 1.0);
uniform vec4 nucleo : source_color = vec4(0.88, 0.96, 1.0, 1.0);
uniform float lado = 1.0;
uniform float alfa = 1.0;
uniform float grueso = 0.3;
uniform float simetrica = 0.0;
uniform float brillo = 1.7;
void fragment() {
	vec2 q = vec2((UV.x - 0.5) * 2.0 * lado, 1.0 - UV.y);
	if (simetrica > 0.5) {
		q.y = abs((1.0 - UV.y) * 2.0 - 1.0);
	}
	float fuera = q.x * q.x * 0.85 + q.y * q.y;
	vec2 r = vec2(q.x + grueso, q.y);
	float dentro = r.x * r.x * 0.85 + r.y * r.y;
	float forma = smoothstep(1.0, 0.9, fuera) * smoothstep(0.92, 1.05, dentro);
	float calor = smoothstep(0.55, 1.0, fuera);
	vec3 c = mix(color.rgb, nucleo.rgb, calor * 0.55);
	float altura = 1.0 - q.y * 0.45;
	ALBEDO = c * brillo;
	ALPHA = clamp(forma * altura * alfa, 0.0, 1.0);
}
"""

static var _shader_frente: Shader = null


static func _frente_onda(escena: Node, sitio: Vector3, lado: float, radio: float) -> void:
	if _shader_frente == null:
		_shader_frente = Shader.new()
		_shader_frente.code = SHADER_FRENTE
	var ancho = 3.2
	var alto = 2.6
	var cuadro = QuadMesh.new()
	cuadro.size = Vector2(ancho, alto)
	var material = ShaderMaterial.new()
	material.shader = _shader_frente
	material.set_shader_parameter("color", COLOR_ONDA)
	material.set_shader_parameter("nucleo", COLOR_ONDA_NUCLEO)
	material.set_shader_parameter("lado", lado)
	var malla = MeshInstance3D.new()
	malla.mesh = cuadro
	malla.material_override = material
	malla.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	escena.add_child(malla)
	# El borde de abajo del cuadro queda en el piso.
	malla.global_position = sitio + Vector3(0.0, alto * 0.5, 0.1)
	malla.scale = Vector3(1.0, 0.45, 1.0)
	var segundos = 0.62
	var tween = malla.create_tween().set_parallel(true)
	tween.tween_property(malla, "global_position:x", sitio.x + lado * radio, segundos).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(malla, "scale:y", 1.0, segundos * 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_method(func(v): material.set_shader_parameter("alfa", v), 1.0, 0.0, segundos).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.chain().tween_callback(malla.queue_free)


# Un rayo de ArcFlux entre dos puntos (azul).
static func _rayo(escena: Node, desde: Vector3, hasta: Vector3, grosor: float, persistencia: float, ramas: float) -> void:
	var rayo = ArcfluxBolt3D.new()
	rayo.palette = load(PALETA_RAYO)
	rayo.autoplay = false
	rayo.one_shot = true
	rayo.free_on_finish = true
	rayo.width = grosor
	rayo.branches = ramas
	rayo.afterglow = persistencia
	rayo.light_energy = 2.0
	rayo.impact_sparks = 10
	rayo.impact_flare_size = 1.0 if grosor < 0.2 else 2.2
	rayo.source_flare = grosor >= 0.2
	escena.add_child(rayo)
	rayo.strike(desde, hasta)


static func _luz_destello(escena: Node, posicion: Vector3, color: Color, energia: float, alcance: float, segundos: float) -> void:
	var luz = OmniLight3D.new()
	luz.light_color = color
	luz.light_energy = energia
	luz.omni_range = alcance
	luz.shadow_enabled = false
	escena.add_child(luz)
	luz.global_position = posicion
	var tween = luz.create_tween()
	tween.tween_property(luz, "light_energy", 0.0, segundos).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_callback(luz.queue_free)


# Púas de roca que brotan del piso una tras otra, alejándose del golpe, como el
# barrido de escombros de la onda. Cada una sube rápido, se queda un instante y se hunde.
static func _puas_de_piso(escena: Node, sitio: Vector3, lado: float, alcance: float) -> void:
	var material = StandardMaterial3D.new()
	material.albedo_color = Color(0.42, 0.44, 0.6)
	material.emission_enabled = true
	material.emission = Color(0.2, 0.5, 1.0)
	material.emission_energy_multiplier = 0.8
	var separacion = 0.5
	var cuantas = int(alcance / separacion)
	for i in range(cuantas):
		var x = 0.5 + float(i) * separacion
		var alto = randf_range(0.9, 1.7) * (1.15 - 0.5 * float(i) / float(cuantas))
		var base = Node3D.new()
		var cono = CylinderMesh.new()
		cono.top_radius = 0.0
		cono.bottom_radius = randf_range(0.2, 0.34)
		cono.height = alto
		cono.radial_segments = 4
		cono.rings = 1
		cono.material = material
		var malla = MeshInstance3D.new()
		malla.mesh = cono
		malla.position = Vector3(0.0, alto * 0.5, 0.0)
		malla.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		base.add_child(malla)
		base.visible = false
		escena.add_child(base)
		base.global_position = sitio + Vector3(lado * x, -0.05, 0.05)
		base.rotation = Vector3(0.0, randf_range(0.0, PI), randf_range(-0.3, 0.3) - 0.15 * lado)
		base.scale = Vector3(1.0, 0.05, 1.0)
		escena.get_tree().create_timer(0.03 * float(i)).timeout.connect(func():
			if not is_instance_valid(base):
				return
			base.visible = true
			var tween = base.create_tween()
			tween.tween_property(base, "scale:y", 1.0, 0.07).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			tween.tween_interval(0.22)
			tween.tween_property(base, "scale:y", 0.0, 0.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tween.tween_callback(base.queue_free))


# Trozos de piso que saltan: cubitos oscuros con un filo azul que giran y caen.
static func _rafaga_rocas(escena: Node, sitio: Vector3, radio: float) -> void:
	var emisor = CPUParticles3D.new()
	emisor.local_coords = true
	emisor.one_shot = true
	emisor.explosiveness = 0.95
	emisor.amount = 26
	emisor.lifetime = 0.6
	emisor.lifetime_randomness = 0.2
	emisor.direction = Vector3.UP
	emisor.spread = 62.0
	emisor.scale_amount_curve = _curva(1.0, 0.0)
	emisor.initial_velocity_min = 3.0
	emisor.initial_velocity_max = 8.0
	emisor.gravity = Vector3(0, -22, 0)
	emisor.angular_velocity_min = -540.0
	emisor.angular_velocity_max = 540.0
	emisor.scale_amount_min = 0.5
	emisor.scale_amount_max = 1.5
	emisor.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	emisor.emission_box_extents = Vector3(radio * 0.35, 0.05, 0.1)
	var malla = BoxMesh.new()
	malla.size = Vector3(0.34, 0.22, 0.14)
	var material = StandardMaterial3D.new()
	material.albedo_color = Color(0.5, 0.47, 0.66)
	material.emission_enabled = true
	material.emission = Color(0.25, 0.55, 1.0)
	material.emission_energy_multiplier = 0.6
	malla.material = material
	emisor.mesh = malla
	emisor.finished.connect(emisor.queue_free)
	escena.add_child(emisor)
	emisor.global_position = sitio
	emisor.emitting = true


# El enemigo cae y su fervor sube hacia el jugador: motas violeta que se elevan
# y un anillo suave (el mismo violeta de la barra de fervor del HUD).
static func fervor(desde: Node, posicion: Vector3) -> void:
	var escena = _escena(desde)
	if escena == null:
		return
	var sitio = posicion + Vector3(0.0, 0.0, Z_FRENTE)
	_rafaga(escena, sitio, {
		"cantidad": 16, "vida": 0.9, "direccion": Vector3.UP, "apertura": 55.0,
		"v_min": 1.5, "v_max": 4.0, "gravedad": Vector3(0, 2.0, 0), "brillo": true,
		"tam_min": 0.1, "tam_max": 0.2, "tam_fin": 0.3,
		"desde_color": Color(0.8, 0.55, 1.0, 1.0), "hasta_color": Color(0.5, 0.2, 0.9, 0.0)})
	anillo(desde, sitio, Color(0.65, 0.35, 1.0, 0.8), 1.3, 0.45, false, 0.1)


# ---------------------------------------------------------------------------
# ATAQUE ESPECIAL del jugador: espadazo de llamas (carga corta + llamarada)
# ---------------------------------------------------------------------------
# Trampas de fuego del suelo (la galería nueva)
# ---------------------------------------------------------------------------

# Columna de fuego de piso a techo. Todo se mide en metros (ancho_m, alto_m) para que
# las lenguas tengan el mismo tamaño aunque la columna sea alta: ancha y brillante
# abajo, con lenguas que se desgarran y suben, y al llegar al techo se abre y se apaga.
# "altura" (0 a 1) la hace crecer, "alfa" la apaga, "fondo" (0 o 1) la vuelve la capa
# de atrás (más roja y más ancha).
const SHADER_COLUMNA = """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;
uniform float alfa = 1.0;
uniform float altura = 1.0;
uniform float intensidad = 1.8;
uniform float ancho_m = 2.0;
uniform float alto_m = 6.0;
uniform float semilla = 0.0;
uniform float fondo = 0.0;
float azar(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}
float ruido(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(azar(i), azar(i + vec2(1.0, 0.0)), f.x), mix(azar(i + vec2(0.0, 1.0)), azar(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.55;
	for (int i = 0; i < 5; i++) {
		v += a * ruido(p);
		p = p * 2.03 + vec2(3.1, 5.7);
		a *= 0.5;
	}
	return v;
}
void fragment() {
	float t = TIME + semilla;
	float x = (UV.x - 0.5) * 2.0;
	float h = 1.0 - UV.y;                          // 0 en el suelo, 1 en el techo
	float hm = h * alto_m;                         // altura en metros
	float y = clamp(h / max(altura, 0.05), 0.0, 1.2);
	// el aire caliente la va torciendo, más cuanto más arriba
	float torcer = (fbm(vec2(hm * 0.5 - t * 2.0, semilla * 5.0 + 1.0)) - 0.5) * 1.1 * smoothstep(0.0, 0.9, y);
	float xx = x + torcer;
	// forma: ancha en la base, más fina arriba, y se abre al pegar con el techo
	float ancho_f = mix(0.95, 0.5, smoothstep(0.0, 0.85, y));
	ancho_f += 0.9 * smoothstep(0.9, 1.0, h) * step(0.99, altura);
	float n = fbm(vec2(xx * ancho_m * 1.3, hm * 0.8 - t * 4.2));
	float n2 = fbm(vec2(xx * ancho_m * 3.0 + 7.0, hm * 1.7 - t * 7.5));
	float borde = ancho_f * (0.55 + 0.9 * n);
	float cuerpo = smoothstep(borde, borde * 0.2, abs(xx));
	// la punta se deshace en lenguas sueltas
	cuerpo *= smoothstep(1.12, 0.62, y + (n2 - 0.5) * 0.55);
	cuerpo *= step(h, altura);
	// brasa viva en la base (charco de fuego en el piso)
	float charco = smoothstep(0.45, 0.0, hm) * smoothstep(1.0, 0.25, abs(x));
	float calor = cuerpo * (1.55 - 1.0 * smoothstep(0.0, 1.0, y) + 0.55 * n2) + charco * 0.8;
	vec3 c = mix(vec3(0.42, 0.03, 0.0), vec3(1.0, 0.33, 0.03), smoothstep(0.1, 0.55, calor));
	c = mix(c, vec3(1.0, 0.78, 0.22), smoothstep(0.55, 1.0, calor));
	c = mix(c, vec3(1.0, 0.97, 0.85), smoothstep(1.05, 1.45, calor));
	c = mix(c, c * vec3(1.0, 0.5, 0.35), fondo);
	ALBEDO = c * intensidad * mix(1.0, 0.55, fondo);
	ALPHA = clamp(cuerpo * 1.5 + charco * 0.6, 0.0, 1.0) * alfa * mix(1.0, 0.7, fondo);
}
"""

static var _shader_columna: Shader = null


static func _material_columna(ancho: float, alto: float, semilla: float, fondo: float, intensidad: float, altura: float) -> ShaderMaterial:
	if _shader_columna == null:
		_shader_columna = Shader.new()
		_shader_columna.code = SHADER_COLUMNA
	var material = ShaderMaterial.new()
	material.shader = _shader_columna
	material.set_shader_parameter("ancho_m", ancho)
	material.set_shader_parameter("alto_m", alto)
	material.set_shader_parameter("semilla", semilla)
	material.set_shader_parameter("fondo", fondo)
	material.set_shader_parameter("intensidad", intensidad)
	material.set_shader_parameter("altura", altura)
	material.set_shader_parameter("alfa", 1.0)
	return material


static func _capa_columna(raiz: Node3D, ancho: float, alto: float, material: ShaderMaterial, z: float) -> void:
	var cuadro = QuadMesh.new()
	cuadro.size = Vector2(ancho, alto)
	var malla = MeshInstance3D.new()
	malla.mesh = cuadro
	malla.material_override = material
	malla.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	malla.position = Vector3(0.0, alto * 0.5, z)
	raiz.add_child(malla)


static func _brasas(raiz: Node3D, cantidad: int, vida: float, v_min: float, v_max: float, ancho: float, local: bool) -> CPUParticles3D:
	var brasas = CPUParticles3D.new()
	brasas.local_coords = local
	brasas.amount = cantidad
	brasas.lifetime = vida
	brasas.direction = Vector3.UP
	brasas.spread = 20.0
	brasas.initial_velocity_min = v_min
	brasas.initial_velocity_max = v_max
	brasas.gravity = Vector3(0, -1.0, 0)
	brasas.scale_amount_min = 0.05
	brasas.scale_amount_max = 0.16
	brasas.scale_amount_curve = _curva(1.0, 0.1)
	brasas.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	brasas.emission_box_extents = Vector3(ancho * 0.4, 0.05, 0.1)
	var malla = QuadMesh.new()
	malla.size = Vector2(1.0, 1.0)
	var mat = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = _textura_suave()
	malla.material = mat
	brasas.mesh = malla
	var degradado = Gradient.new()
	degradado.colors = PackedColorArray([Color(1.0, 0.8, 0.3, 1.0), Color(1.0, 0.22, 0.02, 0.0)])
	brasas.color_ramp = degradado
	raiz.add_child(brasas)
	brasas.emitting = true
	return brasas


# Aviso de la trampa: la grieta se pone al rojo vivo, saltan brasas y asoman llamitas
# bajas que van creciendo. Dura "segundos" y se borra sola.
static func trampa_aviso(desde: Node, pos: Vector3, ancho: float, segundos: float, alto: float = 3.0) -> Node3D:
	var escena = _escena(desde)
	if escena == null:
		return null
	var raiz = Node3D.new()
	escena.add_child(raiz)
	raiz.global_position = pos + Vector3(0.0, 0.0, Z_FRENTE)
	var grieta = MeshInstance3D.new()
	var cuadro = QuadMesh.new()
	cuadro.size = Vector2(ancho * 1.8, 0.85)
	var material = StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.albedo_texture = _textura_suave()
	material.albedo_color = Color(1.0, 0.3, 0.05, 0.0)
	cuadro.material = material
	grieta.mesh = cuadro
	grieta.position = Vector3(0.0, 0.18, 0.0)
	grieta.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	raiz.add_child(grieta)
	var llamitas = _material_columna(ancho, alto, 1.7, 0.0, 1.5, 0.04)
	_capa_columna(raiz, ancho * 1.9, alto, llamitas, 0.02)
	var luz = OmniLight3D.new()
	luz.light_color = Color(1.0, 0.4, 0.1)
	luz.light_energy = 0.0
	luz.omni_range = 4.0
	luz.shadow_enabled = false
	luz.position = Vector3(0.0, 0.6, 0.6)
	raiz.add_child(luz)
	_brasas(raiz, 18, 0.8, 0.6, 2.2, ancho, true)
	var tween = raiz.create_tween().set_parallel(true)
	tween.tween_property(material, "albedo_color:a", 1.0, segundos).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_property(luz, "light_energy", 2.6, segundos).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_method(func(v): llamitas.set_shader_parameter("altura", v), 0.04, 0.17, segundos).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.chain().tween_callback(raiz.queue_free)
	return raiz


# La erupción: una columna de fuego de piso a techo (dos capas para dar profundidad),
# un charco brillante en el suelo, lluvia de brasas, luz que baila y un temblor corto.
static func trampa_llamas(desde: Node, pos: Vector3, ancho: float, alto: float, segundos: float) -> Node3D:
	var escena = _escena(desde)
	if escena == null:
		return null
	var raiz = Node3D.new()
	escena.add_child(raiz)
	raiz.global_position = pos + Vector3(0.0, 0.0, Z_FRENTE)
	var atras = _material_columna(ancho, alto, 3.7, 1.0, 1.6, 0.05)
	var frente = _material_columna(ancho, alto, 0.0, 0.0, 1.9, 0.05)
	_capa_columna(raiz, ancho * 2.9, alto, atras, -0.05)
	_capa_columna(raiz, ancho * 2.1, alto, frente, 0.05)
	var luz = OmniLight3D.new()
	luz.light_color = Color(1.0, 0.5, 0.15)
	luz.light_energy = 5.5
	luz.omni_range = maxf(7.0, alto * 1.3)
	luz.shadow_enabled = false
	luz.position = Vector3(0.0, alto * 0.35, 0.9)
	raiz.add_child(luz)
	var chispas = _brasas(raiz, 70, 1.0, 2.5, alto * 1.5, ancho, false)
	sacudir(desde, 0.07, 0.22)
	var crecer = 0.18
	var tween = raiz.create_tween()
	tween.tween_method(func(v) -> void:
		atras.set_shader_parameter("altura", v)
		frente.set_shader_parameter("altura", v), 0.05, 1.0, crecer)
	tween.parallel().tween_property(luz, "light_energy", 6.5, crecer)
	tween.tween_interval(maxf(segundos - crecer - 0.3, 0.05))
	tween.tween_method(func(v) -> void:
		atras.set_shader_parameter("alfa", v)
		frente.set_shader_parameter("alfa", v), 1.0, 0.0, 0.3)
	tween.parallel().tween_property(luz, "light_energy", 0.0, 0.3)
	tween.tween_callback(func() -> void: chispas.emitting = false)
	tween.tween_interval(1.0)
	tween.tween_callback(raiz.queue_free)
	return raiz


# ---------------------------------------------------------------------------

const PALETA_FUEGO = "res://vfx_paletas/fuego.tres"

# La llamarada: una media luna de fuego con lenguas que se agitan hacia atrás.
# El calor (negro-rojo-naranja-amarillo-blanco) sale del ruido; no usa texturas.
const SHADER_LLAMA = """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;
uniform float lado = 1.0;
uniform float alfa = 1.0;
uniform float intensidad = 1.7;
float azar(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}
float ruido(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(azar(i), azar(i + vec2(1.0, 0.0)), f.x), mix(azar(i + vec2(0.0, 1.0)), azar(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.55;
	for (int i = 0; i < 4; i++) {
		v += a * ruido(p);
		p = p * 2.03 + vec2(7.3, 1.7);
		a *= 0.5;
	}
	return v;
}
void fragment() {
	vec2 q = vec2((UV.x - 0.5) * 2.0 * lado, (0.5 - UV.y) * 2.0);
	// Las lenguas corren hacia atrás (contra el avance) y suben un poco.
	vec2 flujo = vec2(q.x * 2.6 + TIME * 6.0, q.y * 2.2 - TIME * 1.2);
	float n = fbm(flujo);
	float fuera = q.x * q.x * 0.8 + q.y * q.y;
	vec2 r = vec2(q.x + 0.5, q.y * 1.05);
	float dentro = r.x * r.x * 0.8 + r.y * r.y;
	float cuerpo = smoothstep(1.0, 0.55, fuera) * smoothstep(0.5, 0.98, dentro);
	// La cola: lenguas que se estiran hacia atrás desde la media luna.
	float cola = smoothstep(0.0, -0.45, q.x) * smoothstep(-1.0, -0.55, q.x) * smoothstep(0.85, 0.15, abs(q.y)) * smoothstep(0.35, 0.8, n) * 0.9;
	float calor = clamp(cuerpo * (0.55 + 0.9 * n) + cola * 0.6, 0.0, 1.4);
	float forma = clamp(cuerpo * (0.4 + 1.2 * n) + cola, 0.0, 1.0);
	vec3 c = mix(vec3(0.45, 0.04, 0.0), vec3(1.0, 0.35, 0.03), smoothstep(0.1, 0.5, calor));
	c = mix(c, vec3(1.0, 0.8, 0.25), smoothstep(0.5, 0.9, calor));
	c = mix(c, vec3(1.0, 0.98, 0.85), smoothstep(0.95, 1.3, calor));
	ALBEDO = c * intensidad;
	ALPHA = clamp(forma * 1.4, 0.0, 1.0) * alfa;
}
"""

static var _shader_llama: Shader = null


# Crea la llamarada y la devuelve para que quien la dispara la mueva. Lleva su
# luz y un rastro de brasas; se apaga con fin_llamarada().
static func llamarada(desde: Node, posicion: Vector3, lado: float) -> Node3D:
	var escena = _escena(desde)
	if escena == null:
		return null
	if _shader_llama == null:
		_shader_llama = Shader.new()
		_shader_llama.code = SHADER_LLAMA
	var raiz = Node3D.new()
	var cuadro = QuadMesh.new()
	cuadro.size = Vector2(3.4, 3.0)
	var material = ShaderMaterial.new()
	material.shader = _shader_llama
	material.set_shader_parameter("lado", lado)
	var malla = MeshInstance3D.new()
	malla.name = "Fuego"
	malla.mesh = cuadro
	malla.material_override = material
	malla.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	malla.position = Vector3(-lado * 0.9, 0.0, 0.0)
	raiz.add_child(malla)
	var luz = OmniLight3D.new()
	luz.name = "Luz"
	luz.light_color = Color(1.0, 0.55, 0.2)
	luz.light_energy = 3.5
	luz.omni_range = 7.0
	luz.shadow_enabled = false
	raiz.add_child(luz)
	# Rastro de brasas: se quedan en el mundo mientras la llama sigue de largo.
	var brasas = CPUParticles3D.new()
	brasas.name = "Brasas"
	brasas.local_coords = false
	brasas.amount = 48
	brasas.lifetime = 0.55
	brasas.direction = Vector3(-lado, 0.35, 0.0)
	brasas.spread = 38.0
	brasas.initial_velocity_min = 1.0
	brasas.initial_velocity_max = 4.0
	brasas.gravity = Vector3(0, 2.5, 0)
	brasas.scale_amount_min = 0.1
	brasas.scale_amount_max = 0.24
	brasas.scale_amount_curve = _curva(1.0, 0.1)
	brasas.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	brasas.emission_box_extents = Vector3(0.2, 1.1, 0.3)
	var malla_brasa = QuadMesh.new()
	malla_brasa.size = Vector2(1.0, 1.0)
	var mat_brasa = StandardMaterial3D.new()
	mat_brasa.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat_brasa.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat_brasa.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat_brasa.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat_brasa.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat_brasa.billboard_keep_scale = true
	mat_brasa.vertex_color_use_as_albedo = true
	mat_brasa.albedo_texture = _textura_suave()
	malla_brasa.material = mat_brasa
	brasas.mesh = malla_brasa
	var degradado = Gradient.new()
	degradado.colors = PackedColorArray([Color(1.0, 0.8, 0.3, 1.0), Color(1.0, 0.25, 0.02, 0.0)])
	brasas.color_ramp = degradado
	raiz.add_child(brasas)
	escena.add_child(raiz)
	raiz.global_position = posicion + Vector3(0.0, 0.0, Z_FRENTE)
	brasas.emitting = true
	return raiz


# La llamarada se acaba: se apaga, deja de soltar brasas y se borra sola.
static func fin_llamarada(llama: Node3D) -> void:
	if llama == null or not is_instance_valid(llama):
		return
	var malla = llama.get_node_or_null("Fuego") as MeshInstance3D
	var luz = llama.get_node_or_null("Luz") as OmniLight3D
	var brasas = llama.get_node_or_null("Brasas") as CPUParticles3D
	if brasas != null:
		brasas.emitting = false
	var tween = llama.create_tween().set_parallel(true)
	if malla != null:
		var material = malla.material_override as ShaderMaterial
		tween.tween_method(func(v): material.set_shader_parameter("alfa", v), 1.0, 0.0, 0.25)
	if luz != null:
		tween.tween_property(luz, "light_energy", 0.0, 0.25)
	tween.chain().tween_interval(0.6)
	tween.chain().tween_callback(llama.queue_free)


# La carga: brasas que se meten hacia el pecho, un brillo que crece y una luz que sube.
static func carga_especial(desde: Node, lado: float, segundos: float) -> void:
	var escena = _escena(desde)
	if escena == null:
		return
	var pecho = desde.global_position + Vector3(lado * 0.35, 1.15, Z_FRENTE)
	var brasas = CPUParticles3D.new()
	brasas.local_coords = true
	brasas.one_shot = false
	brasas.amount = 80
	brasas.lifetime = 0.28
	brasas.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE_SURFACE
	brasas.emission_sphere_radius = 1.5
	brasas.direction = Vector3.ZERO
	brasas.spread = 180.0
	brasas.initial_velocity_min = 0.0
	brasas.initial_velocity_max = 0.5
	brasas.radial_accel_min = -34.0
	brasas.radial_accel_max = -34.0
	brasas.gravity = Vector3.ZERO
	brasas.scale_amount_min = 0.16
	brasas.scale_amount_max = 0.34
	brasas.scale_amount_curve = _curva(0.6, 1.0)
	var malla = QuadMesh.new()
	malla.size = Vector2(1.0, 1.0)
	var material = StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	material.billboard_keep_scale = true
	material.vertex_color_use_as_albedo = true
	material.albedo_texture = _textura_suave()
	malla.material = material
	brasas.mesh = malla
	var degradado = Gradient.new()
	degradado.colors = PackedColorArray([Color(1.0, 0.45, 0.08, 0.0), Color(1.0, 0.85, 0.35, 1.0)])
	brasas.color_ramp = degradado
	escena.add_child(brasas)
	brasas.global_position = pecho
	brasas.emitting = true
	desde.get_tree().create_timer(segundos).timeout.connect(func() -> void:
		if is_instance_valid(brasas):
			brasas.emitting = false
			brasas.get_tree().create_timer(0.4).timeout.connect(brasas.queue_free))
	# El brillo que se va juntando en el arma.
	_rafaga(escena, pecho, {
		"cantidad": 1, "vida": segundos, "direccion": Vector3.UP, "apertura": 0.0,
		"v_min": 0.0, "v_max": 0.0, "tam_min": 1.5, "tam_max": 1.5, "tam_inicio": 0.15, "tam_fin": 1.0,
		"brillo": true,
		"desde_color": Color(1.0, 0.5, 0.1, 0.2), "hasta_color": Color(1.0, 0.85, 0.4, 0.9)})
	# La luz sube mientras carga.
	var luz = OmniLight3D.new()
	luz.light_color = Color(1.0, 0.55, 0.2)
	luz.light_energy = 0.0
	luz.omni_range = 6.0
	luz.shadow_enabled = false
	escena.add_child(luz)
	luz.global_position = pecho
	var tween = luz.create_tween()
	tween.tween_property(luz, "light_energy", 4.5, segundos).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_property(luz, "light_energy", 0.0, 0.2)
	tween.tween_callback(luz.queue_free)


# Lanzar el espadazo: destello de fuego en el pecho, anillo y un tajo grande de llamas.
static func lanzar_especial(desde: Node, lado: float) -> void:
	var escena = _escena(desde)
	if escena == null:
		return
	var pecho = desde.global_position + Vector3(0.0, 1.1, 0.0)
	tajo(desde, pecho, lado, 0.03, 2.9, 0.3, PALETA_FUEGO)
	anillo(desde, pecho + Vector3(lado * 0.8, 0.0, 0.0), Color(1.0, 0.5, 0.12, 0.95), 2.0, 0.35, false, 0.12)
	_luz_destello(escena, pecho + Vector3(lado * 0.8, 0.2, Z_FRENTE), Color(1.0, 0.55, 0.2), 5.0, 8.0, 0.3)
	sacudir(desde, 0.1, 0.25)


# Donde pega la llama: chispazo de fuego, brasas y un temblor corto.
static func impacto_fuego(desde: Node, posicion: Vector3, lado: float) -> void:
	var escena = _escena(desde)
	if escena == null:
		return
	var impacto = EdgefluxHit3D.new()
	impacto.style = EdgefluxHit3D.Style.CRITICAL
	impacto.size = 1.5
	impacto.palette = _paleta(PALETA_FUEGO)
	impacto.free_when_finished = true
	impacto.light_energy = 2.0
	escena.add_child(impacto)
	impacto.hit(posicion + Vector3(0.0, 0.0, Z_FRENTE), Vector3(-lado, 0.2, 0.0))
	_rafaga(escena, posicion + Vector3(0.0, 0.0, Z_FRENTE), {
		"cantidad": 22, "vida": 0.6, "direccion": Vector3(lado, 0.4, 0.0), "apertura": 55.0,
		"v_min": 3.0, "v_max": 8.0, "gravedad": Vector3(0, -10, 0), "brillo": true,
		"tam_min": 0.08, "tam_max": 0.18, "tam_fin": 0.3,
		"desde_color": Color(1.0, 0.8, 0.3, 1.0), "hasta_color": Color(1.0, 0.25, 0.02, 0.0)})
	sacudir(desde, 0.07, 0.16)


# El rugido del jefe: un anillo bajo y polvo que se levanta alrededor de sus pies.
static func rugido(desde: Node, pies: Vector3) -> void:
	var escena = _escena(desde)
	if escena == null:
		return
	var base = pies + Vector3(0.0, 0.05, 0.0)
	anillo(desde, base, Color(0.45, 0.7, 1.0, 0.7), 3.2, 0.7, true, 0.08)
	sacudir(desde, 0.06, 0.45)
