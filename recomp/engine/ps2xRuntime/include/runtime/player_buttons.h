// Which key and which button of the controller does what (player_buttons.cpp). Chosen on the page Buttons of our menu.
#pragma once
#include <cstdint>
#include <string>

enum Action { kActCross, kActCircle, kActSquare, kActTriangle, kActL1, kActR1, kActL2, kActR2, kActSelect, kActStart, kActL3, kActR3,
              kActUp, kActDown, kActLeft, kActRight, kActWalkUp, kActWalkDown, kActWalkLeft, kActWalkRight, kActLookUp, kActLookDown, kActLookLeft, kActLookRight,
              kActQuickSave, kActQuickLoad, kActTurbo, kActWindow, kActDebug, kActions };
enum { kKey, kKey2, kButton, kColumns };                         // two keys and one of the controller

const char *actionName(int action);
std::string boundName(int action, int column);                  // "-" = nothing
std::string keysOf(int action);                                 // both keys, for help texts
void bind(int action, int column, int code);                    // 0 = nothing. Who had it before gets what this one had
void bindReset();
int bindListen(bool keys);                                      // the key or button that went down since the last frame, 0 = none, -1 = Esc
bool bindQuiet();                                               // nothing is held

void padSample(bool keys);                                      // the window's thread, as often as it can: asks the controllers
void padRead();                                                 // the game reads the pad (measurement)
uint32_t buttonsHeld();                                         // as the console's pad has them
void sticksHeld(float axis[4]);                                  // right x, y, left x, y
void buttonsFrame(bool off);                                    // the window's thread, every frame; for the next two. off: a new key is being chosen
bool actionPressed(int action);
bool actionReleased(int action);
