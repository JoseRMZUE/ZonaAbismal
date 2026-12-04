extends CharacterBody3D

signal jefe_vencido
signal jefe_ataque_inminente(tipo: String, duracion: float)
 
enum Accion { ATACAR, CARGAR, DEFENDER, GOLPE_FUERTE, CURARSE }

@export_group("Combate")
@export var ritmo: float = 1.4
@export var danio: int = 1
@export var vida: int = 50
@export var vida_baja: int = 25
@export var curas: int = 0
@export var cura: int = 0
@export var aturdimiento: float = 1.5
@export var alcance_ataque: float = 2.0
@export var margen_parry: float = 0.15
@export var pausa_combo: float = 0.18
@export var max_ataques_combo: int = 3
@export var respiro: float = 0.55          # pausa tras un ataque suelto (antes esperaba un ritmo completo parado)
@export var avance_ataque: float = 2.4     # m/s que se lanza hacia el jugador mientras prepara un golpe
@export_range(0.1, 1.0, 0.05) var multiplicador_velocidad_zarpazo: float = 0.75

@export_group("Golpe fuerte (onda de choque)")
@export var alcance_onda: float = 4.75             # hasta dónde llega la onda por el piso
@export var velocidad_onda: float = 10.0           # m/s a los que corre la onda
@export var ventana_parry_fuerte: float = 0.6      # el parry vale si se apretó hasta tanto antes de que llegue la onda
@export var altura_salto_esquiva: float = 0.8      # si el jugador va más alto que esto, la onda pasa por debajo

@export_group("Guardia y señales visuales")
@export var duracion_bloqueo: float = 1.15
@export var oportunidad_bloqueo: float = 0.2
@export var duracion_flash_danio: float = 0.38
@export var duracion_flash_parry: float = 0.72

@export_group("Patrones")
@export var patron: Array[int] = [0, 0, 0, 2, 0, 0, 1, 0, 0, 2, 0, 3]
@export var pesos: Array[int] = [62, 18, 20]
@export var pesos_fase_final: Array[int] = [55, 25, 20]
@export var semilla: int = 0

@export_group("Derrota")
@export var liberar_al_morir: bool = true
@export var espera_liberar: float = 4.0

@export_group("Comportamiento en sala")
@export var radio_activacion: float = 16.0
@export var velocidad_persecucion: float = 4.2
@export var velocidad_caminar: float = 2.0
@export var distancia_correr: float = 3.4
@export var duracion_persecucion: float = 0.45
@export var distancia_frenado: float = 1.0
@export var distancia_ideal: float = 1.5   # cerca del jugador se acomoda hasta aquí mientras espera su turno
@export var aceleracion_movimiento: float = 5.5
@export var distancia_perseguir: float = 2.0
@export var mirar_al_jugador: bool = true
 

var indice: int = 0
var turno_numero: int = 0
var reloj: float = 0.0
var cargado: bool = false
var aturdido: bool = false
var aturdido_restante: float = 0.0
var muerto: bool = false
 
var rng := RandomNumberGenerator.new()
var jugador_en_sala: bool = false
var persecucion_restante: float = 0.0
var ataques_seguidos: int = 0
var persiguiendo: bool = false
var jugador_en_rango_anterior: bool = false
var presentacion_activa: bool = false
var bloqueo_activo: bool = false
var aviso_rojo_restante: float = 0.0   # brilla en rojo mientras prepara el golpe (como el Verdugo)
var bloqueo_restante: float = 0.0
var _ataque_anim_actual: String = "atacar"
var _ultima_anim_ataque: String = ""
 
# animaciones
const ANIM_POR_ACCION := {0: "atacar", 1: "cargar", 2: "defender", 3: "golpe_fuerte", 4: "curarse"}
# Instantes de contacto medidos en el clip: la mano del zarpazo llega al frente
# cerca de su extensión máxima, alrededor de 1.20 s.
const IMPACTOS := {"atacar": 0.43, "zarpazo": 1.20, "golpe_fuerte": 1.05}
const CLIPS_CREATURE := {
	"idle": "mutant breathing idle.fbx",
	"cargado_idle": "mutant flexing muscles.fbx",
	"walk": "mutant walking.fbx",
	"run": "mutant run.fbx",
	"atacar": "mutant punch.fbx",
	"zarpazo": "mutant swiping.fbx",
	"cargar": "mutant roaring.fbx",
	"defender": "mutant flexing muscles.fbx",
	"golpe_fuerte": "mutant jump attack.fbx",
	"curarse": "mutant idle (2).fbx",
	"furia": "mutant roaring.fbx",
	"golpe_recibido": "TakingPunch.fbx",
	"muerte": "mutant dying.fbx"
}

var modelo: Node3D
var anim: AnimationPlayer
@onready var efectos: Node = get_node_or_null("ControlEfectos")
var _anim_prev: String = ""
var _pos_prev: float = 0.0
var _salto_activo: bool = false
var _clip_salto_fuente: Animation
var _track_raiz_salto: int = -1
var _posicion_raiz_salto_previa: Vector3 = Vector3.ZERO
 

func _ready() -> void:
	if semilla == 0:
		rng.randomize()
	else:
		rng.seed = semilla
	reloj = ritmo
	_preparar_animaciones()
	if efectos != null:
		efectos.k_apagado = 7.0
 

func _physics_process(delta: float) -> void:
	_vigilar_impacto()
	# AVISO: el jefe brilla en rojo todo el tiempo que tarda en llegar el golpe.
	if aviso_rojo_restante > 0.0:
		aviso_rojo_restante = maxf(aviso_rojo_restante - delta, 0.0)
		if efectos != null and not muerto and not aturdido:
			efectos.mantener(efectos.color_aviso)
	if bloqueo_restante > 0.0:
		bloqueo_restante = maxf(bloqueo_restante - delta, 0.0)
		if bloqueo_restante <= 0.0:
			bloqueo_activo = false

	if muerto:
		return

	# La presentación del jefe debe terminar antes de iniciar el combate.
	if presentacion_activa:
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
		return

	# El root motion del salto desplaza el cuerpo con colisiones. Se pausa
	# el movimiento normal mientras dura el clip para evitar sumar velocidades.
	if _salto_activo:
		_actualizar_salto_animado()
		return

	if aturdido:
		velocity.x = move_toward(velocity.x, 0.0, aceleracion_movimiento * delta)
		velocity.z = move_toward(velocity.z, 0.0, aceleracion_movimiento * delta)
		move_and_slide()
		aturdido_restante -= delta
		if aturdido_restante <= 0.001:
			_terminar_aturdimiento()
		return

	var jugador := get_tree().get_first_node_in_group("jugador") as Node3D
	var esta_en_sala := (
		jugador != null
		and global_position.distance_to(jugador.global_position) <= radio_activacion
		and _hay_linea_de_vision(jugador)
	)
	if esta_en_sala and not jugador_en_sala:
		jugador_en_sala = true
		reloj = ritmo
		_iniciar_presentacion()
		return
	elif not esta_en_sala:
		jugador_en_sala = false
		jugador_en_rango_anterior = false
		ataques_seguidos = 0
		persecucion_restante = 0.0
		velocity.x = move_toward(velocity.x, 0.0, aceleracion_movimiento * delta)
		velocity.z = move_toward(velocity.z, 0.0, aceleracion_movimiento * delta)
		move_and_slide()
		return

	var distancia_al_jugador := Vector2(
		jugador.global_position.x - global_position.x,
		jugador.global_position.z - global_position.z
	).length()

	# Mientras ataca (o carga, o se guarda) no camina: frena con suavidad y, si el
	# puño o el zarpazo todavía no llega, se lanza hacia el jugador para conectar.
	if _en_accion():
		_movimiento_de_accion(jugador, delta, distancia_al_jugador)
		return

	var dentro_del_alcance := distancia_al_jugador <= alcance_ataque
	if not dentro_del_alcance:
		jugador_en_rango_anterior = false
	elif not jugador_en_rango_anterior:
		jugador_en_rango_anterior = true
		persiguiendo = false
		persecucion_restante = 0.0
		reloj = ritmo
		jugar_turno()
		return

	var distancia_objetivo := minf(distancia_perseguir, alcance_ataque)
	if distancia_al_jugador > distancia_objetivo:
		persiguiendo = true
		persecucion_restante = 0.0
		reloj = ritmo
		_perseguir_jugador(jugador, delta, distancia_frenado)
		return

	if persiguiendo:
		persiguiendo = false
		reloj = ritmo

	# Espera su turno ya cerca: se acomoda con pasos reales (o se queda en idle),
	# nunca camina en el mismo sitio.
	_perseguir_jugador(jugador, delta, distancia_ideal)
	reloj -= delta
	if reloj <= 0.001:
		reloj = ritmo
		jugar_turno()


# ¿Está en medio de una acción con animación propia?
func _en_accion() -> bool:
	if anim == null or not anim.is_playing():
		return false
	match String(anim.current_animation):
		"atacar", "zarpazo", "golpe_fuerte", "cargar", "defender", "curarse":
			return true
	return false


func _movimiento_de_accion(jugador: Node3D, delta: float, distancia: float) -> void:
	var nombre := String(anim.current_animation)
	var objetivo := Vector3.ZERO
	if (nombre == "atacar" or nombre == "zarpazo") and distancia > 1.1 and anim.current_animation_position < float(IMPACTOS[nombre]):
		var dir := jugador.global_position - global_position
		dir.y = 0.0
		if dir.length() > 0.01:
			objetivo = dir.normalized() * avance_ataque
	velocity.x = move_toward(velocity.x, objetivo.x, 14.0 * delta)
	velocity.z = move_toward(velocity.z, objetivo.z, 14.0 * delta)
	_mirar_al_jugador()
	move_and_slide()


func jugar_turno() -> void:
	turno_numero += 1
	var accion: int = decidir()
	if accion == Accion.ATACAR:
		# Alterna puñetazo y zarpazo para variar los ataques.
		_ataque_anim_actual = "zarpazo" if _ultima_anim_ataque != "zarpazo" and rng.randf() < 0.48 else "atacar"
		_ultima_anim_ataque = _ataque_anim_actual
	else:
		_ataque_anim_actual = "atacar"
	if accion == Accion.ATACAR or accion == Accion.GOLPE_FUERTE:
		ataques_seguidos += 1
	else:
		ataques_seguidos = 0
	_mirar_al_jugador()
	if accion == Accion.DEFENDER:
		bloqueo_activo = true
		bloqueo_restante = duracion_bloqueo
	else:
		bloqueo_activo = false
		bloqueo_restante = 0.0
		if accion == Accion.ATACAR or accion == Accion.GOLPE_FUERTE:
			# Telegráfico previo al golpe: el HUD lo muestra incluso durante combos.
			var nombre_aviso := _ataque_anim_actual if accion == Accion.ATACAR else "golpe_fuerte"
			# La duración del aviso es el tiempo REAL hasta el contacto: instante
			# medido en el clip dividido entre la velocidad a la que se reproduce.
			var duracion_aviso: float = IMPACTOS[nombre_aviso] / _velocidad_clip(nombre_aviso)
			aviso_rojo_restante = duracion_aviso
			jefe_ataque_inminente.emit(nombre_aviso, duracion_aviso)
		elif accion == Accion.CARGAR:
			# El golpe fuerte llega en el turno siguiente: el HUD avisa desde que carga.
			jefe_ataque_inminente.emit("carga", ritmo)
	_animar(accion)
	match accion:
		Accion.CARGAR:
			cargado = true
			Sonido.reproducir(self, "rugido_corto_jefe", global_position)
			Vfx.rugido(self, global_position)   # VFX: polvo y temblor al rugir
		Accion.GOLPE_FUERTE:
			cargado = false
		Accion.CURARSE:
			curas -= 1
			vida += cura
			Sonido.reproducir(self, "rugido_corto_jefe", global_position)
func decidir() -> int:
	if cargado:
		return Accion.GOLPE_FUERTE
	if vida <= vida_baja and curas > 0 and rng.randf() < 0.22:
		return Accion.CURARSE
	# Defensa intermitente; no encadena guardias consecutivas.
	if turno_numero >= 2 and not bloqueo_activo and rng.randf() < oportunidad_bloqueo:
		return Accion.DEFENDER
	if indice < patron.size():
		var a: int = patron[indice]
		indice += 1
		return a
	return elegir_por_peso()

func _pesos_actuales() -> Array[int]:
	return pesos_fase_final if vida <= vida_baja else pesos
 

func elegir_por_peso() -> int:
	var activos := _pesos_actuales()
	var total := 0
 
	for p in activos:
		total += p
 
	var sale := rng.randi_range(1, total)
	var acumulado := 0
 
	for i in range(activos.size()):
		acumulado += activos[i]
 
		if sale <= acumulado:
			return i
 
	return 0
 

func aturdir() -> void:
	if muerto:
		return
	aturdido = true
	aturdido_restante = aturdimiento
	aviso_rojo_restante = 0.0
	# Quita del HUD el aviso del golpe que acaba de desviar el parry.
	jefe_ataque_inminente.emit("fin", 0.0)
	_mirar_al_jugador()
	# El destello dorado marca el parry exitoso, como en los demás enemigos.
	if efectos != null:
		efectos.destello(efectos.color_parry, 1.0, duracion_flash_parry)
	if anim != null and anim.has_animation("golpe_recibido"):
		anim.speed_scale = clampf(anim.get_animation("golpe_recibido").length / maxf(aturdimiento, 0.5), 0.5, 4.0)
		anim.play("golpe_recibido", 0.08)
 

func recibir_golpe(cuanto: int) -> bool:
	if muerto:
		return false
	# En guardia, rechaza el daño; apuntar.gd emite el choque y conserva el parry.
	if bloqueo_activo and not aturdido:
		return false
	vida = maxi(vida - cuanto, 0)
	var retraso_sonido := 0.0
	var jugador_atacante := get_tree().get_first_node_in_group("jugador")
	if jugador_atacante != null and "adelanto_golpe" in jugador_atacante:
		retraso_sonido = jugador_atacante.adelanto_golpe
	Sonido.reproducir(self, "golpe_recibido", global_position, retraso_sonido)
	if efectos != null:
		efectos.destello(efectos.color_golpe, 1.0, duracion_flash_danio)
	if vida <= 0:
		_morir()
		return true
	if aturdido:
		_reproducir("golpe_recibido", false)
	return true

func _terminar_aturdimiento() -> void:
	aturdido = false
	reloj = ritmo
	_reproducir("cargado_idle" if cargado else "idle", false)


func _iniciar_presentacion() -> void:
	if muerto or anim == null or not anim.has_animation("furia"):
		return
	presentacion_activa = true
	velocity.x = 0.0
	velocity.z = 0.0
	_mirar_al_jugador()
	_reproducir("furia", false)
	Sonido.reproducir(self, "rugido_jefe", global_position)
	Vfx.rugido(self, global_position)       # VFX: polvo y temblor al rugir


func _perseguir_jugador(jugador: Node3D, delta: float, parar_en: float) -> void:
	if jugador == null or muerto or aturdido:
		return

	_mirar_al_jugador()
	var direccion := jugador.global_position - global_position
	direccion.y = 0.0
	var distancia := direccion.length()
	var corre := distancia >= distancia_correr
	var velocidad_objetivo := velocidad_persecucion if corre else velocidad_caminar
	var objetivo := Vector3.ZERO

	if distancia > parar_en and distancia > 0.01:
		# Frena antes de llegar para no pasarse de largo.
		var factor := clampf((distancia - parar_en) / 0.6, 0.35, 1.0)
		objetivo = direccion.normalized() * velocidad_objetivo * factor

	velocity.x = move_toward(velocity.x, objetivo.x, aceleracion_movimiento * delta)
	velocity.z = move_toward(velocity.z, objetivo.z, aceleracion_movimiento * delta)
	move_and_slide()

	if anim != null:
		# La animación sigue a la velocidad REAL: si no se mueve, idle; si se mueve,
		# los pies van al ritmo de lo que avanza.
		var rapidez := Vector2(velocity.x, velocity.z).length()
		var animacion_movimiento := "cargado_idle" if cargado else "idle"
		if rapidez > 2.9:
			animacion_movimiento = "run"
		elif rapidez > 0.45:
			animacion_movimiento = "walk"
		if not anim.is_playing() or String(anim.current_animation) != animacion_movimiento:
			_reproducir(animacion_movimiento, false)
		if animacion_movimiento == "walk":
			anim.speed_scale = clampf(rapidez / 1.8, 0.7, 1.35)
		elif animacion_movimiento == "run":
			anim.speed_scale = clampf(rapidez / 3.6, 0.85, 1.3)


func _morir() -> void:
	if muerto:
		return
	muerto = true
	aturdido = false
	_reproducir("muerte", false)
	var partida = get_tree().get_first_node_in_group("partida")
	if partida != null and partida.has_method("dejar_ceniza_enemigo"):
		# Recompensa especial: puntos extra y hasta dos vidas al absorberla.
		partida.dejar_ceniza_enemigo(global_position, partida.puntos_jefe, 2)
	jefe_vencido.emit()
 
	if liberar_al_morir:
		# VFX: el cuerpo del jefe se calcina el último segundo y medio...
		await get_tree().create_timer(maxf(espera_liberar - 1.5, 0.1)).timeout
		if efectos != null and is_inside_tree():
			efectos.quemar(1.5)
		await get_tree().create_timer(1.5).timeout
		# ...y se deshace en ceniza.
		if is_inside_tree():
			Vfx.muerte(self, global_position, 2.2)
		queue_free()
 

func _preparar_animaciones() -> void:
	modelo = get_node_or_null("Modelo") as Node3D
	if modelo == null:
		push_warning("Jefe: no encuentro el nodo 'Modelo' (hijo de este nodo).")
		return
	var players := modelo.find_children("*", "AnimationPlayer", true, false)
	if players.is_empty():
		push_warning("Jefe: 'Modelo' no tiene AnimationPlayer.")
		return
	anim = players[0]
	_cargar_animaciones_creaturepack()
	for nombre in ["idle", "cargado_idle", "walk", "run"]:
		if anim.has_animation(nombre):
			anim.get_animation(nombre).loop_mode = Animation.LOOP_LINEAR
	if not anim.animation_finished.is_connected(_al_terminar_animacion):
		anim.animation_finished.connect(_al_terminar_animacion)
	anim.speed_scale = 1.0
	_reproducir("idle", false)


func _cargar_animaciones_creaturepack() -> void:
	# Todos los FBX comparten el rig Mixamo de Mutant.fbx. Se eliminan sus
	# traslaciones horizontales para que no separen el modelo de la cápsula.
	var biblioteca := anim.get_animation_library("")
	if biblioteca == null:
		biblioteca = AnimationLibrary.new()
		var error := anim.add_animation_library("", biblioteca)
		if error != OK:
			push_warning("Jefe: no se pudo crear la biblioteca de animación (%s)." % error_string(error))
			return

	for nombre in CLIPS_CREATURE:
		var ruta := "res://Jefe/CreaturePack/" + String(CLIPS_CREATURE[nombre])
		var escena := load(ruta) as PackedScene
		if escena == null:
			push_warning("Jefe: no se pudo cargar el clip %s." % ruta)
			continue

		var fuente := escena.instantiate()
		var players := fuente.find_children("*", "AnimationPlayer", true, false)
		if players.is_empty() or not players[0].has_animation("mixamo_com"):
			push_warning("Jefe: el clip %s no contiene mixamo_com." % ruta)
			fuente.free()
			continue

		var clip: Animation = players[0].get_animation("mixamo_com").duplicate(true)
		clip.resource_name = String(nombre)
		var indice_raiz := _buscar_track_posicion_raiz(clip)

		if indice_raiz >= 0:
			if nombre == "golpe_fuerte":
				# El original conserva el desplazamiento frontal para mover
				# físicamente al jefe durante el ataque en salto.
				_clip_salto_fuente = clip.duplicate(true)
				_track_raiz_salto = indice_raiz
			_neutralizar_avance_horizontal(clip, indice_raiz)

		if biblioteca.has_animation(nombre):
			biblioteca.remove_animation(nombre)
		var error := biblioteca.add_animation(nombre, clip)
		if error != OK:
			push_warning("Jefe: no se pudo registrar '%s' (%s)." % [nombre, error_string(error)])
		fuente.free()


func _buscar_track_posicion_raiz(clip: Animation) -> int:
	for i in range(clip.get_track_count()):
		var ruta := String(clip.track_get_path(i))
		if "mixamorig_Hips" in ruta and clip.track_get_type(i) == Animation.TYPE_POSITION_3D:
			return i
	return -1


func _neutralizar_avance_horizontal(clip: Animation, indice_raiz: int) -> void:
	if indice_raiz < 0 or clip.track_get_key_count(indice_raiz) == 0:
		return
	var posicion_inicial: Vector3 = clip.track_get_key_value(indice_raiz, 0)
	for i in range(clip.track_get_key_count(indice_raiz)):
		var posicion: Vector3 = clip.track_get_key_value(indice_raiz, i)
		posicion.x = posicion_inicial.x
		posicion.z = posicion_inicial.z
		clip.track_set_key_value(indice_raiz, i, posicion)


func _iniciar_salto_animado() -> void:
	if _clip_salto_fuente == null or _track_raiz_salto < 0:
		_salto_activo = false
		return
	_posicion_raiz_salto_previa = _clip_salto_fuente.position_track_interpolate(_track_raiz_salto, 0.0)
	velocity.x = 0.0
	velocity.z = 0.0
	_salto_activo = true


func _actualizar_salto_animado() -> void:
	if anim == null or _clip_salto_fuente == null or String(anim.current_animation) != "golpe_fuerte":
		_salto_activo = false
		return

	var tiempo_clip := clampf(anim.current_animation_position, 0.0, _clip_salto_fuente.length)
	var posicion_raiz: Vector3 = _clip_salto_fuente.position_track_interpolate(_track_raiz_salto, tiempo_clip)
	var avance_local := posicion_raiz - _posicion_raiz_salto_previa
	_posicion_raiz_salto_previa = posicion_raiz

	# El esqueleto ya no avanza por separado: el cuerpo sigue el desplazamiento
	# de la animación hacia delante mediante colisión y queda en el punto final.
	avance_local.y = 0.0
	var avance_mundo := modelo.global_transform.basis * avance_local
	avance_mundo.y = 0.0
	if avance_mundo.length_squared() > 0.000001:
		move_and_collide(avance_mundo)

	if not anim.is_playing() or tiempo_clip >= _clip_salto_fuente.length - 0.001:
		_salto_activo = false
		velocity.x = 0.0
		velocity.z = 0.0

# Velocidad a la que se reproduce un clip de ataque (la usan _reproducir y el aviso).
func _velocidad_clip(nombre: String) -> float:
	if anim == null or not anim.has_animation(nombre):
		return 1.0
	var velocidad := clampf(anim.get_animation(nombre).length / ritmo, 0.5, 4.0)
	if nombre == "zarpazo":
		velocidad *= multiplicador_velocidad_zarpazo
	return velocidad


func _reproducir(nombre: String, ajustar: bool = true) -> void:
	if anim == null or not anim.has_animation(nombre):
		return
	if ajustar:
		anim.speed_scale = _velocidad_clip(nombre)
	elif nombre == "idle" or nombre == "cargado_idle":
		anim.speed_scale = clampf(1.0 / ritmo, 0.8, 2.5)
	else:
		anim.speed_scale = 1.0
	anim.play(nombre, 0.1 if ajustar else 0.22)
 

func _animar(accion: int) -> void:
	if accion == Accion.GOLPE_FUERTE:
		_iniciar_salto_animado()
	var nombre := _ataque_anim_actual if accion == Accion.ATACAR else String(ANIM_POR_ACCION.get(accion, "idle"))
	_reproducir(nombre)
	if accion == Accion.ATACAR:
		_arco_del_golpe(nombre)

# VFX: el arco de luz del puño o del zarpazo, un instante antes del contacto.
func _arco_del_golpe(nombre: String) -> void:
	var jugador := get_tree().get_first_node_in_group("jugador") as Node3D
	if jugador == null:
		return
	var lado := signf(jugador.global_position.x - global_position.x)
	if lado == 0.0:
		lado = 1.0
	var espera := maxf(float(IMPACTOS[nombre]) / _velocidad_clip(nombre) - 0.12, 0.0)
	var zarpazo := nombre == "zarpazo"
	Vfx.tajo(self, global_position + Vector3(0.0, 1.35, 0.0), lado, espera,
		2.3 if zarpazo else 1.7, 0.34 if zarpazo else 0.22, "res://addons/edgeflux_fx/palettes/azure.tres")


func _al_terminar_animacion(nombre: StringName) -> void:
	if muerto or anim.is_playing():   
		return
	if presentacion_activa and nombre == &"furia":
		presentacion_activa = false
		_reproducir("idle", false)
		return
	if aturdido:                      
		anim.speed_scale = 0.4
		anim.play("idle", 0.12)
		return
	# Cuando un ataque termina cerca del jugador, encadena el siguiente
	# con una pausa corta en vez de esperar el ritmo completo. El límite
	# mantiene ventanas claras para parry y evita combos infinitos.
	var es_ataque := nombre == &"atacar" or nombre == &"zarpazo" or nombre == &"golpe_fuerte"
	if es_ataque and ataques_seguidos < max_ataques_combo:
		var jugador := get_tree().get_first_node_in_group("jugador") as Node3D
		var puede_encadenar := (
			jugador != null
			and jugador_en_sala
			and global_position.distance_to(jugador.global_position) <= alcance_ataque + 0.35
		)
		if puede_encadenar:
			reloj = pausa_combo
		else:
			reloj = respiro
	elif nombre == &"cargar":
		reloj = ritmo          # carga y rugido: la pausa deja leer el aviso del golpe fuerte
	else:
		reloj = respiro
	if nombre == &"cargar" or nombre == &"cargado_idle":
		_reproducir("cargado_idle" if cargado else "idle", false)
	else:
		_reproducir("idle", false)
 

# Aplica el golpe al jugador en el fotograma de contacto de cada animación.
func _vigilar_impacto() -> void:
	if anim == null or not anim.is_playing():
		_anim_prev = ""
		return
	var nombre := String(anim.current_animation)
	var pos := anim.current_animation_position
	if nombre == _anim_prev and IMPACTOS.has(nombre):
			var t: float = IMPACTOS[nombre]
			if _pos_prev < t and pos >= t:
				if nombre == "golpe_fuerte":
					_resolver_golpe_fuerte(danio * 2)
					# VFX: al caer con el golpe fuerte, la onda sale de sus pies.
					if not muerto:
						Vfx.onda_suelo(self, global_position, alcance_onda / 1.9)
				else:
					_resolver_impacto(danio)
	_anim_prev = nombre
	_pos_prev = pos
 

func _resolver_impacto(cantidad: int) -> void:
	var jugador := get_tree().get_first_node_in_group("jugador") as Node3D
	if jugador == null or muerto or aturdido or not _hay_linea_de_vision(jugador):
		return
 
	var dif: Vector3 = jugador.global_position - global_position
	if Vector2(dif.x, dif.z).length() > alcance_ataque or absf(dif.y) > 2.5:
		return
 
	if _parry_activo(jugador):
		aturdir()
		# Usa el mismo choque sonoro y contragolpe que los demás enemigos.
		var parry = jugador.get_node_or_null("Parry")
		if parry != null and parry.has_method("exito"):
			parry.exito(aturdimiento, global_position)
		return
 
	var salud = jugador.get_node_or_null("Salud")
	if salud != null and salud.has_method("recibir_golpe"):
		salud.recibir_golpe(cantidad)
	Vfx.golpe(jugador, jugador.global_position + Vector3(0.0, 1.1, 0.0), jugador.global_position - global_position, "normal")


# GOLPE FUERTE: al caer sale una onda por el piso hacia los dos lados. Daña a todo el
# que la toque (área), se puede esquivar saltando y se puede parar con el parry,
# que vale aunque se apriete un poco antes de que la onda llegue.
func _resolver_golpe_fuerte(cantidad: int) -> void:
	var jugador := get_tree().get_first_node_in_group("jugador") as Node3D
	if jugador == null or muerto or aturdido:
		return
	var dif: Vector3 = jugador.global_position - global_position
	var distancia := Vector2(dif.x, dif.z).length()
	if distancia > alcance_onda:
		return
	# Cerca del cuerpo el golpe es inmediato; más lejos hay que esperar que llegue la onda.
	var espera := maxf(distancia - alcance_ataque, 0.0) / velocidad_onda
	if espera > 0.0:
		await get_tree().create_timer(espera).timeout
		if muerto or aturdido or not is_inside_tree() or not is_instance_valid(jugador):
			return
	# Saltando, la onda pasa por debajo.
	if jugador.global_position.y - global_position.y > altura_salto_esquiva:
		return
	var parry = jugador.get_node_or_null("Parry")
	if parry != null and parry.has_method("presionado_hace") and parry.presionado_hace(ventana_parry_fuerte):
		aturdir()
		# El choque se ve donde está el jugador, que es adonde llegó la onda.
		var hacia: Vector3 = (global_position - jugador.global_position)
		hacia.y = 0.0
		var punto: Vector3 = jugador.global_position + hacia.normalized() * 1.0
		parry.exito(aturdimiento, punto)
		return
	var salud = jugador.get_node_or_null("Salud")
	if salud != null and salud.has_method("recibir_golpe"):
		salud.recibir_golpe(cantidad)
	Vfx.golpe(jugador, jugador.global_position + Vector3(0.0, 1.0, 0.0), jugador.global_position - global_position, "fuerte")
 

func _parry_activo(jugador: Node) -> bool:
	var parry = jugador.get_node_or_null("Parry")
	if parry == null:
		return false
	if int(parry.estado) == 1:
		return true
	if int(parry.estado) == 2:
		var desde_que_termino: float = float(parry.recarga) - float(parry.tiempo)
		return desde_que_termino <= margen_parry
	return false


func _hay_linea_de_vision(jugador: Node3D) -> bool:
	var desde := global_position + Vector3(0, 0.9, 0)
	var hasta := jugador.global_position + Vector3(0, 0.9, 0)
	var consulta := PhysicsRayQueryParameters3D.create(desde, hasta)
	consulta.collision_mask = 0xFFFFFFFF
	consulta.exclude = [get_rid()]
	var choque = get_world_3d().direct_space_state.intersect_ray(consulta)
	if choque.is_empty():
		return true
	var collider = choque.get("collider") as Node
	return collider == jugador or (collider != null and collider.is_in_group("jugador"))
 

func _mirar_al_jugador() -> void:
	if not mirar_al_jugador or modelo == null:
		return
	var jugador := get_tree().get_first_node_in_group("jugador") as Node3D
	if jugador == null:
		return
	var dir: Vector3 = jugador.global_position - global_position
	dir.y = 0.0
	if dir.length() > 0.1:
		var objetivo := atan2(dir.x, dir.z)
		modelo.global_rotation.y = lerp_angle(modelo.global_rotation.y, objetivo, minf(1.0, 14.0 * get_physics_process_delta_time()))
