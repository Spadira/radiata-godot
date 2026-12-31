class_name PortFraming
## How high the picture of the game is (Camera_SetUsualLens 0027af70). The original's camera reckons with 480 lines and draws the middle 448 of them over the whole height: as wide as ours, a fifteenth taller, and nothing of
## the first and last 16 lines, where rooms are not always built. The renderer knows only cameras with square dots, so framing.gdshaderinc moves the corners of every mesh; here is what
## has to know of it besides: which cameras do it, and where something stands in the picture.

const LAYER := 1 << 15             # in the mask of a camera: it shows the picture of the game. Nothing is drawn on this layer
const TALL := 480.0 / 448.0        # so much taller


## From now on this camera shows the picture as the original cuts it.
static func on(camera: Camera3D) -> void:
	camera.cull_mask |= LAYER


## How much taller this camera draws everything; 1 = as it is.
static func tall(camera: Camera3D) -> float:
	return TALL if camera.cull_mask & LAYER else 1.0


## Where a place of the room is in the picture, instead of Camera3D.unproject_position.
static func seen_at(camera: Camera3D, place: Vector3) -> Vector2:
	var at := camera.unproject_position(place)
	var middle := camera.get_viewport().get_visible_rect().size.y / 2
	return Vector2(at.x, middle + (at.y - middle) * tall(camera))
