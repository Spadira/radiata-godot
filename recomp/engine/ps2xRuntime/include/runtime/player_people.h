// Where everybody is (player_people.cpp), for the list People of the pause menu.
#pragma once
#include <cstdint>
#include <string>
#include <vector>
enum PeopleShown { kFriends, kHere, kNear, kEverybody, kPeopleShown };
struct Stay { uint32_t from, to, room; int doors; bool known; };           // minutes of the day; known false: from here on it depends on the story; doors: from where Jack is now
enum class Plan : uint8_t { kNone, kRead, kWithJack };       // kNone: the game has no plan of the day for them now (scenes take it away), or it could not be read
struct Person { uint32_t who; std::string name; uint32_t room; int doors; bool isFriend, with; std::vector<uint32_t> way; Plan plan = Plan::kNone; std::vector<Stay> day; };       // doors: how many lie between, -1 = no way known; way: the rooms one comes through, the last is theirs; day: from now to midnight
struct PeopleNow { uint32_t room = 0, minute = 0; std::vector<Person> people; };
void playerPeople(const uint8_t *ram);                      // once per vertical blank, on the game's thread
PeopleNow peopleNow(PeopleShown shown);
std::string placeName(uint32_t room);
