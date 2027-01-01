// Page People of the menu: where everybody is at the moment and through which doors one gets there. The game lets all its people live by the clock, also where Jack is not;
// each has a record with the room of the moment (radiata-decomp/docs/field.md, save-data.md). Here a copy of that is made twice a second; the names of the rooms and the doors
// between them come from the disc (placenames.py -> player_places.inc). Whether a door is open just now is not looked at.
//
// Where they will be: everybody who lives by the clock has a plan of the day in memory, a script whose labels are times (radiata-decomp/docs/field.md). We read on from the label
// the game has reached and note every order c1, "this room from now on". Nothing is started or written. At midnight it ends: in the night the game hands out the plans anew,
// by the story and by chance. A scene can take a plan away or give another one at any time; nobody can see that coming, so it is said on the page.
//
// Records: [[[37FE88] + 54] + 20] + 370 * person: +1D bits 3-4 = 1 a friend, +38 name, +84 room (low 10 bits, 0 = nowhere). For the plan: +7C its number, +258 the script, +25C the label it comes to next,
// +33C when that is, +332 bit 0 being changed, bit 4 is wherever Jack is, +333 bit 0 being gone through anew, +348 follows somebody. Room of the moment: [[37FE78] + 4]. Clock: [37F9B4] + 8, 216000 an hour.
#include "runtime/player_people.h"

#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <mutex>

#include "runtime/player_attacks.h"
#include "player_places.inc"

namespace
{
constexpr uint32_t kRam = 32u << 20, kPeople = 305u, kEvent = 265u, kRooms = sizeof kRoomNames / sizeof *kRoomNames;     // 265 "Event" stands for Jack's room
uint32_t word(const uint8_t *ram, uint32_t at) { uint32_t v = 0; at &= 0x1FFFFFFFu; if (at + 4u <= kRam) std::memcpy(&v, ram + at, 4); return v; }
struct One { std::string name; uint16_t room = 0; bool isFriend = false; Plan plan = Plan::kNone; std::vector<std::pair<uint32_t, int>> later; };     // later: second of the day and room
constexpr int kStory = -1;                                    // in place of a room: it depends on something we do not know

// One part of a plan, from its label to the next stop. A question about the story has two ways on; both are followed, and what they come to is collected.
struct End { int room; uint32_t next; bool operator==(const End &) const = default; };      // room -2: stays as it is; next 0: the plan is over
void part(const uint8_t *ram, uint32_t at, int room, std::vector<End> &ends, int deep)
{
    for (int k = 0; k < 200; ++k)
    {
        const uint32_t w = word(ram, at), op = w & 255u, args = op < 0xF0u ? w >> 8 & 255u : 0u, bits = w >> 16 & 255u; uint32_t next = at + 4u + 4u * args;
        if (op == 0x00u) { ends.push_back({room, 0u}); return; }
        if (op == 0xC1u) room = bits & 0x85u ? kStory : bits & 2u ? (int)(word(ram, at + 4u) & 0xFFFFu) : 0;             // 80: where Jack is, 4: a variable, 1: somebody else
        else if (op == 0x01u || op == 0x05u || op == 0x0Du) break;                                                              // other ways to go somewhere else; no plan has them
        else if (op == 0x02u)
        {
            const uint32_t a = word(ram, at + 4u); const bool asks = (a >> 24 & 0x7Fu) != 0u; if (asks) { if (deep > 10) break; part(ram, next, room, ends, deep + 1); }
            next = at + 8u + (a >> 24 ? 8u : 0u) + 4u * (uint32_t)((int32_t)(a << 8) >> 8);
        }
        if (!(w >> 31)) { ends.push_back({room, next}); return; }
        at = next;
    }
    ends.push_back({kStory, 0u});
}

void readPlan(const uint8_t *ram, uint32_t e, One &o)
{
    if (word(ram, e + 0x330u) >> 16 & 0x10u) { o.plan = Plan::kWithJack; return; }
    if (!word(ram, e + 0x258u) || (word(ram, e + 0x330u) >> 16 & 0x101u) || (word(ram, e + 0x348u) & 0xFFFFu)) return;
    uint32_t at = word(ram, e + 0x25Cu); const uint32_t due = word(ram, e + 0x33Cu); if (!at) { if (due == ~0u) o.plan = Plan::kRead; return; }        // over: stays until midnight
    for (uint32_t last = 0, k = 0; k < 200u; ++k)
    {
        const uint32_t w = word(ram, at), t = w >> 8 & 0x1FFFFu; const bool label = (w & 255u) == 0xF0u && (w >> 28 & 7u) == 1u && t >= last && t < 86400u;
        if (k == 0 && (!label || t * 60u != due)) return;                      // not what we take it for: then nothing is said
        std::vector<End> ends; if (label) part(ram, at, -2, ends, 0); else ends.push_back({kStory, 0u});
        const bool one = std::all_of(ends.begin(), ends.end(), [&](const End &x) { return x == ends[0]; }); const End x = one ? ends[0] : End{kStory, 0u}; last = label ? t : last;
        if (x.room != -2) o.later.push_back({last, x.room}); if (x.room == kStory || !x.next) break; at = x.next;
    }
    o.plan = Plan::kRead;
}
std::mutex s_lock; std::vector<One> s_all; uint32_t s_room = 0, s_minute = 0;
}

void playerPeople(const uint8_t *ram)
{
    static int s_wait = 0; if (!ram || --s_wait > 0) return; s_wait = 30;
    const uint32_t actors = word(ram, 0x37FE88u), list = actors ? word(ram, actors + 0x54u) : 0u, table = list ? word(ram, list + 0x20u) & 0x1FFFFFFFu : 0u, scene = word(ram, 0x37FE78u), saved = word(ram, 0x37F9B4u);
    if (table < 0x100000u || table + kPeople * 0x370u > kRam || !scene || !saved) { std::lock_guard<std::mutex> l(s_lock); s_all.clear(); return; }
    std::vector<One> all(kPeople);
    for (uint32_t k = 2; k < kPeople; ++k)
    {
        if (k == kEvent || (word(ram, table + k * 0x370u + 0x30u) >> 16) != k) continue;                                       // the number stands in the record as well
        all[k].name = personName(ram, k); all[k].room = (uint16_t)(word(ram, table + k * 0x370u + 0x84u) & 0x3FFu); all[k].isFriend = (word(ram, table + k * 0x370u + 0x1Cu) >> 11 & 3u) == 1u;
        readPlan(ram, table + k * 0x370u, all[k]);
    }
    uint64_t clock = 0; std::memcpy(&clock, ram + ((saved & 0x1FFFFFFFu) + 8u) % (kRam - 8u), 8);
    // PS2X_DAYLOG=<file>: every ten minutes of the game a line for each person, "minute person plan state room | second room ..", to compare with dayplan.py and with where they are later
    if (static const char *const s_file = std::getenv("PS2X_DAYLOG"); s_file)
    {
        static uint64_t s_last = ~0ull; if (const uint64_t ten = clock / 36000u; ten != s_last)
            if (std::FILE *f = std::fopen(s_file, "ab"))
            {
                s_last = ten; for (uint32_t k = 2; k < kPeople; ++k)
                {
                    if (all[k].name.empty()) continue; std::fprintf(f, "%u %u %u %d %u |", (uint32_t)(clock / 3600u), k, word(ram, table + k * 0x370u + 0x7Cu) & 0xFFFFu, (int)all[k].plan, all[k].room);
                    for (const auto &[second, room] : all[k].later) std::fprintf(f, " %u %d", second, room); std::fputc('\n', f);
                }
                std::fclose(f);
            }
    }
    std::lock_guard<std::mutex> l(s_lock); s_all = std::move(all); s_room = word(ram, scene + 4u) & 0x3FFu; s_minute = (uint32_t)(clock % 5184000u / 3600u);
}

std::string placeName(uint32_t room) { return room == 0u ? "nowhere at the moment" : room < kRooms && kRoomNames[room][0] ? kRoomNames[room] : "a place without a name"; }

PeopleNow peopleNow(PeopleShown shown)
{
    PeopleNow now; std::vector<One> all; { std::lock_guard<std::mutex> l(s_lock); all = s_all; now.room = s_room; now.minute = s_minute; }
    std::vector<int> doors(1024, -1); std::vector<uint16_t> from(1024, 0); static const auto s_next = []
    {
        std::vector<std::vector<uint16_t>> n(2048); for (size_t k = 0; k < sizeof kDoors / sizeof *kDoors; ++k) n[(kDoors[k][0] & 1023) + (k < kBothWays ? 0 : 1024)].push_back(kDoors[k][1] & 1023); return n;
    }();
    // first through doors that lead there and back; the others only to what has not been reached that way (some are leftovers no player ever sees)
    const auto walk = [&](std::deque<uint16_t> q, bool all) { while (!q.empty()) { const uint16_t a = q.front(); q.pop_front(); for (int one = 0; one <= (all ? 1 : 0); ++one) for (const uint16_t b : s_next[a + one * 1024]) if (doors[b] < 0) { doors[b] = doors[a] + 1; from[b] = a; q.push_back(b); } } };
    if (now.room)
    {
        doors[now.room] = 0; walk({(uint16_t)now.room}, false); std::vector<uint16_t> reached; for (uint16_t r = 0; r < 1024; ++r) if (doors[r] >= 0) reached.push_back(r);
        std::stable_sort(reached.begin(), reached.end(), [&](uint16_t a, uint16_t b) { return doors[a] < doors[b]; }); walk({reached.begin(), reached.end()}, true);
    }
    const auto party = companions();
    for (uint32_t k = 2; k < all.size(); ++k)
    {
        const One &o = all[k]; if (o.name.empty()) continue;
        Person p{k, o.name, o.room, o.room ? doors[o.room] : -1, o.isFriend, std::any_of(party.begin(), party.end(), [&](const Companion &c) { return c.who == k; }), {}}; if (p.with) p.doors = 0;
        if (shown == kFriends ? !p.isFriend : shown == kHere ? p.doors != 0 : shown == kNear ? p.doors < 0 || p.doors > 3 : false) continue;
        if (p.doors > 0) { for (uint32_t r = p.room; r != now.room; r = from[r]) p.way.push_back(r); std::reverse(p.way.begin(), p.way.end()); }
        p.plan = p.with ? Plan::kWithJack : o.plan;
        if (p.plan == Plan::kRead)
        {
            const auto stay = [&](uint32_t from, int room) { return Stay{from, 1440u, (uint32_t)std::max(room, 0), room > 0 && room < 1024 ? doors[room] : -1, room != kStory}; };
            p.day.push_back(stay(now.minute, o.room));
            for (const auto &[second, room] : o.later)
            {
                const uint32_t from = std::max(second / 60u, now.minute); Stay &before = p.day.back(); if (before.known && room != kStory && before.room == (uint32_t)room) continue;      // stays there, does something else
                before.to = from; const Stay s = stay(from, room); if (p.day.size() > 1u && before.to <= before.from) before = s; else p.day.push_back(s);      // overtaken: somebody late, or the clock was put on
            }
        }
        now.people.push_back(std::move(p));
    }
    std::stable_sort(now.people.begin(), now.people.end(), [&](const Person &a, const Person &b) { return shown == kNear && a.doors != b.doors ? a.doors < b.doors : a.name < b.name; });
    return now;
}
