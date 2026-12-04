extends Node3D

@export var fervor = 15
@export var textura_cerrado: Texture2D = preload("res://escenario/cofre.png")
@export var textura_abierto: Texture2D = preload("res://escenario/cofre_abierto.png")

var abierto = false
var texto_interaccion = ""          # lo muestra el HUD al acercarse
var _dibujo: Sprite3D
var _luz: OmniLight3D


func _ready():
	texto_interaccion = "Mantén E: abrir el cofre  +%d de fervor" % fervor
	add_to_group("interactivos")
	_dibujo = Sprite3D.new()
	_dibujo.texture = textura_cerrado
	_dibujo.pixel_size = 1.0 / 88.0
	_dibujo.shaded = false
	_dibujo.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_dibujo.position = Vector3(0.0, 0.45, 0.2)
	add_child(_dibujo)
	_luz = OmniLight3D.new()
	_luz.light_color = Color(1.0, 0.75, 0.3)
	_luz.light_energy = 0.7
	_luz.omni_range = 3.0
	_luz.position = Vector3(0.0, 0.9, 0.8)
	add_child(_luz)


# La llama interactuar.gd al completar la interacción.
func usar():
	if abierto:
		return
	abierto = true
	remove_from_group("interactivos")
	_dibujo.texture = textura_abierto
	_luz.light_energy = 1.6
	var jugador = get_tree().get_first_node_in_group("jugador")
	if jugador != null:
		var parry = jugador.get_node_or_null("Parry")
		if parry != null:
			parry.ganar_fervor(fervor)
	Vfx.fervor(self, global_position + Vector3(0.0, 0.8, 0.0))
	Vfx.anillo(self, global_position + Vector3(0.0, 0.5, 0.2), Color(1.0, 0.8, 0.35, 0.8), 1.4, 0.4)
	get_tree().call_group("hud", "mensaje", "El cofre te da fervor (+%d)" % fervor, 3.0)
	print("cofre abierto: +", fervor, " de fervor")
