// Charging spells, the arrow over the one who is healed, and the volty moves of the companions (player_charge.cpp).
#pragma once
#include <cstdint>
#include <memory>
#include <string>
#include <vector>

struct Guest;
struct Rectangle;

// In a fight. The one the player leads:
bool chargeHeld(const Guest &g);                                // the button of attacks is down
void chargeWait(const Guest &g, uint32_t me, int number, bool help, bool aims);        // a spell that begins at once is charged before it begins
int chargeReady(uint32_t me);                                   // .. and is this number once the button is let go; -1 = not yet, or nothing waits
void chargeLight(uint32_t me, uint32_t whom, int percent);     // a prayer began that heals so much of them
bool chargeWaits(uint32_t me);
void chargeBegun(const Guest &g, uint32_t me, uint32_t who, int number, bool aims, float sure = 0.0f);    // it has begun; sure: power it has at once (a volty blow)
bool chargeStep(const Guest &g, uint32_t me, uint32_t who, bool pad, float step);      // once a picture; true: the pad does nothing else
uint32_t chargeWhom(const Guest &g, uint32_t me);               // the friend the arrow stands over, 0 = none
void gaugeTake(const Guest &g, uint32_t me, float points);      // of the volty gauge
void chargeOver(const Guest &g);
bool voltyBlow(const Guest &g, uint32_t me, uint32_t who);      // Square, for those who have none on the disc
bool voltyBlast(uint32_t who);

// The window: arrow and ring over the picture.
bool chargeShows();
struct ChargePicture { int x, y, w, h; std::vector<uint32_t> px; };         // premultiplied, red first
std::shared_ptr<ChargePicture> chargePicture(float x, float y, float w, float h);       // of the picture's place in the window; nullptr = nothing to see
