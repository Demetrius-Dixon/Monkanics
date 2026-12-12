@tool
extends EditorPlugin

#NOTE Only the first 2 version digits (Major and Minor) need to match. 
# You can use any patch version of the minor release.
const CURRENT_MONKANICS_ENGINE_VERSION_MAJOR: float = 4
const CURRENT_MONKANICS_ENGINE_VERSION_MINOR: float = 8

# Checks the engine version immediately when the project loads in the editor
func _enter_tree():
	
	var engine_version = Engine.get_version_info()
	
	print_rich("[color=orange]Monkanics Loaded in Godot Version: ", engine_version.string)
	
	if engine_version.major != CURRENT_MONKANICS_ENGINE_VERSION_MAJOR \
	or engine_version.minor != CURRENT_MONKANICS_ENGINE_VERSION_MINOR:
		
		var error_message = "Warning: Monkanics expects Godot %d.%d.x (Currently running %s)." % [
			CURRENT_MONKANICS_ENGINE_VERSION_MAJOR, 
			CURRENT_MONKANICS_ENGINE_VERSION_MINOR, 
			engine_version.string
		]
		
		EditorInterface.get_editor_toaster().push_toast(error_message, EditorToaster.SEVERITY_ERROR)
		
		push_error(error_message)
	
	print_rich("[color=white]\nThank you for viewing Monkanics' source code! \
	\n\n[color=green]-Join the Monkanics community on Discord: [color=yellow]https://discord.gg/kRkvwdnaVz \
	\n[color=green]-Apply to collaborate officially with Wackshop Games: [color=yellow]https://discord.gg/yMHaKU3Pnt \
	\n[color=green]-Support development financially on Ko-Fi: [color=yellow]https://ko-fi.com/monkanics")
