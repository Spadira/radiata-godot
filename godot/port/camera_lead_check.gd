extends SceneTree
## From where the camera measures the angle towards the enemy (BattleCamera_TowardsEnemy 20389430).
## godot --headless -s port/camera_lead_check.gd
var wrong := 0


## One line of the result: what is, and what it should be.
func tell(what: String, here: Variant, there: Variant) -> void:
	var same := str(here) == str(there)
	wrong += int(not same)
	print("%s  %s: %s%s" % ["right" if same else "WRONG", what, here, "" if same else ", should be %s" % [there]])


## All cases, one after the other.
func _init() -> void:
	var me := PortFighter.new()
	var foe := PortFighter.new()
	tell("without a target", is_finite(PortFightCamera.towards(me, Vector3.ZERO)), false)
	me.target = foe
	foe.at = Vector3(0, 0, -100)
	tell("it looks at him: from behind him", absf(roundf(rad_to_deg(angle_difference(0, PortFightCamera.towards(me, me.at))))), 0.0)
	tell("it looks 120 cm ahead, past the enemy: from the other side", absf(roundf(rad_to_deg(angle_difference(0, PortFightCamera.towards(me, Vector3(0, 0, -120)))))), 180.0)
	tell("it looks beside him", roundf(rad_to_deg(angle_difference(0, PortFightCamera.towards(me, Vector3(100, 0, 0))))), 45.0)
	tell("it looks at the enemy: no angle", is_finite(PortFightCamera.towards(me, Vector3(0, -60, -100.5))), false)
	print("camera_lead_check: %d WRONG" % wrong)
	quit()
