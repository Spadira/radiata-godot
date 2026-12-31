// How high the picture is (PortFraming, port/framing.gd): the original draws 448 of the 480 lines its camera reckons with over the whole height, so everything is as wide as here and a fifteenth
// taller, and what lies in the first and last 16 lines is never seen (Camera_SetUsualLens 0027af70: 4/3 x 15/14 x 448 / 640 = square dots; half angles .4094 and .2149 on a wide picture, not .2303).
const uint FRAMED = 32768u;              // PortFraming.LAYER: cameras that show the picture of the game; not those of portraits, maps and panes

// A corner of a mesh where the picture shows it. layers = CAMERA_VISIBLE_LAYERS, which only vertex() and fragment() know.
vec4 framed(vec4 at, uint layers) {
	at.y *= (layers & FRAMED) != 0u ? 480.0 / 448.0 : 1.0;
	return at;
}
