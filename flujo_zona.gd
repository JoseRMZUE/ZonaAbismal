extends Node
# El hilo de la zona (plan de trabajo, Sesión 5 · lo conecta José David).
# Sin editar los archivos de nadie, enchufa las piezas que ya existen:
#
#   Los 4 enemigos caídos               ->  se abre la Reja del túnel
#   El jugador entra al salón            ->  la Reja se cierra detrás (pelea del jefe)
#   Jefe vencido (señal jefe_vencido)   ->  GANA la partida (+100 puntos),
#                                           se abre la Reja y aparecen las
#                                           plataformas del pozo
#   El jugador cruza PuertaAlBosque     ->  fin de la zona (el bosque)
#
# Ya no hay teletransportes: el túnel une la sala del Verdugo con el salón y el
# pozo (con plataformas) sube al pasillo de arriba y al bosque.
# Solo vencer al último enemigo gana el juego: matar a los dos primeros
# únicamente abre el paso al salón de las gárgolas.
# La reja queda abierta aunque el jefe mate al jugador: al reaparecer se reabre.
# La galería de la derecha (trampas de fuego, un Hermano y otro Verdugo en la cámara
# de abajo) NO es opcional: hay que vencer a todos para abrir la reja del jefe.

@export var ruta_partida: NodePath = ^"../Partida"
@export var ruta_reja: NodePath = ^"../Reja"
@export var ruta_entrada_salon: NodePath = ^"../EntradaSalon"
@export var ruta_plataformas: NodePath = ^"../PlataformasPozo"
@export var ruta_puerta_bosque: NodePath = ^"../Puertas/PuertaAlBosque"
@export var ruta_jefe: NodePath = ^"../Jefe"
# Todos estos enemigos hay que vencerlos para que se abra la reja del jefe:
# Hermano, Verdugo, el Hermano de la galería y el Verdugo de la cámara de abajo.
@export var rutas_guardianes: Array[NodePath] = [
	^"../SalaA/Hermano", ^"../SalaB/Verdugo", ^"../Galeria/Hermano2", ^"../Galeria/Verdugo2"]
@export var ruta_checkpoint_base: NodePath = ^"../Checkpoint"

var partida = null
var reja = null
var entrada_salon = null
var plataformas = null
var puerta_bosque = null
var jefe = null
var guardianes: Array = []
var faltan = 0
var checkpoint_base = null
var verdugo_cayo = false          # true cuando ya cayeron todos los guardianes
var jefe_aturdido_antes = false
var jefe_vencido_ya = false
var radio_jefe = 16.0     # hasta dónde despierta el jefe (se guarda para dormirlo y despertarlo)


func _ready():
	partida = get_node_or_null(ruta_partida)
	reja = get_node_or_null(ruta_reja)
	entrada_salon = get_node_or_null(ruta_entrada_salon)
	plataformas = get_node_or_null(ruta_plataformas)
	puerta_bosque = get_node_or_null(ruta_puerta_bosque)
	jefe = get_node_or_null(ruta_jefe)
	checkpoint_base = get_node_or_null(ruta_checkpoint_base)
	if partida == null:
		push_warning("FlujoZona: no encuentro la Partida")
		return
	for ruta in rutas_guardianes:
		var g = get_node_or_null(ruta)
		if g != null:
			guardianes.append(g)
			g.tree_exiting.connect(_guardian_saliendo.bind(g))
	faltan = guardianes.size()
	partida.jugador_revivio.connect(_jugador_revivio)
	if entrada_salon != null:
		entrada_salon.body_entered.connect(_entro_al_salon)
	if puerta_bosque != null:
		puerta_bosque.cruzada.connect(_llego_al_bosque)
	if jefe != null:
		radio_jefe = jefe.radio_activacion
		_dormir_jefe()
		jefe.jefe_vencido.connect(_jefe_vencido)
		partida.registrar_enemigo(jefe)
	call_deferred("_objetivo_inicial")


func _objetivo_inicial():
	get_tree().call_group("hud", "poner_objetivo",
		"Derrota a todos los enemigos para cruzar el templo")


func _physics_process(_delta):
	# Un parry que sale bien contra el jefe lo deja aturdido: son 5 puntos.
	if jefe == null or not is_instance_valid(jefe) or partida == null:
		return
	if "aturdido" in jefe:
		if jefe.aturdido and not jefe_aturdido_antes:
			partida.sumar_puntos(partida.puntos_parry, "parry exitoso")
		jefe_aturdido_antes = jefe.aturdido


# Un guardián sale del árbol al morir (queue_free); si es porque se cierra o se
# recarga la escena, no cuenta.
func _guardian_saliendo(g):
	if verdugo_cayo or not is_instance_valid(g) or not g.is_queued_for_deletion():
		return
	if partida == null or partida.estado != partida.Estado.JUGANDO:
		return
	faltan -= 1
	if faltan > 0:
		get_tree().call_group("hud", "mensaje", "Quedan %d enemigos para abrir la reja" % faltan, 3.0)
		return
	_guardianes_caidos()


# Al reaparecer tras morir: si ya cayeron todos los guardianes la reja tiene que estar abierta.
func _jugador_revivio():
	if verdugo_cayo and reja != null:
		reja.abrir()
	_dormir_jefe()


# El jefe no despierta mientras el jugador no esté dentro del salón: así no lo
# persigue ni se le puede pegar desde el túnel. Con radio 0 nunca ve al jugador.
func _dormir_jefe():
	if jefe != null and not jefe_vencido_ya and "radio_activacion" in jefe:
		jefe.radio_activacion = 0.0


func _guardianes_caidos():
	verdugo_cayo = true
	print("flujo: cayeron los 4 guardianes, se abre la reja del túnel")
	if reja != null:
		reja.abrir()
	get_tree().call_group("hud", "mensaje", "La reja del túnel se abrió", 3.5)
	get_tree().call_group("hud", "poner_objetivo", "Cruza el puente y entra al salón de las gárgolas")


func _entro_al_salon(cuerpo):
	if not cuerpo.is_in_group("jugador") or jefe_vencido_ya:
		return
	# Tras reaparecer (teletransporte del jugador) el área puede avisar tarde de
	# un cuerpo que ya no está aquí: solo vale si de verdad está en la entrada.
	if absf(cuerpo.global_position.x - entrada_salon.global_position.x) > 1.5 \
			or absf(cuerpo.global_position.y - entrada_salon.global_position.y) > 3.0:
		return
	# La reja se cierra detrás: la pelea es aquí dentro, y el jefe despierta.
	if reja != null:
		reja.cerrar()
	# Si pasó antes por la galería, su checkpoint queda lejos del jefe: al morir
	# aquí se reaparece en el checkpoint de la zona, no al fondo de la galería.
	if checkpoint_base != null:
		partida.guardar_checkpoint(checkpoint_base.global_position)
	if jefe != null and "radio_activacion" in jefe:
		jefe.radio_activacion = radio_jefe
	get_tree().call_group("hud", "poner_objetivo", "Derrota al Jefe: usa el parry y triplica tu daño")


func _jefe_vencido():
	if partida.estado != partida.Estado.JUGANDO:
		return
	print("flujo: el jefe cayó, la partida se gana")
	jefe_vencido_ya = true
	partida.sumar_puntos(partida.puntos_jefe, "jefe vencido")
	partida.ganar()
	if reja != null:
		reja.abrir()
	if plataformas != null:
		plataformas.aparecer()
	if puerta_bosque != null:
		puerta_bosque.abrir()
	get_tree().call_group("hud", "poner_objetivo", "Sube por el pozo y cruza la puerta del bosque")


func _llego_al_bosque():
	partida.terminar_zona()
