extends AudioStreamPlayer
# Sonido ambiental del templo: un drone grave y misterioso que suena en bucle
# durante toda la partida. Va en un nodo AudioStreamPlayer de main.tscn.
#
# Volumen: cambia "volumen_db" (más negativo = más bajo). Con -10 queda de fondo
# y no tapa los golpes ni los rugidos.

var _musica: AudioStreamOggVorbis = preload("res://Audio/ambiente_templo.ogg")

@export var volumen_db: float = -10.0
@export var entrada: float = 4.0   # segundos de fundido al empezar


func _ready() -> void:
	# Que no se corte cuando el juego se pausa.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_musica.loop = true   # por si el .import no lo trae activado
	stream = _musica
	volume_db = -50.0
	play()
	create_tween().tween_property(self, "volume_db", volumen_db, entrada)
