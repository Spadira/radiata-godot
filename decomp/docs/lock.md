# Interrupt-lock code generation: findings (Fable, 2026-12-18)

## RULE 1 (prologue sb/sw order; lock constructed first) -- SOLVED
The status read in the lock constructor is NOT a CodeWarrior `asm { mfc0 s, $12 }` block. It is a
GCC-style volatile inline asm:

    __asm__ volatile ("mfc0 %0, $12" : "=r"(s));

`volatile` makes the instruction a scheduling barrier; the plain asm block (and `__asm__` without
`volatile`) does not. Proof: f_00141160 exact with only that change (src/elf/f_00141160.cpp).

Why (compiler 3.0b38-fold, image base 0x400000; Scheduler.c):
- Block scheduler 0x4c3da0 (driver 0x4c3ef0, run twice from CodeGen 0x436e69 "schedule before" RA and
  0x43721a "schedule after"; both with issue width 2, machine tables 0x566368 / 0x566348).
  Nodes are built last-to-first (0x4c34f0 make node, 0x4c38d0 dependencies, 0x4c3560 list insert).
- Pick function 0x4c3bf0: first ready node in original order, replaced by a later one only if strictly
  better on: (1) slack <= current cycle, (2) number of successors it would make ready (0x4c3bc0),
  (3) critical path length (+0x18); ties keep ORIGINAL order.
- Dependencies 0x4c38d0: register def/use lists; memory via may_alias 0x4ba620 (stack slots of one
  object at different offsets do not alias, so `sb on` / `sw vt` are free to swap); instructions with
  flags & 0x100108 are serialised against everything (0x4c3690 + list 0x59b0c2).
- With the plain asm block the mfc0 is an ordinary instruction. After register allocation the vtable
  temp and the `lui v0,1` mask both live in $v0, so `sw v0,vt` gets an anti-dependency edge to
  `lui v0,1`, whose only predecessor it is: criterion (2) gives the sw priority over the last
  parameter move and the `sb zero`. Result `sw; move s0,a1; sb` whatever the source order of the two
  stores (tested: on/vt order, virtual class, base-class flag, volatile member: all identical).
- With `__asm__ volatile` the mfc0 is a barrier: every earlier instruction is its predecessor, the
  `lui v0,1` has two predecessors, criterion (2) ties, original order (param moves, sb, sw) is kept.

Investigation trick: `#pragma schedule off` (investigation only) shows the unscheduled order.

Matched with rule 1 (all exact, project defaults; with opt_common_subs off + opt_propagation off,
except 001383d0 which uses neither):
  src/elf/f_00141160.cpp, f_00125680.cpp, f_00125d20.cpp, f_001383d0.cpp, f_00139400.cpp,
  src/ovl_1a2380/f_001b2f10.cpp
Side notes from these: a void-looking function whose temps start at $v1 (v0 never used) is declared
`int` with no return statement (00125d20, 001b2f10). 001383d0's "hoisted 4 in a2 instead of a0" went
away with the barrier too. 00139400: `int i = 0;` declared BEFORE the lock object; the unlink is two
block scopes each with its own `E* t = a0->m14; E* e = (E*)(o + (int)t);`.

## RULE 2 (lock constructed AND destroyed in one function; vptr address CSE'd into an s-register) -- SOLVED
Same cause. Without the barrier the optimiser/CSE and scheduler treat ctor..dtor as one stretch; with
`__asm__ volatile` no manual-struct trick is needed: the plain template
    struct IL { unsigned char on; char pad[3]; void* vt;
        IL()  { int s = 0; on = 0; vt = &D_vt; __asm__ volatile ("mfc0 %0, $12" : "=r"(s));
                if (s & 0x10000) { f_0011c2a0(); on = 1; } }
        ~IL() { vt = &D_vt; if (on) f_0011c2f0(); } };
gives retail. Matched: src/elf/f_00138230.cpp (CSE on, no pragmas; registers needed `int i; E* t; int n`
declared in that order with `t = a0->m14` inside the loop), src/ovl_1a2380/f_001f4740.cpp (two locks in
two scopes, no pragmas).

## RULE 3 (dead `move reg,$zero` in front of `mfc0 reg`) -- SOLVED (was the "open" item in hand-match.md)
The status local is initialised: `int s = 0;` before the `__asm__ volatile`. The zero survives when the
lock is constructed after other code (001f4740 second lock: `move a0,zero` scheduled ahead of
`sb zero`), and disappears when the lock is the first thing in the function. Tested: adding `= 0` keeps
00141160, 00139400, 001383d0, 00125680, 001b2f10, 00138230 exact, so `int s = 0;` can stand everywhere. In the sources it stands in 00139100, 001f4740, 001b1f40, 001b1d20, 001b11c0, 001b14a0 and 001b0ac0; 00141160, 00125680, 00125d20, 001383d0, 00139400, 00138230 and 001b2f10 still have plain `int s;`.
Not it: "+r" constraint, `register int s`, a `Status()` inline returning s (all leave no move).
It could replace the `asm { daddu s, zero, zero; mfc0 s, $12 }` spelling, which src/elf/f_001300c0.cpp still has in Lock() (and `asm { mfc0 s, $12 }` in the constructor).

## RULE 4 (lock destructor stores scheduled before the last volatile global store) -- SOLVED, same cause
001b1f40 (`//@ __dt__10K_0014e900Fv = f_001b1f40`) exact on the first compile with the rule-1 template
inside a real destructor (member `Ka_0014e918 { int id; virtual ~Ka_0014e918() { if (id >= 0)
f_001121f0(id); } }` at 0xc99c8, three `REG(x) = 0` volatile stores after the lock scope).
001b1d20 exact too (2 compiles): own counter per loop (`int i; int j;`), `int` return without a return
statement, and the 64-bit DMA tag written as
    ((Tag*)((int)&a0->tags[j] | 0x20000000))->v =
        ((unsigned long)(unsigned)(int)((char*)((j << 11) + (int)a0) + 0x40) << 32) | 0x30000080;
with `struct Tag { unsigned long v; long pad; }` -- this gives retail's `dsll32 x,0; dsrl32 x,0;
dsll32 x,0; or` (see block 2).

## RULE 5 (00139100, "ctor store order under opt_common_subs off") -- SOLVED, same cause
No pragma at all: with the barrier the vptr address is not shared between ctor and dtor, so the earlier
workaround (opt_common_subs off) is not needed and the natural source matches on the first compile
(src/elf/f_00139100.cpp; plain `a0->m14[i].mX = ...` statements, `do { j = next; if (j == 0) break; }
while (!(a1 < e[j].mc));`).

Block 1 total: 11 functions exact (00141160 00125680 00125d20 001383d0 00139400 00138230 00139100 in
src/elf; 001b2f10 001f4740 001b1f40 001b1d20 in src/ovl_1a2380).

## BLOCK 2 (64-bit zero-extend before a 32-bit OR): SOLVED later for 002d8450 / 002d8310 (both exact): a general bit setter `mc &= ~m; mc |= v & m;` called with the mask 0xffffffff leaves the `dsll32/dsrl32` pair (hand-match.md note 376). The notes from before:
What works: a real 64-bit OR. `((unsigned long)(unsigned)(int)ptr << 32) | K` stored into an
`unsigned long` gives `dsll32 x,0; dsrl32 x,0; dsll32 x,0; or; sd` (001b1d20 exact).
The open shape (002d8310: `lw old; lui 0x8000; or; sw zero,mc; dsll32 v,0; lw mc; dsrl32 v,0; or; sw mc`;
002d8450 the same with the value from `*p++`) is: value zero-extended, member cleared in memory,
reloaded, OR'd, stored with NO truncation pair before the `sw`.
Reproduced exactly up to an extra trailing `dsll32/dsra32` truncation by
    void Set(unsigned long v) { mc = 0; mc = mc | v; }      // int mc
Every way of doing a 64-bit OR into a 32-bit destination keeps that truncation (tested: int / unsigned /
pointer / enum / `unsigned:32` bitfield destination, `|=` (narrows the RHS instead: dsll32/dsra32 only),
unsigned long long, inline returning int, inline taking int, `*(long*)&mc |= v` (ld/sd), explicit
`& mask` with unsigned long mask (materialises 0xffffffff via ori/dsll/ori or pcpyld and uses `and`),
`(v << 32) >> 32` (folded to the same AND), union { unsigned long q; struct { unsigned lo:32; } }
(spilled to the stack), Q{unsigned long lo:32; hi:32} by value (spilled, read back with lw)).
The same in 2.4.1 and stock 3.0b38.
Closest structural twin: a 64-bit-typed 32-wide bitfield, `struct J { char p[0xc]; long v : 32; };
a->v = 0; a->v |= x;` compiles to `sdr/sdl zero; dsll32 x,0; dsrl32 x,0; ldr/ldl; or; sdr/sdl` = retail's
sequence exactly, but with unaligned 8-byte accesses (the field only has 4 bytes of storage: sizeof(J)
== 0x10) where retail has lw/sw. `unsigned v : 32` / `int v : 32` / enum / template-width / union-member
32-bit bitfields are all turned into plain members (no shift pair). (Wrong track, see the heading: no such field and no compiler difference is needed.) So the remaining gap seemed to be the access
width of a `long`-typed 32-wide bitfield (ours: 8 bytes unaligned, also in 2.4.1; retail: 4 bytes).
Either retail's compiler build accesses such a field with its 4-byte storage unit (candidate compiler
difference; the place that picks the access size was not located), or there is a declaration that does
it which was not found. Not tested: #pragma/align options affecting bitfield units beyond pack(4).
003ace00 (24-bit): `union { int w; struct { unsigned id:24; unsigned kind:8; } f; }` read from a local
copy gives the right register sequence (`dsll32 a1,v,8; sra v0,v,0x18; dsrl32 a1,a1,8; andi 0xff`) but the
local is spilled (sw/lw on the stack); retail uses the loaded word directly. Exact since: `src/ovl_381180/f_003ace00.cpp`.

## RULE 6 (empty if/else after each mutex call: `bgez v0,L; nop; b L; nop`) -- SOLVED (hand-match "Open" item)
The mutex helpers keep their result in a bool local instead of returning from each arm:
    bool lock()   { bool r; if (f_00112220(id) < 0) r = false; else r = true; return r; }
    bool unlock() { bool r;
        if (f_00112cb0()) { if (f_00112210(id) < 0) r = false; else r = true; }
        else              { if (f_00112200(id) < 0) r = false; else r = true; }
        return r; }
The caller ignores the result; the assignments die late and the branch skeleton stays. `return false;
return true;` in each arm is removed completely. unlock() then needs `#pragma always_inline on`
(otherwise it is called out of line: `jal 0`). No optimiser pragma is involved (tested
opt_dead_assignments / opt_dead_code / opt_lifetimes / opt_propagation off: no effect either way).
Matched with rules 1+3+6: src/ovl_1a2380/f_001b11c0.cpp (was 27 off), src/ovl_1a2380/f_001b14a0.cpp
(was 94 off; also: natural constants in the tag loop instead of `ref`/`unc` locals,
`wrap(i) { return (m9990 + i) % m9990; }` without a cap local, and the sector result stored in the
function's own `w` (`w = a0->sector(..); a0->advance(w);`) which puts it in $a2).
With the barrier none of these three needs opt_common_subs / opt_propagation / opt_loop_invariants off.

001b0ac0: 100 off -> 44 off with the same changes plus `0 > d % a0->m9990` (slt $at) and no `cap`
locals. Exact since, see `src/ovl_1a2380/f_001b0ac0.cpp`; at that time build/_hand/f_001b0ac0_best.cpp was left untouched (overwriting it was not permitted),
the improved draft is appended below. Open there at that time, solved since: volatile-register choice in the first block
(bp/fp/m0: retail bp=t2 fp=t3 m0=t1), `madr = m0 - (n << 4)` computed after the mutex guard's stores,
register pairs in the two tag-id blocks.

## Hypotheses ruled out for rule 1 (all gave the same wrong `sw vt; move sN,aN; sb` order)
source order of `on = 0` / `vt = ..`; real virtual class with the flag as own member; flag in a base
class (fix 155 form) with virtual dtor; volatile flag member; parameter cast copies; no pragmas /
opt_common_subs off only; compilers 2.4.1 and stock 3.0b38; `__asm__` WITHOUT volatile.
Mask constant `0x100` instead of 0x10000 (no `lui`) did not change it either: the edge is the
anti-dependency on the reused register, whichever instruction redefines it.

## Compiles: about 150 (all through match.py / score.py / match.compile_source).

## Appendix: old draft of f_001b0ac0 (44 off). Do not use it: the exact version is `src/ovl_1a2380/f_001b0ac0.cpp`. It differs in the order of the locals (`fp`, `bp`, `m0`), works out `chcr` before `madr` and `n` before `bit` (the exact one the other way round), has `(int)a0->buf` and `a0->m9990 - a0->m9994` written out at each use, and reads `m99b4` as volatile
```cpp
/* Resumes the movie decoder's DMA after f_001b11c0 stopped it: from the saved IPU and
 * channel registers it works out where the to-IPU chain must restart (address, tag address,
 * count, tag id), fixes up the sector queue, restarts the from-IPU channel, replays the
 * IPU's bit position and restarts the to-IPU channel.
 * (Older remark, before the changes that gave 44 off.) 100 off (alignment-aware). Same pragmas and same open points as
 * f_001b14a0_best.cpp (empty if/else kept after each mutex call, dead `move a0, zero`
 * before the last mfc0); also open here: retail picks the tag id with branches where this
 * gets movz, and tests the remainder with `slt $at, x, $zero` where this gets bltz. */
#include "auto.h"
#pragma tailcall off
#pragma always_inline on

extern "C" {
int f_00112220(int);
int f_00112cb0();
int f_00112210(int);
int f_00112200(int);
int f_0011c2a0();
int f_0011c2f0();
}

struct Mutex {
    int id;
    bool lock() { bool r; if (f_00112220(id) < 0) r = false; else r = true; return r; }
    bool unlock() {
        bool r;
        if (f_00112cb0()) {
            if (f_00112210(id) < 0) r = false; else r = true;
        } else {
            if (f_00112200(id) < 0) r = false; else r = true;
        }
        return r;
    }
};

struct Kl_0014e8a0 {
    Mutex* m;
    bool locked;
    Kl_0014e8a0(Mutex* mm) : m(mm), locked(true) { mm->lock(); }
    virtual ~Kl_0014e8a0() { if (locked) m->unlock(); }
};

extern char D_0014e928;
struct IL {
    unsigned char on; char pad[3]; void* vt;
    IL() { int s = 0; on = 0; vt = &D_0014e928; __asm__ volatile ("mfc0 %0, $12" : "=r"(s)); if (s & 0x10000) { f_0011c2a0(); on = 1; } }
    ~IL() { vt = &D_0014e928; if (on) f_0011c2f0(); }
};

struct Tag { long v; long pad; };
struct T {
    char p0[0x40];
    char buf[0xc8000];
    Tag tags[0x195];
    int m9990;
    int m9994;
    int m9998;
    int m999c;
    int m99a0;
    int m99a4;
    int m99a8;
    int m99ac;
    int m99b0;
    int m99b4;
    int m99b8;
    int m99bc;
    int m99c0;
    int m99c4;
    Mutex mutex;
    int m99cc;
    int m99d0;

    int sector(int addr) {
        int n;
        if (addr == (int)&tags[m9990 + 1]) {
            n = 0;
        } else {
            n = (unsigned)(addr - (int)buf) >> 11;
        }
        return n;
    }
    void advance(int n) {
        int d;
        int cap = m9990;
        int head = m9994;
        d = (n + cap - head) % cap;
        m9994 = (head + d) % cap;
        m9998 -= d;
    }
    int wrap(int i) { return (m9990 + i) % m9990; }
};

#define REG(a) (*(volatile int*)(a))
static inline void SetChcr(int addr, int v) {
    IL il;
    REG(0x1000f590) = REG(0x1000f520) | 0x10000;
    REG(addr) = v;
    REG(0x1000f590) = REG(0x1000f520) & ~0x10000;
}

static inline int TagId(bool end) { if (end) return 0; return 3; }
static inline bool Lt(int a, int b) { return a < b; }

void f_001b0ac0(T* a0) {
    int n;
    int bit;
    unsigned madr;
    int qwc;
    int tadr;
    int chcr;
    int m0;
    int buf;
    unsigned bp;
    int fp;
    bp = a0->m99c0;
    fp = (bp >> 16) & 3;
    m0 = a0->m99a4;
    n = fp + ((bp >> 8) & 0xf);
    bit = bp & 0x7f;
    qwc = a0->m99ac + n;
    tadr = a0->m99a8;
    chcr = a0->m99b0 | 0x100;
    madr = m0 - (n << 4);
    Kl_0014e8a0 l(&a0->mutex);
    buf = (int)a0->buf;
    if (madr < (unsigned)buf) {
        int size;
        bool atEnd;
        int id;
        int d;
        int m;
        qwc = (unsigned)(buf - madr) >> 4;
        size = a0->m9990 << 11;
        atEnd = true;
        tadr = (int)a0->tags;
        m = a0->m99a4;
        madr += size;
        if (m != buf && m != buf + size) {
            atEnd = false;
        }
        id = TagId(atEnd);
        chcr = ((a0->m99b0 & 0x0fffffff) | (id << 28)) | 0x100;
        d = a0->m9990 - a0->m9994;
        if (0 > d % a0->m9990 || d % a0->m9990 >= a0->m9998) {
            a0->m9994 = a0->m9990 - 1;
            a0->m9998 = a0->m9998 + 1;
        }
    } else {
        int from;
        int to;
        from = a0->sector(a0->m99a4);
        to = a0->sector(madr);
        if (from != to) {
            int id;
                int d;
            int p;
            int q;
            int b2;
            tadr = (int)&a0->tags[from];
            b2 = (int)a0->buf;
            qwc = (unsigned)(b2 + (from << 11) - madr) >> 4;
            p = b2 + (unsigned)(a0->m99a4 - b2) % (unsigned)(a0->m9990 << 11);
            q = b2 + (((a0->m9994 + a0->m9998) % a0->m9990) << 11);
            if (p == q) {
                id = 0;
            } else {
                id = 3;
            }
            chcr = ((a0->m99b0 & 0x0fffffff) | (id << 28)) | 0x100;
            d = to + a0->m9990 - a0->m9994;
            if (0 > d % a0->m9990 || d % a0->m9990 >= a0->m9998) {
                a0->m9994 = to;
                a0->m9998 = a0->m9998 + 1;
            }
        }
    }
    if (a0->m99b4 && a0->m99b8) {
        REG(0x1000b010) = a0->m99b4;
        REG(0x1000b020) = a0->m99b8;
        SetChcr(0x1000b000, a0->m99bc | 0x100);
    }
    if (a0->m9998 != 0) {
        while (REG(0x10002010) < 0) { }
        REG(0x10002000) = bit;
        while (REG(0x10002010) < 0) { }
    }
    REG(0x1000b410) = madr;
    REG(0x1000b430) = tadr;
    REG(0x1000b420) = qwc;
    if (a0->m9998 != 0) {
        SetChcr(0x1000b400, chcr);
    }
    REG(0x10002010) = a0->m99c4;
    a0->m99d0 = 1;
}
```
