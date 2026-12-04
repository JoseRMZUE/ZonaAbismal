extends StaticBody3D
# Reja de energía dorada que sella un paso (el túnel entre la sala del Verdugo
# y el salón del jefe). Cerrada: bloquea el paso y brilla; abierta: se apaga y
# deja pasar. La mueve flujo_zona.gd con abrir() y cerrar().
signal se_abrio
signal se_cerro

@export var cerrada = true
@export var ancho_visual = 1.4          # lo que se ve de lado (en x)
@export var alto = 3.0
@export var grosor = 0.5                # lo que bloquea de verdad (en x)
@export var aviso = "La reja está sellada."

var _forma: CollisionShape3D = null
var _malla: MeshInstance3D = null
var _material: ShaderMaterial = null
var _luz: OmniLight3D = null
var _zona: Area3D = null
var _espera_aviso = 0.0
var _tween: Tween = null
var _alfa = 0.0

const SHADER = """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;
uniform float alfa = 1.0;
void fragment() {
	float x = fract(UV.x * 5.0);
	float barra = smoothstep(0.16, 0.0, abs(x - 0.5));
	float borde = smoothstep(0.0, 0.1, UV.y) * smoothstep(1.0, 0.9, UV.y);
	float onda = 0.75 + 0.25 * sin(TIME * 3.0 + UV.y * 12.0 + UV.x * 6.0);
	float lados = smoothstep(0.0, 0.18, UV.x) * smoothstep(1.0, 0.82, UV.x);
	float brillo = (0.18 + 0.82 * barra) * onda;
	ALBEDO = vec3(1.0, 0.72, 0.2) * brillo * 1.6;
	ALPHA = clamp(brillo, 0.0, 1.0) * borde * lados * alfa;
}
"""


func _ready():
	_forma = CollisionShape3D.new()
	var caja = BoxShape3D.new()
	caja.size = Vector3(grosor, alto, 2.0)
	_forma.shape = caja
	add_child(_forma)
	var cuadro = QuadMesh.new()
	cuadro.size = Vector2(ancho_visual, alto)
	var sombreado = Shader.new()
	sombreado.code = SHADER
	_material = ShaderMaterial.new()
	_material.shader = sombreado
	_malla = MeshInstance3D.new()
	_malla.mesh = cuadro
	_malla.material_override = _material
	_malla.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_malla.position = Vector3(0.0, 0.0, 0.4)
	add_child(_malla)
	_luz = OmniLight3D.new()
	_luz.light_color = Color(1.0, 0.65, 0.2)
	_luz.light_energy = 1.6
	_luz.omni_range = 4.5
	_luz.shadow_enabled = false
	_luz.position = Vector3(0.0, 0.0, 1.0)
	add_child(_luz)
	# Para avisar al jugador cuando se acerca a una reja cerrada.
	_zona = Area3D.new()
	var zona_forma = CollisionShape3D.new()
	var zona_caja = BoxShape3D.new()
	zona_caja.size = Vector3(grosor + 1.6, alto, 3.0)
	zona_forma.shape = zona_caja
	_zona.add_child(zona_forma)
	add_child(_zona)
	_zona.body_entered.connect(_al_acercarse)
	_aplicar(cerrada, false)


func _process(delta):
	_espera_aviso = maxf(_espera_aviso - delta, 0.0)


func abrir():
	if not cerrada:
		return
	cerrada = false
	_aplicar(false, true)
	se_abrio.emit()


func cerrar():
	if cerrada:
		return
	cerrada = true
	_aplicar(true, true)
	se_cerro.emit()


func _aplicar(esta_cerrada, animado):
	# El bloqueo cambia de inmediato; solo el brillo se anima.
	_forma.set_deferred("disabled", not esta_cerrada)
	if _tween != null:
		_tween.kill()
	var alfa_final = 1.0 if esta_cerrada else 0.0
	var energia_final = 1.6 if esta_cerrada else 0.0
	if animado:
		_malla.visible = true
		_tween = create_tween().set_parallel(true)
		_tween.tween_method(_poner_alfa, _alfa, alfa_final, 0.6)
		_tween.tween_property(_luz, "light_energy", energia_final, 0.6)
		if not esta_cerrada:
			_tween.chain().tween_callback(func(): _malla.visible = false)
	else:
		_poner_alfa(alfa_final)
		_luz.light_energy = energia_final
		_malla.visible = esta_cerrada


func _poner_alfa(valor):
	_alfa = valor
	_material.set_shader_parameter("alfa", valor)


func _al_acercarse(cuerpo):
	if not cerrada or not cuerpo.is_in_group("jugador"):
		return
	if _espera_aviso <= 0.001 and aviso != "":
		_espera_aviso = 2.5
		get_tree().call_group("hud", "mensaje", aviso, 2.5)
