extends Area3D
# Trampa de fuego del suelo: cada cierto tiempo la grieta se pone al rojo (aviso)
# y después sale una columna de llamas que quema a quien esté encima.
# El aviso da tiempo para saltarla o pasar antes de que brote.
@export var periodo = 3.6          # segundos de todo el ciclo
@export var aviso = 0.9            # cuánto brilla la grieta antes de brotar
@export var activa = 0.9           # cuánto dura la columna de fuego
@export var desfase = 0.0          # para que varias trampas no suenen a la vez
@export var danio = 3
@export var ancho = 1.3
@export var alto = 5.9             # de piso a techo en el pasillo (13.26 - 7.33)
@export var empuje = 6.0           # cuánto lo lanza hacia un lado al quemarlo
@export var distancia_vfx = 30.0   # solo se ven los efectos si el jugador está cerca

enum Fase {QUIETA, AVISO, FUEGO}
var fase = Fase.QUIETA
var _reloj = 0.0
var _quemado = false


func _ready():
	var forma = CollisionShape3D.new()
	var caja = BoxShape3D.new()
	caja.size = Vector3(ancho, alto, 2.5)
	forma.shape = caja
	forma.position = Vector3(0.0, alto * 0.5, 0.0)
	add_child(forma)
	_reloj = fposmod(desfase, periodo)
	_cambiar(_fase_para(_reloj))


func _physics_process(delta):
	_reloj = fposmod(_reloj + delta, periodo)
	var nueva = _fase_para(_reloj)
	if nueva != fase:
		_cambiar(nueva)
	if fase == Fase.FUEGO and not _quemado:
		for cuerpo in get_overlapping_bodies():
			if cuerpo.is_in_group("jugador"):
				_quemar(cuerpo)


func _fase_para(t):
	if t >= periodo - activa:
		return Fase.FUEGO
	if t >= periodo - activa - aviso:
		return Fase.AVISO
	return Fase.QUIETA


func _cambiar(nueva):
	fase = nueva
	if nueva == Fase.AVISO:
		_quemado = false
		if _cerca():
			Vfx.trampa_aviso(self, global_position, ancho, aviso, alto)
	elif nueva == Fase.FUEGO:
		if _cerca():
			Vfx.trampa_llamas(self, global_position, ancho, alto, activa)
			Sonido.reproducir(self, "espada_aire", global_position)


func _cerca():
	var jugador = get_tree().get_first_node_in_group("jugador") as Node3D
	return jugador != null and absf(jugador.global_position.x - global_position.x) <= distancia_vfx


func _quemar(cuerpo):
	if "muerto" in cuerpo and cuerpo.muerto:
		return
	_quemado = true
	var salud = cuerpo.get_node_or_null("Salud")
	if salud != null:
		salud.recibir_golpe(danio)
	var lado = 1.0 if cuerpo.global_position.x >= global_position.x else -1.0
	if "empuje" in cuerpo:
		# El empuje del personaje no decae solo: se apaga con un tween corto.
		cuerpo.empuje = Vector3(lado * empuje, 0.0, 0.0)
		var tween = cuerpo.create_tween()
		tween.tween_property(cuerpo, "empuje", Vector3.ZERO, 0.3)
	if "velocity" in cuerpo:
		cuerpo.velocity.y = maxf(cuerpo.velocity.y, 5.0)
