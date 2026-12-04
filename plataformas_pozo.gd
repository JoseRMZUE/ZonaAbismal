extends Node3D
# Las plataformas del pozo que sube del salón del jefe al pasillo de arriba.
# Mientras el jefe vive no existen (el pozo es demasiado alto para saltarlo);
# al caer aparecen una tras otra, de abajo hacia arriba, y se pueden pisar.
signal aparecieron

# Centro (x) y altura de la SUPERFICIE (y) de cada plataforma, de abajo a arriba.
@export var posiciones: PackedVector2Array = PackedVector2Array([
	Vector2(7.95, 10.1), Vector2(9.65, 12.9), Vector2(7.95, 15.7), Vector2(9.65, 18.3)])
@export var ancho = 1.5
@export var grosor = 0.5
@export var segundos_entre = 0.3
@export var visibles_desde_el_inicio = false

var _cuerpos: Array = []
var _sprites: Array = []
var _listas = false


func _ready():
	var textura = load("res://escenario/plataforma.png")
	for p in posiciones:
		var cuerpo = StaticBody3D.new()
		cuerpo.position = Vector3(p.x, p.y - grosor / 2.0, 0.0)
		var forma = CollisionShape3D.new()
		var caja = BoxShape3D.new()
		caja.size = Vector3(ancho, grosor, 2.0)
		forma.shape = caja
		forma.disabled = not visibles_desde_el_inicio
		cuerpo.add_child(forma)
		var dibujo = Sprite3D.new()
		dibujo.texture = textura
		dibujo.pixel_size = 1.0 / 88.0
		dibujo.shaded = false
		dibujo.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		dibujo.position = Vector3(0.0, 0.0, -0.4)
		dibujo.modulate = Color(1, 1, 1, 1.0 if visibles_desde_el_inicio else 0.0)
		dibujo.visible = visibles_desde_el_inicio
		cuerpo.add_child(dibujo)
		add_child(cuerpo)
		_cuerpos.append(cuerpo)
		_sprites.append(dibujo)
	_listas = visibles_desde_el_inicio


func estan_listas() -> bool:
	return _listas


func aparecer():
	if _listas:
		return
	_listas = true
	for i in _cuerpos.size():
		var espera = i * segundos_entre
		get_tree().create_timer(espera).timeout.connect(_mostrar.bind(i))
	get_tree().create_timer(_cuerpos.size() * segundos_entre + 0.4).timeout.connect(
		func(): aparecieron.emit())


func _mostrar(i):
	if i >= _cuerpos.size() or not is_instance_valid(_cuerpos[i]):
		return
	var cuerpo = _cuerpos[i] as StaticBody3D
	var dibujo = _sprites[i] as Sprite3D
	for hijo in cuerpo.get_children():
		if hijo is CollisionShape3D:
			hijo.set_deferred("disabled", false)
	dibujo.visible = true
	dibujo.scale = Vector3(1.0, 0.2, 1.0)
	var tween = create_tween().set_parallel(true)
	tween.tween_property(dibujo, "modulate:a", 1.0, 0.35)
	tween.tween_property(dibujo, "scale", Vector3.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	Vfx.anillo(self, cuerpo.position + Vector3(0.0, grosor / 2.0, 0.0), Color(1.0, 0.75, 0.3, 0.8), 1.2, 0.35)
