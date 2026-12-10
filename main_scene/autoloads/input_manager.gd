extends Node

var is_in_menu: bool = false

var is_pressing_jump_input: bool = false
var is_pressing_operate_input: bool = false

func _ready() -> void:
	
	if OS.has_feature(FeatureManager.DEDICATED_SERVER): 
		queue_free()

func _process(_delta: float) -> void:
	
	if is_in_menu == false:
		
		track_jump_input()
		track_operate_input()

func track_jump_input() -> void:
	
	if Input.is_action_just_pressed("jump"):
		
		is_pressing_jump_input = true
	
	if Input.is_action_just_released("jump") \
	and is_pressing_jump_input == true: # Checks if the input was held
		
		is_pressing_jump_input = false

func track_operate_input() -> void:
	
	if Input.is_action_just_pressed("operate"):
		
		is_pressing_operate_input = true
	
	if Input.is_action_just_released("operate") \
	and is_pressing_operate_input == true: # Checks if the input was held
		
		is_pressing_operate_input = false
