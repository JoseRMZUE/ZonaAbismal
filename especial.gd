extends Node

enum Estado { LISTO, CARGANDO, ATACANDO }

@export var tecla = "especial"
@export var costo = 100                  # fervor que gasta (100 = toda la barra)
@export var segundos_carga = 0.3         # carga corta; apenas termina, suelta
@export var danio = 12                    # un golpe normal quita 1; el especial, 8
@export var alcance = 14.0               # metros que recorre la llama
@export var velocidad = 17.0             # m/s
@export var ancho_llama = 2.4            # qué tan ancha es la zona que daña (en profundidad)
@export var alto_llama = 2.8
@export var radio_cuerpo = 2.2           # los que están pegados al jugador reciben el golpe al soltar

@onready var pj = get_parent()

var estado = Estado.LISTO
var tiempo = 0.0
var lado = 1.0
var vida_antes = 0
var llama = null
var recorrido = 0.0
var golpeados = {}


func _ready():
	# La tecla L. Si el proyecto ya define la acción "especial", se respeta.
	if not InputMap.has_action(tecla):
		InputMap.add_action(tecla)
		var evento = InputEventKey.new()
		evento.physical_keycode = KEY_L
		InputMap.action_add_event(tecla, evento)


func _physics_process(delta):
	match estado:
		Estado.LISTO:
			if Input.is_action_just_pressed(tecla):
				intentar()
		Estado.CARGANDO:
			tiempo -= delta
			if _interrumpido():
				cancelar()
			elif tiempo <= 0.001:
				lanzar()
		Estado.ATACANDO:
			_avanzar_llama(delta)


func _fervor():
	var parry = pj.get_node_or_null("Parry")
	if parry != null and "fervor" in parry:
		return int(parry.fervor)
	return 0


func esta_lista():
	return estado == Estado.LISTO and _fervor() >= costo


func intentar():
	if _fervor() < costo:
		print("especial: falta fervor (", _fervor(), "/", costo, ")")
		return
	if not pj.is_on_floor() or ("muerto" in pj and pj.muerto):
		return
	if "t_golpeado" in pj and pj.t_golpeado > 0.0:
		return
	var parry = pj.get_node_or_null("Parry")
	if parry != null and "estado" in parry and int(parry.estado) == 1:
		return     # no en medio de un parry
	lado = signf(-pj.global_basis.z.x)
	if lado == 0.0:
		lado = 1.0
	estado = Estado.CARGANDO
	tiempo = segundos_carga
	var salud = pj.get_node_or_null("Salud")
	vida_antes = int(salud.vida) if salud != null and "vida" in salud else 0
	pj.multiplicador = 0.0
	pj.empuje = Vector3.ZERO
	if "pose_especial" in pj:
		pj.pose_especial = "parry_bloqueo"
	Vfx.carga_especial(pj, lado, segundos_carga)
	print("especial: carga")


func _interrumpido():
	if "muerto" in pj and pj.muerto:
		return true
	var salud = pj.get_node_or_null("Salud")
	if salud != null and "vida" in salud and int(salud.vida) < vida_antes:
		return true
	return false


func cancelar():
	estado = Estado.LISTO
	pj.multiplicador = 1.0
	if "pose_especial" in pj:
		pj.pose_especial = ""
	print("especial: interrumpido (no gasta fervor)")


func lanzar():
	var parry = pj.get_node_or_null("Parry")
	if parry != null and "fervor" in parry:
		parry.fervor = maxi(int(parry.fervor) - costo, 0)
	pj.multiplicador = 1.0
	if "pose_especial" in pj:
		pj.pose_especial = ""
	# El jugador hace el movimiento del golpe fuerte (solo animación).
	if pj.has_method("_golpear"):
		pj._golpear(true)
		pj.cadena = 0
	Sonido.reproducir(pj, "espada_aire", pj.global_position)
	Vfx.lanzar_especial(pj, lado)
	recorrido = 0.0
	golpeados.clear()
	llama = Vfx.llamarada(pj, pj.global_position + Vector3(lado * 0.9, 1.05, 0.0), lado)
	estado = Estado.ATACANDO
	print("especial: ¡llamarada!")
	# Los que están pegados al jugador reciben el golpe en el mismo instante.
	_herir_en(pj.global_position + Vector3(lado * 0.7, 1.0, 0.0), Vector3(radio_cuerpo * 2.0, alto_llama, ancho_llama))


func _avanzar_llama(delta):
	if llama == null or not is_instance_valid(llama):
		estado = Estado.LISTO
		return
	var paso = velocidad * delta
	var desde = llama.global_position
	var hasta = desde + Vector3(lado * paso, 0.0, 0.0)
	# Un muro la detiene.
	var consulta = PhysicsRayQueryParameters3D.create(desde, hasta)
	consulta.collision_mask = 0xFFFFFFFF
	consulta.exclude = [pj.get_rid()]
	var choque = pj.get_world_3d().direct_space_state.intersect_ray(consulta)
	var termino = false
	if not choque.is_empty():
		var cuerpo = choque.get("collider") as Node
		if cuerpo != null and not cuerpo.has_method("recibir_golpe"):
			termino = true
			hasta = choque.position
	llama.global_position = hasta
	recorrido += paso
	_herir_en(hasta, Vector3(1.6, alto_llama, ancho_llama))
	if termino or recorrido >= alcance:
		Vfx.fin_llamarada(llama)
		llama = null
		estado = Estado.LISTO


# Daña (una sola vez a cada uno) todo lo que tenga recibir_golpe dentro de la caja.
func _herir_en(centro, tamano):
	var forma = BoxShape3D.new()
	forma.size = tamano
	var consulta = PhysicsShapeQueryParameters3D.new()
	consulta.shape = forma
	consulta.transform = Transform3D(Basis(), centro)
	consulta.collision_mask = 0xFFFFFFFF
	consulta.exclude = [pj.get_rid()]
	var resultados = pj.get_world_3d().direct_space_state.intersect_shape(consulta, 16)
	for r in resultados:
		var cuerpo = r.get("collider")
		if cuerpo == null or cuerpo == pj or not cuerpo.has_method("recibir_golpe"):
			continue
		var id = cuerpo.get_instance_id()
		if golpeados.has(id):
			continue
		golpeados[id] = true
		_herir(cuerpo)


func _herir(cuerpo):
	if "muerto" in cuerpo and cuerpo.muerto:
		return
	var punto = cuerpo.global_position + Vector3(0.0, 1.1, 0.0)
	var resultado = cuerpo.recibir_golpe(danio)
	if typeof(resultado) == TYPE_BOOL and not resultado:
		# El jefe en guardia lo bloquea.
		Vfx.golpe(pj, punto, Vector3(-lado, 0.0, 0.0), "bloqueo")
		return
	Sonido.reproducir(pj, "espada_contragolpe", punto)
	Vfx.impacto_fuego(pj, punto, lado)
	print("especial: golpea a ", cuerpo.name)
