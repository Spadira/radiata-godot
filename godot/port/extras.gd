class_name PortExtras
## What this port adds to the original, one switch each. All of them are on, as in the playtest; with a switch off the original's behaviour is there. Checks that compare with the original make their fights
## without PortPlayed (fight.gd), so none of this touches them. Turbo, battle control and camera are lines of the settings.

static var lead_others := true     # L2 and R2 hand the lead of a fight to another of the party; SELECT held: the computer leads
static var help := true            # L3 heals and supports, with the arrow over who is meant
static var charge := true          # a spell grows while the button is held
static var spells := true          # mages learn spells with their level
static var pages := true           # attacks, support, ability and ornaments of companions on the page Status
static var turbo := true         # R3 or F6 makes the game faster
static var forge := true           # two smiths strengthen the weapons of companions
