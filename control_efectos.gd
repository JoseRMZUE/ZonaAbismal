extends Node
# Destello del golpe (Taller 5, Tarea B). Va como hijo de un enemigo: le pone
# efecto_objeto.gdshader ENCIMA de todas sus mallas y controla cuánto brilla.
#   mantener(color): brilla fijo mientras se llame (el aviso del Verdugo).
#   destello(color): un pulso que se apaga solo (cuando recibe un golpe).
#   ATURDIDO: mientras el enemigo está aturdido por un parry, brilla dorado
#   con un pulso suave todo ese tiempo (así se ve cuándo es momento de pegarle).
# El apagado usa la misma curva exponencial del Taller 4 (SistemaEventos.decaer).

@export var color_aviso = Color(1.0, 0.15, 0.1)   # rojo: "va a pegar"
@export var color_golpe = Color(1.0, 1.0, 1.0)    # blanco: "le dieron"
@export var color_parry = Color(1.0, 0.85, 0.35)  # dorado: "le desviaron el golpe"
@export var k_apagado = 10.0                      # qué tan rápido se apaga

var material = null
var intensidad = 0.0
var _k_apagado_actual = 10.0
@export var brillo_aturdido = 0.4                  # fuerza del brillo dorado mientras está aturdido
var _estados = null   # enum Estado del enemigo (solo el Verdugo lo necesita)


func _ready():
	material = ShaderMaterial.new()
	material.shader = load("res://efecto_objeto.gdshader")
	_k_apagado_actual = k_apagado
	var script_padre = get_parent().get_script()
	if script_padre != null:
		_estados = script_padre.get_script_constant_map().get("Estado")
	# owned = false: las mallas vienen de una escena instanciada (el modelo).
	for malla in get_parent().find_children("*", "MeshInstance3D", true, false):
		malla.material_overlay = material


func _process(delta):
	intensidad = SistemaEventos.decaer(intensidad, 0.0, _k_apagado_actual, delta)
	# ATURDIDO: brillo dorado sostenido, salvo que haya un destello más fuerte encima.
	if _esta_aturdido():
		var nivel = brillo_aturdido * (0.75 + 0.25 * sin(Time.get_ticks_msec() * 0.009))
		if intensidad < nivel:
			material.set_shader_parameter("color_flash", color_parry)
			intensidad = nivel
	material.set_shader_parameter("intensidad", intensidad)
	if quemando and _material_quema != null:
		_t_quema += delta
		_material_quema.set_shader_parameter("progreso", clampf(_t_quema / _dur_quema, 0.0, 1.0))


# CALCINADO: el cuerpo se quema de los pies a la cabeza y queda en carbón. Se
# llama al final de la muerte; cuando termina, el enemigo se deshace en ceniza.
var quemando = false
var _t_quema = 0.0
var _dur_quema = 1.0
var _material_quema = null

func quemar(segundos):
	if quemando:
		return
	quemando = true
	_t_quema = 0.0
	_dur_quema = maxf(segundos, 0.1)
	var padre = get_parent()
	var alto = 0.0
	var mallas = padre.find_children("*", "MeshInstance3D", true, false)
	for malla in mallas:
		var caja = malla.global_transform * malla.get_aabb()
		alto = maxf(alto, caja.end.y - padre.global_position.y)
	_material_quema = ShaderMaterial.new()
	_material_quema.shader = load("res://quemar_objeto.gdshader")
	_material_quema.set_shader_parameter("base_y", padre.global_position.y)
	_material_quema.set_shader_parameter("alto", clampf(alto, 0.5, 5.0))
	_material_quema.set_shader_parameter("progreso", 0.0)
	for malla in mallas:
		malla.material_overlay = _material_quema


func mantener(color):
	material.set_shader_parameter("color_flash", color)
	intensidad = 1.0
	_k_apagado_actual = k_apagado


func destello(color, fuerza = 1.0, duracion = -1.0):
	material.set_shader_parameter("color_flash", color)
	intensidad = fuerza
	# Duración hasta que quede el 5% del brillo inicial. Con -1 conserva
	# el decaimiento exponencial configurado originalmente para otros actores.
	_k_apagado_actual = -log(0.05) / duracion if duracion > 0.0 else k_apagado


# Hermano y Jefe llevan `aturdido_restante`; el Verdugo usa el estado ATURDIDO.
func _esta_aturdido():
	var padre = get_parent()
	if "muerto" in padre and padre.muerto:
		return false
	if "aturdido_restante" in padre:
		return padre.aturdido_restante > 0.001
	if _estados != null and "estado" in padre and _estados.has("ATURDIDO"):
		return padre.estado == _estados["ATURDIDO"]
	return false
