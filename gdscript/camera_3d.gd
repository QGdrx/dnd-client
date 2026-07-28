extends Camera3D

var SPEED=10

# Called when the node enters the scene tree for the first time.
func _ready():
	pass # Replace with function body.


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta):
	if Input.is_action_pressed("ui_right"):
		position.x+=delta*SPEED
	if Input.is_action_pressed("ui_left"):
		position.x-=delta*SPEED
	if Input.is_action_pressed("ui_down"):
		position.z+=delta*SPEED
	if Input.is_action_pressed("ui_up"):
		position.z-=delta*SPEED
	#print (translation)
