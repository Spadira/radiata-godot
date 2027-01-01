/* People, skills and attacks: the layouts with names. Nothing in src includes this file
 * yet; it is for reading, and for new code. Evidence for each name: docs/battle-data.md.
 * "?" = probable, not proven. Fields without a name are unknown. */
#ifndef BATTLE_DATA_H
#define BATTLE_DATA_H

enum Element { EL_NONE, EL_EARTH, EL_WATER, EL_FIRE, EL_WIND, EL_CURATIVE };

/* EffectEntry.id. Only those seen on a spell whose effect is known. */
enum Effect {
    FX_PARALYZE = 1, FX_FREEZE = 3, FX_BLAZE = 4, FX_BIND = 7, FX_CURSE = 9,
    FX_CURE_FIRST = 10, FX_CURE_LAST = 18,      /* one status each */
    FX_CURE_ALL = 19,
    FX_HEAL = 23                                /* amount: int, percent of maximum HP */
};

/* AttackDisc.kind; f_203862d0 sorts them for the battle AI. */
enum AttackKind { AK_HIT = 0, AK_SHOT = 1, AK_VOLTY = 2, AK_HELP = 3, AK_IDLE = 5 };

enum Skill {
    SK_EVASION_PLUS = 0x03, SK_LUCK_PLUS = 0x04, SK_PREVENT_POISON = 0x06, SK_PREVENT_BLIND = 0x08,
    SK_PREVENT_FREEZE = 0x09, SK_PREVENT_BLAZE = 0x0a, SK_PREVENT_CURSE = 0x0c, SK_PREVENT_BIND = 0x0e,
    SK_FIRE_DEFENSE = 0x11, SK_WATER_DEFENSE = 0x12, SK_WIND_DEFENSE = 0x13, SK_EARTH_DEFENSE = 0x14,
    SK_STATUS_CURE = 0x15, SK_AUTO_CURE = 0x16, SK_FIGHTING_SPIRIT = 0x17, SK_NINE_LIVES = 0x18,
    SK_100T_BODY = 0x19, SK_COMPLETE_DEFENSE = 0x1a, SK_FIERCE_DEFENSE = 0x1b, SK_BAD_CARRIER = 0x22,
    SK_SHARP_EDGE = 0x23, SK_SAVE_VOLTY = 0x26
};

struct EquipSlot { unsigned short item; unsigned char m2, m3; };

/* One of the game's people; table at [[[D_0037fe88]+0x54]+0x20], index = person number. */
struct Person {
    int m0;
    char p4[8];
    int hp;                      /* 0c */
    int maxHp;                   /* 10 */
    char p14[0xc];
    int atk;                     /* 20 */
    int def;                     /* 24 */
    int eva;                     /* 28 */
    int luk;                     /* 2c */
    unsigned char m30;
    unsigned char level;         /* 31 */
    unsigned short id;           /* 32 */
    char p34[4];
    unsigned short name[18];     /* 38: ASCII + 28, capitals 6 more */
    int exp;                     /* 5c: total */
    unsigned char m60;
    unsigned char group;         /* 61: 4 Vareth, 0a light elves, 0b dark elves ? */
    unsigned char m62;
    unsigned char groupOrder;    /* 63 ? */
    unsigned char skill;         /* 64: enum Skill */
    unsigned char skillLevel;    /* 65 */
    char p66[0x1e];
    unsigned short room;         /* 84: low 10 bits */
    char p86[0x32];
    struct EquipSlot equip[5];   /* b8: weapon, armour, then accessories and carried things */
    char pcc[0x370 - 0xcc];
};

/* Attack set of a person on the disc (file kind 4, magic "0CPA"): header 0x40, then records. */
struct AttackRecordDisc {
    unsigned char key[3];        /* 0 in [1] or [2] fits everything */
    unsigned char motions;       /* 3 */
    unsigned char links;         /* 4: n of the matrix n * (n + 1) behind this head */
    unsigned char combo[5];      /* 5: ff = empty */
    unsigned short length;       /* a */
};

struct EffectEntry { int id; union { float strength; int amount; } v; };   /* id: low 12 bits */

/* One attack: 16 bytes, then `entries` times HitDisc. Read by f_20385cc0. */
struct AttackDisc {
    unsigned short motion;       /* 0: 25 + n = attack n, 14 = spell of a staff, 12 = Volty of Curtis and Zane */
    unsigned char entries;       /* 2 */
    unsigned char element;       /* 3: enum Element */
    unsigned short reach;        /* 4: ffff = no limit */
    unsigned char kind;          /* 6: enum AttackKind */
    unsigned char target;        /* 7: 3 foe, 0 or 1 own side ? */
    unsigned short m8;
    unsigned char ma;
    char pb[5];
};

/* Read by f_20385f30, which turns degrees into radians. */
struct HitDisc {
    unsigned char index;         /* 0: spell level or part of the attack ? */
    unsigned char m1;
    unsigned char flags;         /* 2: 10 ignores guard */
    unsigned char m3;
    unsigned short m4;
    unsigned short upAngle;      /* 6: 30, or 90 = straight up */
    unsigned short radius;       /* 8: ffff = no limit */
    unsigned short arc;          /* a: degrees */
    unsigned short again;        /* c: may hit the same foe again after; ffff = never ? */
    unsigned char me;
    unsigned char damage;        /* f: 0 none, 1 normal, 5 ignores DEF */
    float knockback;             /* 10: at most 10, times 20 in memory */
    float power;                 /* 14: times ATK */
    unsigned short m18, m1a;
    struct EffectEntry effect[4];/* 1c */
};

/* The same two in memory. */
struct Hit {
    float knockback, upAngle, again, radius, arc, power;   /* 00, 04 (negative), 08, 0c, 10, 14 */
    float m18;
    unsigned short m1c, m1e;
    unsigned char m20, m21, damage, flags, effects;        /* 20 .. 24 */
    char p25[3];
    struct EffectEntry effect[4];                          /* 28 */
    struct Attack* attack;                                 /* 48 */
};
struct Attack {
    struct Hit** hit; int hits; char p8; unsigned char element, kind, target, mc; char pd;
    unsigned short me; float reach; void* vt;
};
#endif
