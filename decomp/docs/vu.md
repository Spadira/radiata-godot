# VU0 (COP2 macro mode) recipe — batch 32 notes

Tools: `python tools/py/look.py 0xADDR` with `text()` of `tools/py/vu0.py` for the vector words, which look.py alone shows wrongly (`bbit032` for lqc2); the scratch script used here, build/_hand/u43_look.py, is gone (= look.py with every lqc2/sqc2/COP2 word
replaced by `vu0.text()` using the real base register name). Copy the `**` lines straight into
an `asm { }` block, replacing the base register with the C local that holds it.

## What is asm, what is C
- Only the COP2/lqc2/sqc2 instructions are asm. Everything else (prologue, address arithmetic
  `addiu a3, a0, 0x90`, `addiu v0, sp, 0x10`, stack copies, float compares, calls) is C.
- Base registers: put each address in a C local (`float* p = (float*)(a2 + 0x10); float* s = r;`)
  and use the local as the asm base (`lqc2 vf24, 0(p)`). The compiler computes the address and
  schedules it before the block. Stack vectors: `float r[4] __attribute__((aligned(16)));` or
  `__int128 s[1];`.
- One multi-line `asm { ... }` block for the whole VU run works (002021d0, 00284df0); the older
  one-`asm{}`-per-line spelling (001c4da0) is equivalent.
- Results come back through a stack vector: `sqc2 vf, 0(s)` then read `r[0]` in C (lwc1).

## Scheduling
- A CodeWarrior `asm { }` block is NOT a barrier; its instructions are not moved, C code around
  it is scheduled normally.
- FPU divide placed in a jalr delay slot (retail `lw t9; lw t9; jalr; div.s f12`), ours gave
  `div.s; nop; nop; lw; jalr; nop; nop`: retail did the divide in a GCC volatile asm inline:
    static inline float FDiv(float a, float b) { __asm__ volatile ("div.s %0, %0, %1" : "+f"(a) : "f"(b)); return a; }
  ("+f" gives div.s f12,f12,f1 — same register in and out; "=f"/"f" gives a different dest).
  (00284df0). Probably also the fix for other open div.s-scheduling items (0027e1b0). (It was not for 0027e1b0: never exact, proven equal in `equivalent/`.)

## Recurring templates
- Matrix diag-scale (vf11-14 * vf15, vadday/vmaddaz/vmaddw into vf5): src/ovl_1a2380/f_001c4da0.c,
  f_002021d0.c — `#pragma opt_common_subs off`, locals `p, q, r` = matrix, scale vec, out.
- Vector length into a float: 00284df0 (vmul/vaddw/vadday/vmaddz/vsqrt/vwaitq/vaddq).

## Binding (important)
- A parameter NAMED like a MIPS register (`a0`, `a1`) used as an asm operand is the physical
  register, not the C variable: after a call it is garbage (001f7c50: ours `lqc2 vf1, 0(a1)`
  where retail has `0(s1)`). Copy the parameter into a local first (`int m = a1;` or
  `float (*m)[4] = a0;`) and use the local; it then lives in an s-register across calls.
  Name parameters something else (`p0`) when unsure.

## Non-VU leftovers met (the first is SOLVED below)
- `lui; mtc1; nop; swc1` constant float member store after the block (001f7c50, 25.0f at 0x23c):
  ours gives `lui; sw`. Tried: plain, double literal, (float)25, local k, opt_propagation off,
  inline setter, inline float return, ternary, volatile. All give `sw`. SOLVED later (see "KEY: volatile GCC asm unlocks"): the vector piece just before the store as `__asm__ volatile`, then the plain store.
- CORRECTION to the brief (docs/hand-match.md): a C local NAMED like a register (`int a3; int t0;`) is NOT bound to
  that register when used in an `asm { }` block: the asm text `a3` means physical $a3 and the C
  local is a separate variable (002196f0). Use ordinary local names (`w`, `x`) as asm operands;
  the allocator then picks registers like for any C value. Physical register names in asm
  (`t1` in `cfc2.i t1, vi0`, 001ea9e0) are plain physical registers.
- MMI instructions are fine in asm blocks with C-local operands: `pextlb x, zero, w`,
  `pextlh`, `ppach`, `ppacb`, `qmtc2 w, vf1`, `qmfc2.i x, vf1`, `vcallms 2016`, `nop`.

## 128-bit copies around asm
- 00202e80: retail `lq 0x10(a3); sq; lqc2; addiu v1,a3,0x20; lq 0(v1); sq` — the second copy's
  address is not folded. SOLVED later (see "Bitmap-gated AABB loop": volatile GCC lqc2, then `V* src = &e->m20;`). Not reproduced by: plain members, a 32-byte struct copy (both lq's
  scheduled before the asm), `*s++` pointer, opt_propagation off + pointer local, an inline copy.

## Stack input vectors built in C (002b3800)
- `struct { float x, y, z, w; } __attribute__((aligned(16))) s;` filled in retail store order;
  a zero component as an INT store (`FIELD(int, &s, 4) = 0;`) — a float `0.0f` store shares
  its constant and address with later float code (CSE) and moves everything.
- Parameters not named like registers (`float* p1` in $a1) can be asm bases directly when no
  call intervenes.
- Read result components into float locals in retail's FP-register order (hand-match.md notes 78, 168):
  `r = s.x; d = s.y; if (0.0f == d) d = 1.0f; r /= d; r += p1[1];`.

## Optimiser vs asm blocks
- A CW `asm { }` block stops IRO constant propagation: `v = 1;` before a block and used after it
  stays a register value (`addiu v0, zero, 1; andi v1, v0, 1`); after the block it folds.
- Parameter copies: a parameter needed in a different register (retail `move a1, a0` at entry)
  = a type-changing cast copy `char* o = (char*)p0;` declared LAST among locals (hand-match.md note 87).
- Split the asm block where retail computes an address mid-run (`asm{...vabs}; q = s; asm{sqc2 0(q)}`):
  C statements are not moved into/over asm instructions by the scheduler much.
- SOLVED later (001ce6b0 exact: `vcallms 2032` as its own `__asm__ volatile` before the C store; was 3 off): bitfield set to 1 with retail `addiu v0,zero,1; andi v1,v0,1; sll 5`
  after the asm; ours folds to `daddiu v1, zero, 0x20` (inline setter, member setter, typed
  member, local before asm (then the addiu sits before the asm), opt_propagation off: no change).

## GCC-style volatile asm for VU code (001e9960) — KEY
- `__asm__ volatile ("vwaitq\n\tvmulq.xyzw $vf16, $vf16, $Q\n\tsqc2 $vf16, 0(%0)" : : "r"(q));`
  is accepted (VU mnemonics, `$vfN`, `$Q`, operand `%0` as base) and assembles to the same words.
  Unlike `asm { }` it is a barrier for the optimiser AND the scheduler: a float value computed
  before it (`w = 2.0f * (1.0f - t) * t;`) stays there instead of being substituted into its
  only use after the next call; the address computation before it stays in place.
- Mixed use is fine: one barrier block + plain `asm { }` blocks in the same function.
- When a computation in retail sits BEFORE a VU block but ours sinks it past the block (or a
  call), switch that block to `__asm__ volatile`.

## Globals and interleaved C (001e9220, 2 off here; EXACT since with `#pragma peephole off`)
- VU state kept in a global block: pass the base as a `char*` local (`p = D_0037ee50;` with
  `extern char D_0037ee50[];`) -> `lui v0; addiu v0` before each block. Scalar fields that
  retail reaches as `lui at; swc1 %lo(at)` are separate typed externs (`extern float D_0037ee6c;`).
  A field written before the asm and read after it: declare it `volatile` (retail reloads).
- `#pragma opt_common_subs off` keeps the global base recomputed before each asm block. (The exact 001e9220 does without it: `peephole off` and `p = D_0037ee50;` written again before each block.)
- A VU instruction in a branch delay slot (retail `beqz v0, L; vmul.w ...`): put it in its own
  `__asm__ volatile ("vmul.w $vf15, $vf16, $vf16");` between the condition computation and the
  if. The delay-slot filler still moves it into the slot.
- Float sign select stays on the FPU with a ternary `D = ne ? -1.0f : 1.0f;` (hand-match.md note 102).
- SOLVED later (`#pragma peephole off`, `bool c = !(!Odd(D));`, hand-match.md note 194; what follows is the best before that): the bool chain `sltu; xori; xori; andi 0xff` — best `.cpp` `static inline int
  Even(int n) { return (n & 1) == 0; }` + `unsigned char ne = Even(x) ^ 1;` gives
  `xor v0,v0,zero; sltiu` for the first two.

## VU register save/restore + call (00207290, exact)
- Retail saves vf5/vf26-31 to a stack `__int128 save[7]` around a call: two plain `asm { }`
  blocks with sqc2/lqc2 at 0..96(p). Use a block-scoped address local for the save
  (`{ __int128* p = save; asm {...} }`) and a separate local for the restore, so each gets $v0/$v1
  as retail.
- The transform block whose output stack vector is ALSO passed to the call: make it
  `__asm__ volatile (... : : "r"(q), "r"(v), "r"(m))` — otherwise CSE reuses q for the call
  argument (`move a1, v0` where retail recomputes `addiu a1, sp, 0x10`).
  GCC operand syntax: `$vfN`, `$ACC`, `$Q`; `%0` bases; one string per line joined with \n\t.

## Float code after a VU result (203cb890, exact)
- min.s/max.s: `asm { max.s d, d, h }` in place on the accumulating local with the constant in
  a float local `h = 0.5f;` assigned right before (where retail materialises it; an earlier
  assignment is hoisted to the top because asm blocks stop propagation). `FMin(d, 3.0f)` from
  auto.h (separate result) gives `min.s f12, f4, f0` straight into the argument register.
- Accumulate as retail: `float k = 0.1f / a0->m8; d = r[0]; d *= k; d /= a0->m60;`.
- Two calls `g(a0, f(a0, d))` where retail sets `mov.s f12` before `jal` and `move a0` in the
  delay slot: declare g with the float FIRST (`void g(float, S*)`, hand-match.md note 101).
- The input/output stack pair `V* q = &p; float* s = r;` (block scope, in that order) gives
  retail's v1/v0. With a loaded base (`(*a0)->ma4 + 0x10`, 203cb960) the two came out swapped
  whatever the order (11 off). EXACT since: `#pragma opt_propagation off` and one named local per step (`M* m = p0->m0; char* n = m->ma4; char* q = n + 0x10;`), hand-match.md note 199.

## SOLVED with `#pragma peephole off` (hand-match.md note 194): the "odd -> sign" bool chain (001e9220, 001e9060, 001e9140); in 001e9e10 and 001e6cf0 the same spelling gives the flags too, but their registers never matched (proven equal, `equivalent/`)
- Retail `andi 1; sltu; xori; xori; andi 0xff; beqz`. The answer is `#pragma peephole off` with `bool c = !(!Odd(D));`. Tried without that pragma (all wrong): bool/int inlines
  `!Odd`, `!Even`, `Even ^ 1`, `== false`, `!!(x != 0)` (folded to sltu), C `!` (always
  re-normalises with sltu), C uchar intermediates, C `((x!=0)==0)==0` (folded).
  Closest: .cpp `int Even(int n){return (n&1)==0;}` + `unsigned char ne = Even(x) ^ 1;`
  (gives `xor; sltiu` for `sltu; xori`, 2 off).
- 001e9e10 learned: retail's -1.0f/1.0f selected by moves are INT locals
  (`int m = 0xbf800000, o = 0x3f800000;` before the asm) and `FIELD(int, r, 0) = b ? m : o;`;
  float locals give mov.s.
- Constant float member stores via FPU after VU code (`lui; mtc1; swc1`, 001f7c50, 001f6560):
  every float spelling (local, inline float param, before-asm local) still gives integer `sw`. SOLVED later (see "KEY: volatile GCC asm unlocks"): make the vector piece just before the store `__asm__ volatile`.

## MMI transpose inside asm (001eb090, 14 off here; EXACT since)
- `lq t0, 0(m) ... pextlw/pextuw/pcpyld/pcpyud ... sq t0, 0(o)` with PHYSICAL t0..t7 and C-local
  bases works verbatim in one `asm { }` block together with the VU ops.
- `#pragma opt_common_subs off` stops stack-vector element addresses being CSE'd across the asm
  (retail `lwc1 0x34(sp)` vs ours `addiu a0, sp, 0x34` held across).
- SOLVED later (see "SOLVED 001eb090": pointer locals assigned after a volatile GCC asm): retail keeps row pointers `addiu a0, s0, 0x10; addiu v1, s0, 0x20` and stores `0xc(a0)`;
  ours folds to `0x1c(s0)` (tried pointer locals, loop, typed struct rows, propagation off).

## VU save around a call in a dispatcher (001b68a0, exact, 2 compiles)
- Save area bigger than what is saved: frame 0x70 needed `__int128 save[4]` for 2 sqc2s.
- A global object pointer re-read for each use (`lw` before the test and again in the jal
  delay slot): `extern volatile int D_...;`.
- Bitfields: `struct T { unsigned char type : 4; unsigned char b4 : 1; ... }` give the
  `dsll32/dsrl32` tests; switch cases in source order 0, 1 compare `beq 1` first.

## Branchy VU code (001e6de0, close here; EXACT since)
- Put each branch's VU ops in their own `asm { }` inside the C if/else; the delay-slot filler
  moves the last VU op of a branch into the `b` delay slot exactly like retail.
- Results read back after LATER asm blocks are re-loaded in retail: declare the stack vectors
  `volatile float r[4]` and pass `(float*)r` as the asm base.
- SOLVED later (every vector piece in front of such a store as `__asm__ volatile`, hand-match.md note 199). Remaining at the time: constant stores to the stack vector (`r[0] = 0.0f; r[0] = 1.0f;`) are
  `mtc1; nop; swc1` in retail, `sw`/reused f0 in ours (same open family as 001f7c50; pragmas
  opt_propagation/dead_assignments/arithtransformation/lifetimes off: no effect).

## Matrix * vector with a virtual pre-call (203b14a0, exact, 4 compiles)
- `struct C : VObjV {...}` and `if (!c->m61) c->v22();` give `lw t9,(s1); lw t9,0x60(t9); jalr`
  (vtable slot k at 8 + 4k; call with NO args so only `this` is passed).
- Float sum computed into a local BEFORE the constant stores: `float z = 50.f + c->m298;` then
  `s.w = 1.0f; s.x = 0.0f; s.y = 0.0f; s.z = z;` -> retail's lui/mtc1/add.s interleaved with sw.
- Asm bases as block-scoped locals declared in reverse register order (`M4* m` then `V4* q`
  -> q in v1, m in a0); `opt_common_subs off` so `&s` for the call is recomputed in the delay
  slot instead of sharing the asm base register.
- Fields reloaded after the asm (`lw a0,0x1c(s0)`) need a struct member, not FIELD(), or CSE
  hoists `addiu s0, a0, 0x1c`.

## Constant float vector stores (002649d0 family; SOLVED: 002649d0 is exact)
- PARTIAL FIX: `static inline void Set4(V4* v, float a, float b, float c, float d)
  { v->x = a; v->y = b; v->z = c; v->w = d; }` called as `Set4(&c, 255.0f, 255.0f, 255.0f, 255.0f)`
  gives retail's four separate `lui; mtc1 fN; swc1` (f0, f2, f1, f0) instead of one `lui; sw x4`.
  The exact 002649d0 uses this Set4, with `asm {}` blocks elsewhere in the same function: what counts is a `__asm__ volatile` piece in the SAME basic block as the stores (hand-match.md note 199: it switches the peephole pass off for its own block only). At the time: it only held while the function's other asm was GCC-style `__asm__ volatile`; with a CW
  `asm {}` inline in the same function it fell back to `sw`. A one-float version
  (`Set1(p, 0.0f)`) did NOT help in 001e6de0.
- SOLVED later (exact 002649d0: `__asm__ ("qmtc2 %0, $vf5" : : "r"(D_0037f340));` right after a `__asm__ volatile` piece in the same block): `qmtc2` of a float global: retail `lwc1 f0; mfc1 v1, f0; nop; qmtc2 v1, vf5`. Ours
  `lw v1` for every spelling (GCC "r"(k), CW `asm { mfc1 v1, k; qmtc2 v1, vf5 }` - the compiler
  rewrites the mfc1 of a memory float into lw; GCC asm rejects "f" operands to mfc1 and "=r"
  outputs as "illegal operand" (an "=r" output does work with a named FPR: `__asm__ volatile ("mfc1 %0, $f12
\tnop" : "=r"(hx) : "0"(hx))` in 001e9b60); CW `qmtc2 k, vf5` with a float k drops the load entirely).

## Unfolded constant branch `bnez $zero` (203c6da0 family of 4; SOLVED: `#pragma opt_foldconstants off`, hand-match.md note 199)
- Retail keeps `if (t == 0)` of an inline `Find(a, t)` called with t = 0 as `bnez $zero`, and the
  call path still passes `move a1, zero`. With `opt_foldconstants off` the plain call `Find(0)` keeps the branch. Without that pragma literal `0` is always folded (nested inline
  is not even inlined). `void* t = 0;` + `#pragma opt_propagation off` keeps the branch but
  puts t in a register (`move a1, zero; bnez a1`). opt_dead_code / opt_constant_propagation off:
  no effect.
- Same 4x4 matrix * vector asm as 203b14a0 (exact); copy a1 to a local (`V4* o = a1`) when
  it is the asm store base after a call.

## Bool chain `andi 1; sltu; xori 1; xori 1; andi 0xff` (001e9220 family, all exact but the last two, which are proven equal: 001e9060, 001e9140,
## 001e8e60, 001e8f70, 001e6cf0, 001e9e10) - SOLVED, see hand-match.md note 194
- Superseded by hand-match.md note 194 (`#pragma peephole off`, no opt_common_subs). Best before: `static inline int Even(int n) { return (n & 1) == 0; }` and
  `unsigned char ne = Even(D) ^ 1; __asm__ volatile ("vmul.zw $vf15, $vf16, $vf16");
  D_0037ee68 = ne ? -1.0f : 1.0f;` (.cpp, opt_common_subs off). Everything matches except the
  first two ops: ours `xor v, v, zero; sltiu v, v, 1`, retail `sltu v, zero, v; xori v, v, 1`
  (001e8e60: 9 off, all in that chain plus one register swap).
- Tried and worse: Odd()!=0 then `^1` (both xori folded away); bool helpers (extra sltu);
  `!Odd(n)` with int Odd = n & 1 (sltu; xori; andi 0xff; xori; andi 0xff - an extra andi from
  the bool promotion).

## qmtc2 of a float (001bac10, 002649d0 family) - SOLVED, both exact; see the next section and hand-match.md note 199
- Retail: `lwc1 f1, 0x6c(sp); mfc1 v0, f1; nop; qmtc2 v0, vf3`. Ours `lw v0, 0x6c(sp); nop`.
  `"r"(floatvar)` loads with lw as long as the value is only in memory; the exact 001bac10 copies it first (`float t0 = t;`), puts a volatile lqc2 piece in front and then `__asm__ volatile ("qmtc2 %0, $vf3" : : "r"(t0))`. (Tried before: also via a float copy with opt_propagation off, or an
  inline float parameter.) `"f"` is refused ("incorrect register type for 'qmtc2'"); CW
  `asm { qmtc2 k, vf3 }` with a float k is miscompiled (no load; register number of the FPR).
  The 2 lost instructions also shift a later alignment nop.
- Working parts of 001bac10: a GCC `__asm__ volatile (... "sqc2 $vf13, 0(%0)" : : "r"(a2))` lets a
  parameter be the asm base after a call (it stays in its own s-register; a CW `asm` would
  read the physical $a2). Sum order `add.s f2, f1, f2`: `float r1 = a1->m; float r = a0->m + r1;`.
  `sqrtf(d)` gives the inline sqrt.s.

## KEY: qmtc2 of a float -> GCC asm (found on 001ba4c0 / 001bac10; both forms occur in exact files, the exact versions of these two use the volatile one)
- `__asm__ ("qmtc2 %0, $vf4" : : "r"(f));` (no `volatile`) gives retail's
  `mfc1 v0, f12; nop; qmtc2 v0, vf4`. The `volatile` form dropped the nop in the drafts of that day, but that is no rule: 001ba4c0, 001bac10, 001ba8e0, 001bb040 and 001bb1c0 are exact with it and have the nop. Try both. (For a memory float it often
  loads with `lw`).
- For a float in memory (an out-parameter on the stack) the non-volatile form gives
  `lwc1 f1; mfc1; nop; qmtc2` only while the same load is CSE'd with a later float use
  (`*a3 = t;`). Retail additionally RELOADS t for that later use; separating the two loads
  (opt_common_subs off, or a volatile FSqrt barrier between) turns the first into `lw` again.
  001bac10 is at 21 off only because of this (lwc1 position + reload). EXACT since: `float t0 = t;` before the vector pieces, qmtc2 from t0, later `*p3 = t;` reads t again; every piece volatile.
- Side effect: switching the qmtc2 asm to non-volatile changed FPU colouring of a later compare
  chain in 001ba4c0 (f2/f3/f1 instead of f3/f1/f2), 15 off (EXACT since with ALL vector pieces volatile, qmtc2 included, which also gives the nop); the volatile form had the right
  colouring but no nop.
- Prologue: retail emits `addiu sp` before the first `addiu vX, a0, K` asm-base; ours schedules
  the base computations above it whenever a GCC asm (or volatile stack arrays) is present. SOLVED later (001e6de0, hand-match.md note 199): the FIRST vector block must be `__asm__ volatile` too; a CW `asm {}` there lets the base float up.
- 002649d0 follow-up (EXACT since: non-volatile qmtc2 and Set4 both work once a `__asm__ volatile` piece, there `vmove.xyz`, stands before them in the same block). At the time: with the qmtc2 asm non-volatile, `Set4` falls back to `sw` stores, and
  the global still loads with `lw` (no later float use to share). The Set4 FPU-store effect was
  only seen while a VOLATILE GCC asm with a float "r" operand sat before it. Best 16 off.

## Inverse-transform matrix (001eb170, exact, 3 compiles)
- 001eafd0 transpose-loop template + `struct M { union { float m[4][4]; __int128 q[4]; } u; }`
  local, opt_common_subs off (stack vector elements addressed directly), final copy as four
  explicit `o->u.q[i] = l.u.q[i];` (a struct assignment gives a word loop or grouped lq/sq).
- SOLVED 001eb090 (exact): the row pointers retail keeps (`addiu a0, s0, 0x10` then
  `swc1 f0, 0xc(a0)`) come from pointer locals assigned AFTER a volatile GCC asm:
  `__asm__ volatile ("sqc2 $vf4, 0(%0)" : : "r"(q)); r1 = o + 1; r2 = o + 2;
  o->w = -s.x; r1->w = -s.y; r2->w = -s.z;`. A volatile GCC asm stops the folding of
  `o + K` into the store offset for values computed after it. Assigning them before the asm
  materialises them too, but they then hold registers across it.

## KEY: volatile GCC asm unlocks retail's "unoptimised-looking" stores (00290e70, exact)
- After a `__asm__ volatile (...)` (here `vcallms 1824` split off a CW `asm { lqc2; nop }`):
  * constant float stores stay on the FPU (`mtc1 zero, f0; swc1`) instead of `sw`;
  * with `#pragma opt_common_subs off`, `{ V4* p = &a0->m80; p->f[0] = 0.0f; }` repeated per
    element gives retail's separate `addiu aN, a0, 0x80` per store (member setters fold).
- Split `cfc2.i $t1, $vi0` into its own volatile asm BEFORE computing the sqc2 base
  (`o = &a0->m50;`), then `__asm__ volatile ("sqc2 $vf8, 0(%0)\n\t..." : : "r"(o));` - this keeps
  the mtc1 hazard nop in place.
- Three loads stored in reverse colour order: `float a, b, c; c = ..; b = ..; a = ..;`.
- This also unlocked the constant-float-store class, all four exact since (002649d0, 001f7c50, 001f6560,
  001e6de0): put the VU op just before the stores in a volatile GCC asm.
- 001e6de0 (2 off then, EXACT since, see the end of this item): one `__asm__ volatile ("sqc2 $vf12, 0(%0)" : : "r"(q));` before the C
  compare turns both constant stores into retail's `mtc1; nop; swc1` (plain `float r[4]`, no
  volatile arrays). Left: the leaf prologue order - with any GCC volatile asm in the first
  block ours schedules `addiu v0, a0, 0x10` above `addiu sp, sp, -0x20`. It was the other way round: the first block was not wholly volatile. Written as `__asm__ volatile` from the first lqc2 on it is exact (hand-match.md note 199).
- SOLVED with that rule: 001f7c50 (exact, 1 compile: `__asm__ volatile ("sqc2 $vf5, 0(%0)" : :
  "r"(r));` split from the CW block, then `FIELD(float, a0, 0x23c) = 25.0f;` -> lui/mtc1/swc1)
  and 001f6560 (exact, first try with the same template; the plain C tail
  `m228 = m224 * m224; m24c = 0.5f; m230 = -1.0f; m234 = 1.0f + m210; m238 = -m214;`
  now gives retail's FPU constants and two separate 0x224 loads).

## Bitmap-gated AABB loop (00202e80, exact)
- `__asm__ volatile ("lqc2 $vf1, 0(%0)" : : "r"(q));` then
  `{ struct V* src = &e->m20; q[1] = *(__int128*)src; }` gives retail's unfolded
  `addiu v1, a3, 0x20; lq 0(v1)` with a folded `sq 0x10(a2)` (a struct copy unfolds both sides).
- Register colouring of the loop temps: function-scope `struct BM* b; int k;` (in that order),
  block-scope `int sh = k & 0x3f; unsigned i = (unsigned)k >> 6; b = a0->m1c;`.
- Family done from the 00202e80 file: 002616b0 (`a2 += a0->m10 * 3;`), 00261780 (same, 0x60-byte
  element: pad `char p30[0x30]`), 00261850 / 00261920 (`((float*)q)[11] = a0->m28;` then
  `a2 += a0->m10 * 3; a0->m2c++; n += a0->m10;` in that order - the volatile m2c store between
  forces the second m10 load). All exact, 1-2 compiles each.

## Flag-gated VU accumulate (001bb1c0, 5 off here; EXACT since)
- Float member into qmtc2: in the exact version a plain `float m28` and `__asm__ volatile ("qmtc2 %0, $vf19" : : "r"(a0->m28));` do it, all other pieces being volatile too. The detour of that day: declare the member `volatile float m28;` and use a NON-volatile
  `static inline void Q19(float f) { __asm__ ("qmtc2 %0, $vf19" : : "r"(f)); }` -> retail's
  `lwc1 f0, 0x28(s0); mfc1 v0, f0; nop; qmtc2 v0, vf19` (the volatile member forces a typed
  float load; the non-volatile asm gives the nop).
- Flag byte reloaded before each test: put each if-body's VU code in a `__asm__ volatile`
  (barrier) and keep the member plain.
- Bases colour by declaration order: `p (a2), g (a0), h (v1)` declared p, g, h.
- SOLVED later (all vector pieces, qmtc2 included, as `__asm__ volatile`; that switches the peephole pass off in their own block only, hand-match.md note 199): the first flag test is `lbu; andi 0xff; andi 1` in retail (Tst(uchar), bool inline,
  `& 0xff`, 8-bit bitfield view all give a plain `andi 1`).
- 001ce6b0 SOLVED (exact): `vcallms 2032` as `__asm__ volatile` after the CW `asm { lqc2..; nop }`
  - the bitfield set to 1 then keeps retail's `addiu v0, zero, 1; andi v1, v0, 1; sll v1, v1, 5`.

## Nearest-point loop with VU distance (203e0270, exact, 3 compiles)
- Asm base locals declared inside the loop body get hoisted to s-registers; use
  `#pragma opt_loop_invariants off` so `addiu v1, sp, K` stays inside the loop.
- `(short)o->v20() - 1` gives the dsll32/dsra32 16-bit sign extension; FLT_MAX float local
  lives in f20. Counter/limit colouring: declare `int n; int i;` (limit first).

## Matrix build via VU microprogram (001ceda0, exact, 2 compiles)
- Template of 00290e70: CW `asm { lqc2 ..; nop }` then `__asm__ volatile ("vcallms N");`,
  then C constant stores (FPU form), `__asm__ volatile ("cfc2.i $t1, $vi0");`, then a volatile
  GCC sqc2 block on a C base, then a plain CW 4x4 multiply.
- Stack placement: the local declared FIRST gets the higher stack offset (`M s; M r;` ->
  s at 0x60, r at 0x20). Asm-base registers: declared later = lower register
  (`M* d; M* m;` -> m a0, d a1; v1 for the next).
- 001ebbd0 exact (2 compiles): projection matrix built in C (int sw constants, no volatile asm before them) + CW 4x4 multiply; two CW blocks (multiply on stack bases, then sqc2 on a copy of a0).
- Bool chain, more misses: bool `Odd`/`Even` inlines with `!Even(x)` (each bool return is
  renormalised with another sltu), `!!(x & 1)` (folded to one sltu), C `!(x & 1) ^ 1` (folded).

## Transform-and-add with dead copies (0028b180, exact, 2 compiles)
- 00290e70 template (CW lqc2 block with the two nops, `__asm__ volatile ("vcallms 720")`,
  volatile `cfc2.i`, volatile GCC sqc2 block), then `t.w = 0.0f` after it stays an FPU store.
- Dead by-value copies (`lq m10; sq 0x30(sp)` twice): `volatile __int128 d1, d2;` locals
  assigned `*(__int128*)&a0->m10`. Stack order follows declaration (first = highest).
- Params in the wrong s-registers: rename the params and copy them into locals
  (`O* a0 = o; V* a1 = v;`) - flips the s0/s1 assignment.
- `+=`-style adds: `d->x = d->x + s->x; d->y += s->y;` give different load orders; pick per
  component from the retail `add.s` operand order.
- 001eac50 exact (2 compiles): matrix->Euler; same volatile vcallms/cfc2/sqc2 template; a CW asm reading a parameter directly (`lqc2 vf1, 0(a1)`) is fine before any call. `if (0.0f != c) {...} else {zeros}` for c.eq/bc1t.

## SOLVED the "base+K folds" family opener 001b99b0 (exact, 3 compiles)
- MMI transpose = GCC asm helper (from 001b4a90) but with a clobber list that steers the
  operands: `: "v0", "v1", "a0", "a1", "a2", "a3", "t0", "t1", "t2", "t4", "t5", "t6", "t7",
  "memory"` (t3 NOT clobbered) -> src lands in $t3, dst in $t8, exactly as retail.
- Bitfield flags at 0x20e: test through a volatile view `((volatile F*)&a0->m20e)->b3` so the
  sets reload the byte; `b3 = 1; b4 = 0;` gives retail's folded `daddiu 8` and unfolded
  `andi v1, zero, 1; sll 4`.
- VU bases: declare `m, v, o` so o=v1, v=a0, m=a1.
- Whole family done from that one file: 001b9ca0 (adds the 4-row D_0037a4e0 block),
  001b9f30 (4-row block only), 001b9890 / 001b9aa0 (add `f_001ce6b0(a0)` after the
  transpose; the src base moves to $a3 and the flag temps shift by one -> drop "v0" and "a3"
  from the clobber list), 001b9e10 (two int128 copies then a 2-vector CW transform).
  All first-compile or second-compile exact. The clobber list is the colouring knob.

## 00313b90 (exact, 10 compiles): VU length test + C loop
- A CW `asm {}` that names a stack struct through a pointer local makes every field address
  of that struct a CSE candidate (`addiu a3, sp, 0x14` hoisted, fields stored via regs).
  A GCC `__asm__ volatile ("...%0...%1" : : "r"(p), "r"(q))` keeps plain sp-offset stores.
- Compare colouring (`mtc1 zero, f0; lwc1 f1; c.eq.s f0, f1`) came out only when the VU
  result is returned from a static inline (`static inline float Len(V* p, V* q) { asm; return
  q->x; }` and `if (Len(&d, &s) == 0.0f) return;`). Inline-owned locals land BELOW caller
  locals on the stack, so pass the result struct from the caller.
- Loop with recomputed `sll i,5` and reloaded base: `opt_strength_reduction off` +
  `opt_loop_invariants off`, one `{ V* e = &a0->m30[i].a; ... }` block per half.

## C++ vector-by-value returns (2038c150, 7 off after ~30 compiles; EXACT since as twin of 2038c290)
- Returned V by hidden pointer with lq/sq temp chains (0x30 -> 0x90 -> 0xb0 -> *a0):
  `struct V { union { float f[4]; __int128 q; }; V() {} V(const V& o) { q = o.q; }
  V& operator=(const V& o) { q = o.q; return *this; } ... };` - the explicit int128 copy ops
  are what give direct `lq/sq off(sp)`; implicit copies of a union/float struct go through
  `addiu base` pointers or word copies.
- `V r; if (!p) r = f_0038cbb0(a1); else r = Mul(f_0038c3e0(a1), V(...)); return r;` with
  `#pragma always_inline on` (otherwise Mul becomes `jal 0x20000000`). Temporaries built by a
  ctor in the argument list land BELOW the matrix temp, matching retail.
- Mul's vector asm must be GCC `__asm__ volatile` (CW asm made every copy pointer-based).
- Base registers in the asm: declare `po, pm, pv` (reverse of use).
- switch case order flips the compare order (`case 2:` first gives retail `li 1` first).
- `float* p; if (!r) p = 0; else p = r->mc; return p;` vs `if (!r) return 0;` changes the
  register of the result.
- Float colouring of the ctor (x f1, y f2, k f0, z f1), open here, SOLVED since: a ctor `V(float x, float y, const float* q)` that loads z in its body, plus `#pragma opt_arithtransformation off` (see 2038c290 below).
- 001ba5c0 (box clamp, ~30 lines off here, EXACT since): `bool c` in C++ gives retail's `daddiu v0, zero, 1`.
  Not reproduced at the time (the exact version writes the three axes out, reads the members in place, `p2->f[0] = -p0->m220.f[0] + r;`, and has every vector piece as `__asm__ volatile`; hand-match.md note 199: such a piece keeps slots empty far from it too): retail leaves bc1f delay slots empty and puts a `nop` before each else label in the
  2nd/3rd component, and colours v/l/-l as f3/f1/f0. Neither a C loop (never unrolled, even
  with opt_unroll_loops on + opt_strength_reduction off), hand-unrolled blocks nor a
  `bool&` inline reproduce it.

## VU state across C branches (001ba790, exact first compile)
- Write EVERY VU fragment as its own GCC `__asm__ volatile` (operands `"r"(ptr)`, member
  arrays passed directly, e.g. `"r"(b->m30)`), qmtc2 of float params as NON-volatile
  `__asm__ ("qmtc2 %0, $vfN" : : "r"(f))`, and put the C control flow between them. The
  volatile asm orders everything and forces the byte flags to be reloaded per test, exactly as
  retail. Float-constant tests (`r < 0.01f`) select between two volatile asm fragments.
- 002a7dc0 (42 off after 16 compiles; EXACT since, hand-match.md note 199): constant vector `{0, -200, 0, 0}` is loaded with
  `lwc1` from 8-byte-spaced .rodata slots (D_0032e010/18/20/28). No literal spelling gives
  that (aggregate init -> one lq from .data; ctor or member stores -> sw zero / lui). Declaring
  the slots `extern const float D_0032e010, ...` and assigning them matches (final: a constructor with `const float&` parameters). SOLVED since: the next point is a dead `int c; Nop(&c);` with an empty inline that takes the address. Retail
  computes `addiu v0, sp, 0x6c` before a virtual call (a struct-return slot in v0?); a
  struct-returning virtual (`struct R4 { char a; }`) gets the 0x70 frame right but passes
  the slot in a0. Also solved since, by the plain ternary `a0->m14 = a0->m11 ? h : -1e7f;`: `if (!m11) m14 = -1e7f` - retail uses `beqz; b` around an
  FPU store (lui/ori/mtc1/swc1); `if (x) ; else`, volatile float, opt_propagation off all
  still give `bnez` and an integer `sw`.
- 001ba0c0 exact first compile with the same fragment method (C branch choosing between two volatile fragments; LCG Rnd() inline copied from f_001ba3e0.cpp; non-volatile qmtc2 for the two floats).
- 001ba8e0 (32 off, 10 compiles; EXACT since): fragment method gets the whole shape. Two loads of float
  members into qmtc2 match when copied to float locals first (`float x = a1->m220; float y =
  a0->m220;` then two qmtc2, `volatile` in the exact version). SOLVED since by `V* a = p1->m230; .. { V* a2 = p1->m230; a2++; asm }`: the `base; base; base+0x10` triple
  (`addiu v0, s3, 0x230; addiu a0, s3, 0x230; addiu v0, v0, 0x10`) - p+1 either folds to
  0x240 or reuses a0 (tried CSE off, CW asm, inline helper, second base argument); and
  the add.s colouring of `a0->m220 + a1->m220` after the call. (now `float r1 = p1->m220; float r = p0->m220 + r1;`).

## 0029b710 (exact, 3 compiles): C loop around one VU length fragment
- Same rule as 00313b90: the CW asm made the stack vector's field addresses into registers;
  a GCC `__asm__ volatile (... : : "r"(&d), "r"(&l))` keeps `swc1 off(sp)`.
- float -> unsigned short via `(unsigned int)f` (the 2^31 split) and back via
  `+= (unsigned int)e->m6` (the bltz/srl/or/add.s unsigned convert).
- Loop increment order follows source order of `prev = e; i++;` vs the for-increment `e++`.
- 001bb040 (~89 off, 4 compiles then; EXACT since): retail interleaves C `lwc1` loads INSIDE a VU
  sequence (vsub; lwc1; vmul ... lwc1; vsqrt) and re-tests byte flags with `lbu; andi 0xff`
  only on the first test of each chain. Neither CW asm blocks (no loads get scheduled into
  them) nor GCC fragments reproduced the interleave at first. SOLVED: cut the run into one `__asm__ volatile` per piece and write the load as a C statement between two pieces (`float w0 = p0->m24;`); the volatile pieces also give the `andi 0xff`.

## 001ce970 (exact, 3 compiles): microprogram calls + C branches
- `vcallms N` must be the LAST line of its `__asm__ volatile` string (`"..
\tnop
\tvcallms 1456"` is fine) or a statement of its own; followed by another line in a
  multi-line GCC asm string it is "illegal operand". `pref 0, 0(%0)` works in GCC asm.
- `cfc2.i $t1, $vi0` + `nop` in one volatile GCC asm is fine.
- `lhu; andi 0xffff; andi 0x1c0` is a plain `unsigned short` member tested with
  `(m & 0x1c0) == 0` (a bitfield gives dsll32/dsrl32 instead).
- Base registers of a two-pointer GCC asm: declare `M* ds = &t; M* sr = &a0->m110;` (the
  later-declared gets the lower register).
- 00217470 (exact, 3 compiles): list search with a box test. `bool self; if (a0 == o) self =
  true; else self = false;` gives retail's `bne; daddiu 1; b; move 0` (a plain `bool self =
  a0 == o` gives xor/sltiu). Float load order is the REVERSE of the source order of
  independent `x = e[i] + w` statements.
- 00215150 (exact, ~10 compiles): VU-register save/restore around a virtual call
  (`sqc2 vf18/vf29` to a stack pair, call, `lqc2` back) as volatile GCC asm with the
  stack array as operand. Virtual with exact signature via
  `VCLASS(VC, void, (int, V*, V*, V*, int, int, int, int, int, int, int))` -> `->v34(...)`;
  the 4 trailing zero args become `sd zero` stack slots. A byte member passed to an `int`
  parameter gives the retail `lbu; andi 0xff` at the call; with an `unsigned char`
  parameter the compiler instead relocated a0 to v0 for the whole function.
- Seven exact twins of 00215150 (same body): 00267040, 002673f0, 00267760, 00267ad0, 00267e40, 002681b0, 00268520.
- 002152e0 (exact, 4 compiles) = 00215150 + a guard on the object pointer, a scale of the 2nd result by a member (`float k = a0->m40; r1.x *= k; ...` loads k once), and a final `a2->w = a0->m3c` inside the guard. Seven exact twins: 002671d0, 00267580, 002678f0, 00267c60, 00267fd0, 00268340, 002686b0.
- 203b1950 (exact, 2 compiles): per-row scale + dot fragment as one volatile GCC asm; float-arg virtual via `VCLASS(VF, void, (float, float*))`; the plain virtual on the same object cast to VObjV (VF would pass a 0.0f in f12).

## 203d4450 (exact, ~16 compiles): stack list + struct-returning virtual + VU distance
- Stack list class FighterList (table 0015e2a8 in docs/classes.txt, `Kq_0015e2a8` in the sources) with a default ctor `{ m310 = 0; full = 0;
  reset(); }`, then `list.m310 = x;` (retail stores 0 first, the value after).
- A virtual returning V by value: `VCLASS(VR, V, (V*, int))` -> hidden return slot in a0,
  `this` in a1. Feed the call result straight into a `static inline float Dist(const V& a,
  const V& b)` so the temporary is the call's own slot (no lq/sq copy); the inline's own
  result vector lands lowest on the stack, as in retail.
- `slt $at` + branch for `i >= n` came only from comparing against the inline call itself:
  `if (list.Count() <= i) i = 0;` (with `n` in a local it is `slt $v0`).
- 001baeb0: same class as 001bb040 (C loads scheduled inside a VU run), skipped here, EXACT since in the same way.
- 203c97f0: unfolded `bnez $zero` constant branch (class of 203c6da0), skipped here, EXACT since: `#pragma opt_foldconstants off` and the vector block as `__asm__ volatile`.

## 0029f0d0 (exact, ~12 compiles): quaternion->matrix microprogram, angle between axes
- `Rot()` inline: volatile `lqc2 vf5` + `nop`, separate `vcallms 1824`, separate `cfc2.i`,
  then the transform with the SAME pointer passed twice (`"r"(v), "r"(v)`) gives retail's two
  `addiu v1/v0, sp, K`.
- Dead 16-byte copies of a vector (`lq; sq 0x10(sp)` x2) that the compiler forwards around:
  named locals `V b; V a;` (declared after the live vectors, assigned `a = u; b = u;`) with
  V = `union { float f[4]; __int128 q; }` + explicit `q = o.q` copy ctor/operator=. Plain
  float structs copy through pointers or by words instead.

## 203b7170 (70 off here; EXACT since): list filter functor with VU length-squared
- Template = sibling filters (src/ovl_381180_b/f_203b7060.cpp): functor by value, inlined
  `operator()` in the compaction loop. This draft needed `opt_strength_reduction off` (retail indexes with sll); the exact version has only `opt_rotateloops on`.
- With loop invariants ON every stack field address of the address-taken vectors (`sw zero,($t1)`)
  is hoisted to a register; `#pragma opt_loop_invariants off` puts them back sp-relative (108->70),
  but retail still hoists the two asm base addresses (`addiu t0,sp,0x60; addiu a3,sp,0x20` before
  the loop) and has two dead 16-byte copies of the difference vector (sq 0x30 / sq 0x40) while
  the asm reads the original. Not reproduced: best in build (deleted at end). SOLVED since: `opt_rotateloops on`, the difference through one more by-value wrapper (`V t(Sub1(a, b)); return t;`) and `At(0)` with an index parameter (hand-match.md note 199).

## 001ba230 (exact, 1st compile): matrix transform + two length-squared + inline LCG Rnd
- Leaf with 5th arg in t0. GCC volatile matrix-transform block, then the union-V
  (`union { float f[4]; __int128 q; }` + int128 copy ops) copy `V u = t; u.f[1] = 0;` gives
  retail `lq; sq; swc1 zero`. `LenSq(const V&)` inline with two pointer locals = retail
  `addiu a2/a1, sp, K` pair. Rnd() inline copied from f_001ba0c0.cpp.

## 001e6a30 (exact, 6 compiles): LOD pick, two vcallms microprograms
- Blocks: volatile `lqc2 vf5..vf8 + nop nop`, `vcallms 496` alone, `lqc2 vf5 + nop nop`,
  `vcallms 432` alone, `cfc2.i $t1,$vi0` alone, `sqc2 vf6` to `float v[4]` aligned local.
- Register fit: reuse the first loop counter for the next loop; for the last a0/a2/a3 swap,
  a block-scoped element pointer `{ P* p = a0->m284[j]; p->m6c &= ~8; }`.

## 002a5660 (exact, 2 compiles): 2D segment intersection, three GCC volatile blocks
- Batched float loads (`lwc1 x4` then `swc1 x4`): pass the four values to an inline
  `Set4(float* d, float x, float y, float z, float w)`; plain element stores interleave lw/sw.
- The asm pointer locals get registers in reverse declaration order (later = lower $v).

## 001baa60 (exact, ~11 compiles): capsule test - C floats and a call between VU runs
- Floats fed to qmtc2 AFTER a volatile VU block: load them into locals in a new block placed
  after that asm (`{ float r1 = a1->m220; float r0 = a0->m220; __asm__("qmtc2..."(r1)); ...}`);
  locals declared before the block get their lwc1 hoisted above it.
- Retail run "all addresses + both float loads first, then lqc2 / mfc1+qmtc2 / lqc2 / mfc1+qmtc2":
  the lqc2 pairs in CW `asm { lqc2 vf4, 0(p) ... }` (not barriers), the floats copied to locals
  first (`float fb = tb; float fa = ta;`, reverse order) and fed with non-volatile GCC qmtc2.
  Pointer locals: later declared = lower register. Two separate `p = a1->m230; q = a1->m230; q++;`
  gives retail's `addiu v0,s3,0x230; addiu v1,s3,0x230; addiu v0,v0,0x10`.
- CW asm local names must not be register names: a local called `s0`/`s1` means $s0/$s1.
- Call-argument order (a1 computed before a0): put the second argument in a block-local pointer
  `{ V* b = a1->m230; d = f(seg, b, &tb, &ta); }`.

## 001f8140 (exact, 4 compiles): 001b9890 family member with normalise + two transforms
- Template f_001b9890.cpp (Tr helper with the FULL clobber list incl. "v0","a3"), the flag test
  guards only the transpose (`if (!b3) { set; Tr(); }`), then int128 copy of m150 to a stack
  `__int128 m[4]`, three GCC volatile VU blocks. Declare `__int128 t;` before `m[4]` so m gets
  the lower slot.

## 0020ad80 (exact, 2 compiles): vcallms 2032 scale check + bbox centre/extent in C
- Same volatile `lqc2 x3 + nop` / `vcallms 2032` / `cfc2.i` / `sqc2 vf6` template.
- Range test on the result: copy the three components to float locals first
  (`float x = s[0]; float y = s[1]; float z = s[2];`), then one `||` chain; reading s[i] in the
  condition reloads per test.
- Stack order: the union V used later is declared before `float s[4]` so it gets the higher slot.
- 002bedc0: mostly FPU ballistics with PS2 mula.s/msub.s words (.word in look), f20-f23 colouring; skipped here, EXACT since: plain C, `abs.s` and the length as volatile asm (hand-match.md note 215).
- 001e9ef0: quaternion slerp; FPU dot product uses PS2 mula.s/madda.s/madd.s (.word in look); skipped here, EXACT since: plain `x*x + y*y + z*z + w*w` gives those words (hand-match.md note 199).

## 001b75b0 (6 off here; EXACT since): pair-collision dispatcher (two 001b68a0-style vf6/vf8 save blocks)
- Everything matches with the 001b68a0 template (per-case `__int128 save[4]` scope, CW sqc2/lqc2, in the exact version `__asm__ volatile`,
  around f_001ce6b0) except argument scheduling of the two plain calls: retail computes the
  second object's args first (`a2,a3,a0,a1` for f_001b6fa0, `a1,a0` for f_001b7520).
  Not fixed by prototypes, variadic decls, block-local args, inline wrappers or precomputed
  sub-object pointers. SOLVED since: `#pragma opt_propagation off` AND named locals in retail's order (`V* q = &b->m10; V* p = &a->m10; return f(p, a, q, b);`); either alone does nothing (hand-match.md note 199).

## 00385cb0 (2 off here; EXACT since: write the test with `>`, `if (k > 0x78)`): call-result compare uses `slti $at` in retail, `slti $v1` in ours
- Everything else exact (V union + Len inline, `lim = -d; lim += K;` single float, else-branch
  bodies ordered as retail places them, the 0xc4 index idiom from f_003823a0.cpp).
- `if (!(n < 0x79))` with n = call result still live in v0: retail `slti $at,v0,0x79; bnez $at`;
  ours `slti v1`. Tried: assignment-in-condition, inline wrapper for the call, inline compare,
  `== 0`, goto, opt_propagation/lifetimes off. (203d4450 got `$at` only by comparing directly
  against an inline call result that was not otherwise kept.)

## 001bd1c0 (exact, 7 compiles): four list loops, VU distance in the inner loop
- `#pragma opt_rotateloops on`; `static inline float Dist(float* a, float* b)` with a local
  `float d[4]` and one GCC volatile block -> the `addiu a0, sp, 0x50` is hoisted out of all
  loops as in retail.
- Register fit came only from loop variables: one counter per loop as retail's registers show
  (shared `i` for the two loops that call functions, separate `j`, `q`), declare `k` before `i`,
  cache the inner count `int c = e->m14; int m;` inside the outer body, and a named element
  pointer `E* p = &a0->m24[q];` for the last loop (index scaled before the base load).
- 203c7c80 / 203c8460: same `bnez $zero` class; also tried late-folding zero spellings (`(int)a1*0`, `a1-a1`, `m18 & 0x100`) - all folded. Skipped here, both EXACT since with `#pragma opt_foldconstants off`.

## 001f38b0 (~60 off here; EXACT since): frustum cull loop with vcallms 3416 / viaddi / cfc2.i into C
- CW `asm { viaddi vi1, vi1, 9 }` alone in an `if` arm lands in the branch delay slot exactly as
  retail (`b L; viaddi`): CW asm instructions ARE used as delay-slot fillers.
- This draft needed `#pragma opt_common_subs off`; with all vector pieces as volatile GCC asm it is not needed (retail reloads e->m84 after the CW lqc2 block).
- SOLVED since by a tied operand, `int k = tbl[j]; __asm__ volatile ("cfc2.i %0, $vi2" : "=r"(k) : "0"(k));`: retail `lw v0, 0x4154(j*4+a0); cfc2.i v0, vi2; bnez v0` - a C load into the same
  register the CW asm then overwrites. `k = tbl[j]; asm { cfc2.i k, vi2 }` drops the load
  (asm write kills it); `asm { cfc2.i v0, vi2 }` + testing a loaded k puts k in v1 (the compiler
  knows physical v0 is written). Also the top `x = a0->m4080` load order and a `beqz s4; nop`.

## 00284a40 (exact, 3 compiles): per-slot vcallms 720 inverse + transform + quaternion calls
- 0028b180 template for the `lqc2 x4; nop; nop` / `vcallms 720` / `cfc2.i` / `sqc2 x4` blocks,
  then the 4x4 transform with three pointer operands from locals declared `pm, ps, pd` (retail
  a0, v1, v0 - later declared = lower register; same pointer may appear twice).
- `int a0` (not char*) keeps `(a1 << 2) + a0` as `addu v0, v0, a0`; one `return 0` at the end
  (`if (base) { loop }`); an element pointer `E* e = &base[i]` for the copies (base+off order).
- 00218240: software-pipelined loop around vcallms 944 with pinteh and many fixed temporaries; skipped here (class of 001ec7a0). Both EXACT since: small volatile GCC asm inlines, abs.s and pinteh as non-volatile ones (hand-match.md note 215).

## 002bea50 (exact, 1st compile): physics sub-step with VU length gate
- union V + `V operator*=(float)` returning BY VALUE (gives retail's dead `lq; sq 0x10(sp)`
  copy), `Len(const V*)` inline with a local `float d[4]` (its `addiu v1, sp, 0` hoists out of
  the loop), plain `x = x + a` component adds and if/else-if clamps.
- 00386930: `bnez $zero` class again; skipped here, EXACT since with `#pragma opt_foldconstants off`.
- 001f7ef0 (exact, 2 compiles): 001f8140 + a second transform pair (m240->m250) and m260 = 0.5f*m250 per component via direct member/FIELD access (a float* alias pointer puts the bases in registers).

## 00269f60 (59 off here; EXACT since): colour pack loops (vftoi0 / qmfc2 / ppach / ppacb, pextlb / pextlh)
- CW asm accepts the MMI pack ops and a C local as the output (`ppacb x, zero, t0`) with
  physical t0 as scratch; also `sw x, 0(d)` inside the block keeps the address computation in
  front of the VU ops (a C store `*d = x` lets the scheduler sink it below the asm).
- This CW-asm draft needed `opt_strength_reduction off`, `opt_loop_invariants off` (the exact version, all volatile GCC asm, needs no optimiser pragma; retail reloads the loop
  bound each pass) and `opt_common_subs off` (retail reloads the index byte after lqc2).
- SOLVED since (pextlb, ppach, ppacb each its own `__asm__ volatile`, result through `{ int r; int* p; p = d + i; r = Pack(); *p = r; }`, hand-match.md note 215): which register the compiler picks for the pack output (retail t0 in some loops) and
  the reload/sink of the index byte between the lqc2 pair and the vmula run.

## 20398340 (exact, 5 compiles): nearest-of-20 with VU distance + shell sort
- Dist inline pointer locals `pa, pd, pb` (retail a0, v1, v0), `if (!x) p.q = 0; else p.q = ...`
  for the `bnez; b; sq zero` shape, `for (gap = 10; gap > 0; gap >>= 1)` (retail enters at the
  test with gap = 10; `while ((gap >>= 1) > 0)` adds a nop and shifts first).

## 00208f40 (exact, 6 compiles): skinning matrix loop, vcallms 2200 software-pipelined in C
- Whole VU part as CW `asm {}` blocks (they interleave with C loads: `lw v1, 0x40(s4)` between
  the two lqc2 groups came from splitting the block at a C assignment `pr = a0->m40;`).
  `pref 0, 0(pr)`, `cfc2.i zero, vi0`, `cfc2.i t1, vi0`, `nop`, `vcallms 2200` all accepted in CW asm.
- Callee-saved colouring: a separate counter for the call-free loop (temp a0) so the later loop
  reuses s0; `char* out; int n; B** bones;` declaration order gave s3/s2/s1.
- Load order at the top: a local `q = a0->m10;` assigned right after `n = a0->m34->m4;`.
- 203cba20: AI routine, ~10 virtual calls + div/mult by 10, VU part is the plain distance; skipped here as C-heavy; EXACT since (hand-match.md note 199).

## 001e48d0 (exact, ~19 compiles): light/cone test loop, VU math + sqc2 to stack + FPU compares
- VU runs as GCC `__asm__ volatile` (barriers), each `sqc2` to a stack V array its own statement,
  then plain C float compares on the stack copy. goto-structured list walks with an inline
  `IsEnd(h, n)` that sets a bool (gives the `daddiu v1, zero, 1 / move v1, zero / bnez v1` shape).
- Vcall through `struct E : E_vt` (VCLASS); slot 0x58 = v20.
- `(t >> 8)` needs `unsigned int t = e->m6e;` (unsigned short promotes to int and gives sra).
- Operand order of `x |= bit` / `x &= ~bit` with bit in an s-register: plain field gives
  `or v1, v1, s3`; retail `or v1, s3, v1` came from making the field `volatile unsigned int`.
  The and with retail `lw a0; not v1; and v1, v1, a0` came from
  `{ unsigned int f = e->m590; e->m590 = ~bit & f; }` on the volatile field.
  Two zero compares sharing one `mtc1 zero` need nothing special (CSE on).

## 203b4140 (exact, 2 compiles): particle step + vcallms 720 + matrix*vector (vf11-vf15 template)
- Same GCC-asm template as 00284a40 (lqc2 x4 + 2 nops / vcallms 720 / cfc2.i t1 / sqc2 x4, then
  the 23-op transform). Pointer registers follow "later declared = lower register"; a pointer
  set after an intervening C store (`pd = &t;` after `m30.w = 1.0f`) moves one register lower.
- `if (0 < n) { for (i = 0; i < n; i++) ... }` gives retail `slt at, zero, a2; beqz at`.
- Skipped here, both EXACT since: 001e8980 (the cross product as mula.s/msub .words is plain C, `a->y * b->z - a->z * b->y`) and 00273960 (bnez $zero class: `opt_foldconstants off`, plus `opt_common_subs off`, hand-match.md note 225).

## 001ceaf0 (exact, 2 compiles): node world-matrix update (vcallms 1832 / 2792 / 2096)
- Template from 001ce6b0 + 001ceda0: one CW `asm {}` per lqc2 with its own block-local pointer
  (gives the `addiu a0, s0, off; lqc2` pairs), vcallms as GCC `__asm__ volatile`, CW asm for the
  rest including `pref 0, 0(p)`, `cfc2.i t1, vi0`, `sqc2 vf0, 48(o)`.
- 1-bit field clears as inline setters `void S3(int x) { b3 = x; }` called with 0 give retail's
  `andi a0, zero, 1; sll` dead masking.
- 001e9b60 (~160 off after 8 compiles; EXACT since): VU acos approximation on a static coefficient table
  (D_0037ee10, x stored to its .w). Retail starts `addiu sp,-0x10; move a0, zero; lui; mfc1 a0, f12;
  nop` and every return path has unfilled delay slots plus a spare nop: looks like asm-function
  layout. It is C: `#pragma peephole off`, `opt_common_subs off`, `opt_propagation off`, and `int hx; __asm__ volatile ("move %0, $0" : "=r"(hx));` then `__asm__ volatile ("mfc1 %0, $f12
\tnop" : "=r"(hx) : "0"(hx));`. Tried before: pointer pun, union, GCC asm mfc1 (=r, tied "0", volatile), CW asm mfc1 - none give
  the `move a0, zero` + `nop` head; the GCC `"+r"` constraint was rejected ("illegal operand") for this mfc1; elsewhere it works (`movn`, `movz`, `pinteh` in 23 files).

## 001f7650 (exact, 6 compiles): VU plane distance + three inlined LCG Rnd()
- Rnd inline from 001ba0c0 (union on the stack; each inline gets its own slot 0x1c/0x18/0x14).
- The VU pieces between the Rnd calls must be GCC `__asm__ volatile` (barriers): with CW asm the
  compiler CSEs the D_0037ede0 reload across the three Rnd bodies.
- Mixed spelling for the head: GCC volatile `lqc2 x3 + vsub` (keeps `addiu sp` first), then C
  (`d = s; a0->m290 = 0;`), then a CW `asm {}` for the rest so the `addiu v0, sp; sq zero`
  interleave into the VU run exactly as retail.
- Split `vsubw` and `sqc2 0(s)` into two GCC asms and put the three `r *= k` muls between them;
  write the muls in index order r0, r1, r2 (retail shows r1 first: reverse-order rule).
- Early return as plain `return expr;` (goto to a shared return broke the layout).

## 001f78f0 (exact, 3 compiles): sibling of 001f7ef0 (Tr transpose + normalise + 5 transforms)
- Derived by text edit from src/ovl_1a2380/f_001f7ef0.cpp. The translation column is read through
  three row pointers `float* r0 = (float*)&m90[0]; ... p[0] = r0[3];` and a vector pointer
  `float* pp = p;` declared before them (gives retail a3 / a2 / a1 / a0).
- Tail: `lqc2 vf1` GCC asm, C `0.5f * x` stores, VU normalise asm with vrsqrt, a C mul
  (`m22c = m2a0 * m2a0`), then `vwaitq; vmulq; sqc2` asm - C between GCC asms lands exactly.

## 001f7270 (exact, 4 compiles): same family (Tr + normalise copy + vcall loop)
- Bitfields: direct `b3 = 1` gives `daddiu a1, zero, 8`; setter `S3(1)` gives
  `addiu v0, zero, 1; andi v0, v0, 1; sll`; setter `S4(0)` gives `andi v0, zero, 1`.
  Second test reuses the loaded byte (no volatile here).
- Call-argument order: retail computes the 3rd arg first; a loop-local `__int128* q = a1->m90;`
  declared before the call gives it.

## 001f83f0 (exact, 1 compile): same family, derived from 001f7270 by text edit
- Loop body `K* k = a0->m4[i]; k->v31(p, m); if (!k->m210) Add(&a0->m10, (V3*)k->v32(0, 0));
  else a0->m20 = 1;` with the Add inline from 0028b180 (`d->x = d->x + s->x; d->y += s->y; ...`).
  `*(__int128*)&a0->m10 = D_0037edf0;` gives the `lq -0x1210(at)` copy.
- 001ef230 (~55 off after 4 compiles; EXACT since): grid-cell lookup after the Tr/f_001ce6b0 head. Head
  matches with a branch-local `O* q = a0->m3c;` and the second Tr variant (clobbers without
  v0/a3: `"v1", "a0", "a1", "a2", "t0", ...`; the exact version names only t0-t2, t4-t7 and memory). SOLVED since (each field once into a local in the order nx, nz, k, x0, z0; then `nx += 2;` before the index expression, hand-match.md note 215): retail loads `a0->m30` five times (no CSE)
  into v0/a1/a0/v1 for the grid fields and keeps the cell ints in FPRs until late; locals for the
  fields gave the wrong load order here. 0026cdb0 is a twin and EXACT too.
- 0028ae60 (21 off after 7 compiles; EXACT since): length (vsqrt) + 00284a40 transform + Add + quaternion
  update. Matched so far: function-scope `V q; V t; V lt;` (first declared = highest slot), a
  local `C* c = a0->m5c; M* pm = &c->m90;` before `ps, pd` (gives retail a0/v1/v0), setter
  `S7(0.01f < len)` for the bool bitfield. SOLVED since (all vector pieces as volatile GCC asm give the two nops; only x through a named left operand, `float ax = d.x; d.x = ax + s.x;`, hand-match.md note 199): the Add x-component register order
  (retail `lwc1 f1, d.x; lwc1 f0, s.x; add.s f0, f1, f0`; `=`, `+=` and swapped operands all give
  f0/f1 the other way) and two extra retail nops (after the v12 vcall, and at the join before
  the final `sq zero` stores) - an inline Dirty(), do/while(0) and goto-done did not add them.


# Batch 33 additions

- fp_contract: `#pragma fp_contract off` (per file) stops mul+add fusion into madd/.word fused ops: retail `mul.s x3; add.s; add.s` for `t = z*z' + (x*x' + y*y')` (001dd0e0, exact). Not the only way: 203ddad0 is exact without it, reusing the difference variable (`d = p.x - q.x; { float dz = p.z - q.z; d = d*d + dz*dz; }`), like 203cb960 (hand-match.md note 199).
- Inline constructor with float arguments evaluates all loads first (reverse order); retail's load/store/load/store interleave = plain member stores `a.x = t->m9c; a.y = ...;` (001b4550). Dead copy pair `lq 0x50; sq 0x30; sq 0x40` = `b -= a;` with `operator-=` returning `V r(*this); return r;` by value and `V operator=` by value.
- qmtc2 of an address-taken stack float (out-param of a call): non-volatile `__asm__ ("qmtc2 %0, $vf6" : : "r"(ta))` on the stack variable itself gives `lwc1; mfc1; nop; qmtc2`; the unused float copies `float fb = tb; float fa = ta;` must STAY declared (they force float-typed lwc1 loads that the asm operand then shares); with them deleted, or with the copies as the operands, it is `lw` (001bad10, exact). Possibly the fix for 001bac10. (001bac10 is exact with one such copy, `float t0 = t;`, as the operand of a volatile qmtc2.)
- Empty branch skeleton left from a discarded inline result (`lw 8(g); bnez; b X; lbu 0x1c; beqz X; b X; nop`): `if (Data(g)) { }` keeps the inline's tests with no code; a bare `Data(g);` statement is deleted entirely (0020af40, exact).
- MMI transpose kept in PHYSICAL registers across C code (lq t8/t3/t2/t0 ... pcpyud, then C, then qmtc2 t8, vf12 ...) works with plain CW `asm {}` blocks; the C in between (stack copies, cfc2/sqc2) schedules as in retail. A C load retail does before `cfc2.i`: read it into a float local before splitting `asm { cfc2.i t1, vi0 }` / `ps = sc;` / `asm { sqc2 vf6, 0(ps) }` (0020af40).
- Int copy of 3 words with all loads first (`lw a3; lw a2; lw a1; sw; sw; sw`): int locals x,y,z declared BEFORE the asm pointer locals (they then take higher registers).
- Unfilled `bc1t; nop` before an early-out block that starts with an address computation (`addiu v0, sp, K; lqc2 ...` restore): write that block's VU code as GCC `__asm__ volatile` with the stack array as "r" operand; with a CW `asm {}` the filler moves the addiu into the bc1t delay slot (001f6420, exact).
- Float constant placement after a VU result (002b2140, exact): a `z = 0.0f` assigned right after a volatile GCC asm made the scheduler hoist the other float constants (0.19f, 1.0f) above the loads; assigning it immediately before its first use (`z = 0.0f; asm { max.s c, c, z }`) keeps retail's late `mtc1; nop; sub.s`. The literal constant 0 is CSE'd into the later `a1->f[0] = z` stores.
- Stack result address computed before the VU run (`addiu v1, sp, 0x10` ahead of `lqc2`): pass the pointer local as an unused "r" operand of the GCC volatile block and do the `sqc2` in a CW `asm { sqc2 vf24, 0(p) }` right after.
- Chain of float multiplies `t = a*b; t = K1*t; t = K2*t; r = 1 - t` with each result in a new FPR (f3, f2, f1): separate locals `float a, b, c;` declared in that order and `c = 1.0f - c;`.
- One dead copy (`lq p; sq 0x40`) after an in-place subtract = `operator-=` returning `*this` BY VALUE (no named copy); the `V r(*this); return r;` form adds a second slot (20389430, exact). Two member loads both done before the two null tests = locals `x = a2->ma4; c0 = a2->m70; if (x && c0)`.
- Resumable iterator (state in a member, `switch (it->state)` jumping into nested `for` loops, Duff style) matches as written: `case 1:` placed inside the inner loop body after the `return;`, `case 2:` inside the outer loop, the "finished" call as `goto end;` with `end: f(it);` falling into `case 3: return;` (001b64f0, exact). All loop variables are members (re-read on every use).
- A struct-returning VU inline used twice (`V t = Add(...); V* pa = &it->a; *pa = t;` in its own block each time) gives retail's slot order and the `addiu a0, a0, 0x10; sq 0(a0)` unfolded member store (pointer local assigned after the volatile GCC asm).
- V difference passed to a VU Len: retail chain `sq r(0x60); lq; sq 0x80; sq 0xa0; sq 0x90` = `V operator-(..) const { V r(*this); r.x -= ..; return r; }` plus `V d; d = p - c;` with `V operator=(const V&)` returning V BY VALUE (dead copy 0x90). (002d1270, exact.)
- A pointer argument that is later reassigned from the call's result (`unsigned* t = (unsigned*)a2->mc; t = f(..., (int)t, ...)`) gives the `lw s0, 0xc(a2); move a3, s0` reuse of one saved register. `n = *t; t++; hi = n >> 16; n &= 0xffff;` gives the in-place s-reg reuse. `f = Len(&d); f /= (float)n;` keeps the result in f12.
- VC100 vtable naming: vN is at offset 8 + 4*N (decimal N): offset 0x60 -> v22.
- 64-bit packed record read with `ld; dsll 0x18; dsrl32 0x10; dsll32 0; dsra32 0` and narrow lbu/lhu for byte-aligned parts = struct of `unsigned long x : N` bitfields (16,8,16,8,14,1,1); CW narrows aligned fields to lbu/lhu itself. (002c9830, exact.)
- Param register swap (a1 wanted in s0, a5 in s1): rename the param and add a local copy `K* a1 = k;` declared after the other locals.
- Float compare register order (LenSq in f1, bound in f0): declare `float l; float m;` in that order in a block, `m = ..; m *= m; l = LenSq(&p); if (l <= m) return 1;` (declaring m first or using `return a <= b` did not work).
- `if (o) Pos(o, &p); else return 0;` (inline Pos) gives retail's join-branch layout vs `if (!o) return 0;`.
- Quaternion product in plain FPU with PS2 fused ops (mula/madd/adda/msub/suba .words) is plain C: x = (r.y*q.z + (r.w*q.x + q.w*r.x)) - r.z*q.y; w = ((r.w*q.w - r.x*q.x) - r.y*q.y) - r.z*q.z. Operand order inside each product = fs*ft. Result temp then `lq; sq sp; sq dst; sq sp` = inline returning V by value + V::operator= returning V by value. (00291600, exact.)
- In the same file a plain `t = src` must use `t.q = src.q` to avoid the by-value operator= dead copy.
- Empty-ctor array loop (`addiu a0,a0,0x10; nop x4; bne`) = a struct member array `V ax[3]` where V has a user `V() {}`; a lone V member before it gets no loop. Declare the struct after the preceding call so the loop lands after it. Extra 16 bytes of frame between objects = a trailing member (`float r[4]`) in the struct. (001f3ab0, exact.)
- Copies through materialised pointer registers (`addiu a3, sp, 0xa0; ...; lq v0, 0(a3)`) = pointer locals `V* r0 = (V*)&m.r[0]; ...` passed to an inline member taking `const V*` and copying `ax[0].q = x->q`. Reference params or `*(V*)&...` with user operator= fold back to sp-relative.
- GCC asm operand order decides which of v0/a0 gets which address: list operands in the order the retail asm first uses them.
- Matrix returned by value then `lq x4 -> sq a; sq dead` = `M a; a = f(&q);` with M having user copy ctor and `M operator=(const M&)` returning M by value; the call's hidden temp and the dead copy are allocated BELOW all declared locals. (0029c6e0, exact.)
- A 16-byte stack copy just below the temporaries before a call (`lq p; sq 0x70; a2 = sp+0x70`) = a by-value class parameter with a user converting/copy ctor (`struct VV { __int128 q; VV(const V& v) { q = v.q; } }; void f(A*, M*, VV, float)`), not a declared local (declared locals always sit above the temps).
- Quaternion VU block whose output pointer is re-materialised mid-block (`addiu v0, sp, X` after the 3rd instruction) = two GCC volatile asms: `lqc2 a; lqc2 b; vmaxw` with (a, b) and the rest + `sqc2 0(%0)` with (d).
- `lw base; sll; lq; addu; sq` element copy = `V* d = &t->m20[i]; d->q = e->m30.q;` (e a local for t->m24[i]).
- Jump-table switch: read the table with `python -c "import sys,struct; sys.path.insert(0,'tools/py'); import rs; print([hex(x) for x in struct.unpack('<10I', rs.read(TABLE, 40))])"`; entries equal to the join address are absent cases. Null-guarded member returning `&m208->md0` (with a nested refresh call) used directly as an asm base gives retail's `move v0, zero; b` + `addiu v0, v0, 0xd0` shape. (00270bd0, exact on first compile but for an lbu/lhu union.)
- A V written by a call and read once at the LOWEST stack slot (below all locals) = the result in a local of a small inline: `static inline float Turn(V* q) { V back; f_001ea360(&back, q); return back.f[1]; }`, used as an argument. (203b2aa0, exact.)
- A second call result tested without being saved in an s-register = a fresh block-local (`W* w2 = ...`), not reuse of the earlier saved variable.
- Transform asm with pd re-materialised after a store (`p.w = 1.0f`): declare `V* pd;` and assign it after the store; `cfc2.i` before the sqc2 pointer addiu = two separate GCC volatile asms.
- Matrix translation column read as `addiu v0, c, 0x90; lwc1 0xc(v0); addiu v1, c, 0xa0; ...` with c kept in a0/a3 and v0 reused for rows 0 and 2 = a member accessor returning a reference: `V& Row(int i) { return m90[i]; }` and `o.x = c->Row(0).w; o.y = c->Row(1).w; o.z = c->Row(2).w;`. Pointer locals (`V* r0 = &c->m90[0]`) put c in v0 instead. (2038e2c0, exact.)
- `sv = a0->m40.w; a0->m40.w = 1.0f (or 0.0f); Xform(&p, &a0->m40, rows); a0->m40.w = sv;` is the point/direction transform idiom (w of the source vector temporarily forced).
- `lw v0, a; beqz v0; lw v1, b (delay)` = both pointers loaded into locals before the `if (p && q)` test; local declaration order picks v0/v1 (`P* q; P* p;` gave p=v0, q=v1). (0028a8b0, exact.)
- With the Row() accessor, declare the matrix-owner pointer `C* c;` BEFORE the asm pointer locals (pm, ps, pd) and assign it after, to land it in a3 and pm/ps/pd in a2/a1/a0.
- fabs written as a macro over an inline VU LenSq expression re-runs the inline in both arms (retail shows 3 copies of the length pair). `((x) >= 0.0f) ? (x) : -(x)` gives `c.olt; bc1t neg-arm` with the plain arm falling through; `(x) < 0 ? -(x) : (x)` inverts the layout. (0029bd20, exact.)
- Read a global float (D_0037f330) directly in the expression rather than into a local `k`; the local moves its lwc1 into a different FPU register.
- 001eb280 (matrix inverse: VU scale + LU pivot loops, ~149 off after 14 compiles; EXACT since: the head is NOT one block but C stores between single `__asm__ volatile` pieces, the matrix is a class whose `operator[]` returns `float*`, indexed `m[i][j]`, and no optimiser pragma is needed, hand-match.md note 215). What the abandoned draft taught: it took the head for ONE CW `asm {}` block that also holds the C-looking stores. CW asm accepts local variables as memory operands (`sw zero, p`, `sw v1, p+4`, `sq v1, a+16`) and `la v1, s` (gives `addiu v1, sp, 0`); `li` assembles as `addi`, so write `addiu v1, zero, 1`. CW asm folds `addiu v1, m, 16; lq v1, 0(v1)` into `lq v1, 0x10(a0)` and keeps the addiu dead, so retail's unfolded pair cannot be written this way. The loops need `opt_strength_reduction off` + `opt_unroll_loops off`. Open: retail recomputes `&a[k]` (sll/addu sp/addiu 0x40) in the inner loop, while ours hoists `sp+0x40+c*4` as an invariant. With opt_loop_invariants off, the float constants (1.0 and -1.0) are no longer hoisted, and retail does hoist them. opt_arithtransformation off and opt_propagation off do not help.
- 001c4610 (sprite GIF packet + per-vertex VU projection, 38 off after 13 compiles; never exact, proven equal in `equivalent/`):
  - Writing the VU part as CW `asm {}` blocks with block-local pointers (`V* pv = &pts[i]; asm { lqc2 vf5, 0(pv) ... vdiv }`, then `{ V* pu = &uv[i]; float* ps = s; asm { lqc2 vf6, 0(pu); vwaitq; ...; sqc2 vf5, 0(ps); nop; vcallms 2392 } }`) lets the loop-invariant globals hoist above the loop. GCC volatile asm blocks the hoist.
  - The globals must also be read into locals before the loop (`kx = D_0037ed20; ...`), as must the struct ints compared in the loop (`zmin = a0->m238`, early).
  - Register order: declare zmin, zmax, ..., dis, fl, i (later = lower register).
  - `if (r[0] < 0 || r[0] > 0xffff)` gives retail's inline `lui at, 1; slt at` (`>= 0x10000` hoisted the constant into a register).
  - An if / else-if chain gives the two separate `ori fl, 1` arms.
  - SOLVED since (union-returning inline for the bits and `Two(int a, int b)` = `((long)a & 0xffffffffL)` or'ed with `((long)b << 32)`, hand-match.md note 215): retail re-sign-extends the float-bit ints before packing (`lw; dsll32; dsra32; and mask` / `lw; dsll32; dsra32; dsll32`). Ours drops the extension. Tried: union, `*(int*)&f`, `(long)(int)*(unsigned*)&f`, and an inline Pack(int,int) or Pack(long,long) with an `(int)` cast.
  - Still open, two `nop`s in the end (hand-match.md note 370, 374): the head keeps `x = &g->m3c60` in a register (`addiu a0, v1, 0x3c60`) and has 2 dead `lh`. CW folds the member offset even with opt_propagation off, a `(char*)` cast, volatile fields, or opt_dead_assignments off.
- 0020e430 (exact, 12 compiles): MulM, Tr, translation Row() reads, M returned by value, and Xf on a 0x30000000 uncached alias of `a0+0x220`.
  - GCC asm operand ORDER picks the registers: first operand gets the highest of the free temps (a0 > v1 > v0; t0 > a3 > a2). Order the operands to match retail, e.g. MulM `(a, b, d)` and Xf `(m, v, d)`.
  - By-value M return with `a1` set up BEFORE the hidden `a0`: pass the source through a block-local pointer, `{ M* src = &a0->m90; m = f(src); }`.
  - `lbu; andi 0xff; beqz` on a flag byte = a `bool` field read as `(int)r->m2c7 ? 0 : 0x20`. Plain bool or uchar gives no andi; `& 0xff` gives two.
  - `bnez` to the 2-arm with the store in each arm = `if (x == 0) f = 1; else f = 2;`. `!x ? 1 : 2` gives sltu/xori in C++.
  - A byte-packed record at 0x790 read with `lbu; dsll32 0x19; dsrl32 0x1f` = an `unsigned long` bitfield struct covering the 8 bytes (24, 8, 8, 8, 8, 6, 1, 1). Byte fields narrow to lbu/sb. Set and clear through an inline setter `S6(int x)`: 1 gives `daddiu 0x40` and 0 gives the `andi zero, 1; sll 6` shape.
  - Head order: declare `X* x; G* g; unsigned short fl; R* r;` and assign `g` (the `| 0x30000000` alias) first, then `x = a0->m78c; fl = x->m54; r = 0;`. This gives `lw a0, 0x78c(a0)` and the `move s0, zero` in the delay slot.
  - Global 16-byte constants read as `lui; addiu; lq 0(v0)` = pointer locals `V* ga = &D_x; V* gb = &D_y;` at the top of the block.
  - `r = a0->m780 = f(...)` gives `move s0, v0; ...; sw v0`.
- 001f6d50 (exact, 6 compiles): camera matrix update (Xf4, Xf3 three-row, M by value, MulM, Tr x2, list walk). Template for the 0x9c/0xac/0xbc + m260..m340 camera family.
  - `M inv = f(c);` copy-initialisation in an inner block = RVO straight into the local; no lq/sq chain. An assignment `inv = f(c)` adds the temp and the copy chain.
  - Declare the MulM destination `M m;` AFTER `inv` in the same block. GCC operand order `(d, a, b)` then gives the retail registers. Changing the operand order can also move the stack slots of the locals.
  - Matrix rows read through `struct Mx { V r[4]; V& Row(int i) { return r[i]; } }` give `addiu a2, s0, 0x10; addiu a1, s0, 0x20; lwc1 4(a2)`. The same form on a member (`a0->m300.Row(1)`) gives `addiu a0, s4, 0x310`.
  - IsEnd list walk: `void* end; E* e; L* o;` declared in that order, with `e = o->m5ac; end = o->m5a4; for (; !IsEnd(end, e); e = e->m8)`.
- 0022f350 (16 off after ~28 compiles; EXACT since): render-target setup (uncached G alias, MulM, GS register packing, sync).
  - Fixed:
    - KEEPING a member-struct base in a register (`addiu a1, a0, 0x3c60` in a delay slot, then `lh 0xe(a1)`): assign `x = &d->m3c60;` AFTER a store and read it through an inline taking the pointer, `static inline short Hh(X* x) { return x->me; }` (plain `x->me` folds back to `0x3c6e(d)`).
    - Declare `X* x;` before `I* d;` for retail's a1/a0.
    - `g->m60 = m` as 4 single-register lq/sq pairs: an M with a user `void operator=` (4 statements).
    - The 4-quad copy walked by incremented pointers (`lq 0(a0); addiu v1, s1, 0xa0; addiu v1, 0x10; sq 0xa0(s1); addiu a0, 0x10 ...`): `__int128* sr = a0->m90.r;` assigned BEFORE the guarding `if` (lands in the beqz delay slot), then `*d++ = *sr++;` x3 and `*d = *sr;`.
    - Load order `lw 0x34(s0)` before `lw 0x77c(s4)`: write `s->m34 != a0->m77c`.
    - A beqz delay slot holding `addiu s0, a1, 0x7e0`: compute `tb = &c->m7e0;` before the `if (!(a1 < c->m7e0.n)) return;`.
    - Args with a1 before a0: block-local source pointer.
  - SOLVED since (hand-match.md note 199: `if (..) { ..; r = s; } else { r = s; .. }` with r used afterwards keeps the branch; the product through `static inline float Hf(float a) { return 0.5f * a; }`): retail keeps an unthreaded `bnez -> b join` at the end of the then-arm of an if/else-if whose two arms both end in `if (!a0->m704) { a0->m63 = 0; return; }` (CW threads ours; a goto form is worse); 2 FPU register swaps in `t.f[1] *= (2047.5f - 0.5f*(float)me) + k`.
- 001f6640 EXACT (12 compiles, src/ovl_1a2380/f_001f6640.cpp). This is the 001f6420 family plus a full VU-register save object.
  - The `sw D_00151190, 0x250(sp)` + sqc2 vf1..vf31 / lqc2 vf1..vf31 pair is a stack class `struct VS { __int128 r[31]; void* vt; }` whose ctor stores `vt = &D_00151190;` (extern char) and then saves; the vptr lands after the data at +0x1f0. In the DTOR write `__int128* s; vt = &D_00151190; s = r;` (that order) to get retail's `sw` before `addiu v0, sp, 0x60`.
  - Params named a3 are the PHYSICAL register in CW asm: rename to p3 so the asm reads s0 (docs/vu.md Binding rule, easy to forget).
  - A `float v.w = 1.0f` via `mtc1; nop; swc1`: put the sqc2 that fills v in a `__asm__ volatile` right before the store (vu.md KEY rule confirmed again).
  - `x < -l || !(x <= l)` with retail's x=f0, neg=f1, l=f2: locals `float l; float n; float x;` in that order, `n = -l;`, and opt_propagation off; the second test in its own block with fresh locals.
  - A pointer local that carries into a later call without being recomputed (`addiu a1, sp, 0x50` before the asm, then `jal` with no a1 set): keep the asm pointer `q` and the call `f(h, q, ...)` in one block.
  - `void* h = a0->m228; if (h) f(h, ...)` for `lw a0; beqz a0`.
- 001b6990 (recursive node hit test; EXACT since). One 2-instruction diff remained here; the other differences were the resulting shift.
  - Retail keeps `addiu v0, zero, 1; andi v0, v0, 1; sll a2, v0, 4` for the bitfield `b4 = 1`. Ours folds it to `daddiu 0x10`. Tried without effect: plain assignment; Set4(int) / Set4(bool) / Set43(int, int) inlines; a volatile check read; opt_propagation off. SOLVED since: the first vector piece of the function (the save of vf1..vf9) as `__asm__ volatile` instead of CW `asm {}`; that stops the folding in what follows (hand-match.md note 199).
  - The b6 setter right after it does NOT fold (same shape as 001ce6b0 Set(1)); 001b9890 retail does fold.
  - Solved parts:
    - `if (r[0] <= 0)`-style restore + `return 0` blocks are NOT tail-merged as long as each differs.
    - A list-end bool `daddiu v0, 1 / move v0, zero; beqz v0`: `bool r; if (c->ma & 0x20) r = true; else r = false; return r;` (a direct `!= 0` lets CW merge the restore tails and loses 6 instructions).
    - The vf1..vf9 save area at 0x90 with a 0x150 frame needs `__int128 save[12]` (3 unused quads).
    - The MMI transpose with src in t3 / dst in v0: operands ("r"(src), "r"(dst)) with clobbers t0-t2, t4-t7 only.
    - `max.s` chain `mtc1 zero, f1; lwc1 f1` = `float x = 0.0f; x = t[0]; h = t[1]; asm { max.s x, x, h } ...`.
- 0020c770 EXACT (2 compiles): sibling of 0022f350 (uncached `G` alias at +0x220 | 0x30000000; the `Y* s` m634 computation).
  - Reuses M with a user `operator=` for 4-quad copies, the Tr MMI inline with ("r"(src), "r"(dst)) and t0-t7 clobbers, and pointer locals for VU operands declared in order (member B, member A, out q).
  - `float w = col.f[3]; float lim = K; if (!(w <= lim)) col.f[3] = lim;` puts w in f1 and lim in f0.
  - `float one = 1.0f; if (one == x && ...)` gives the `c.eq f1, f0` chain.
  - The 0022f350 struct layout knowledge transfers directly to the 0x220 G-alias family.
- 00204030 (particle bitmask-iterator update, 464 insts): 15 off here; EXACT since, see the next item.
  - Byte-identical twins: 002481b0 0024b490 0024e770 00257fb0 0025b290 0025e4a0. If it ever goes exact, copy it 6 times.
  - Related variants: 0020f600, 002619f0/00261f40.
  - What got it from 735 to 15:
    - All VU parts as `__asm__ volatile` (lqc2 pair, `pref 0, 0(%0)`, vadda/vmaddx, the sqc2 pair). These stop CW hoisting the `a0->m14` reloads out of the loop, while the stride / constant hoists that retail does keep working.
    - `#pragma opt_strength_reduction off` keeps `words[w]` as an index.
    - Leaf temp colouring follows declaration order: `int n; int i; int end; unsigned long* words; unsigned long mask; int w; unsigned long cur;` -> t9 t8 t7 t6 t5 t4 t3. Section B `int cnt; int lim; int mode; int age;` -> t2 t1 t0 v1.
    - Read `lim` before `mode` (two separate `a0->ma0` loads).
    - The derived->base cast with a null check (`beqz p; addiu p, 0x30`): `Q* q = (D*)(base + i*48)` with `struct D : H(0x30 bytes), Q`.
    - A switch whose compares run 2,1,0 is written `case 0, case 1, case 2`.
    - Bit clear `p[i>>6] &= ~(1UL << (i & 63))` through an inline taking `unsigned int i`, with `k = (i >> 6) * 8` computed before the mask.
  - Open:
    - (a) (solved in the next item: qmtc2 volatile) Retail leaves the `bne t9, v1` (n == 1) delay slot empty (nop) where ours fills it with the preheader's `sll v1, t9, 1`. This shifts everything by 2.
    - (b) (solved in the next item: `unsigned int k = i >> 6;` first) In the kill path the `base + k` sum lands in k's register in retail, in base's in ours.
- SOLVED: the particle bitmask-iterator family. 8 exact:
  - 00204030, plus its six stride/offset variants 002481b0 0024b490 0024e770 00257fb0 0025b290 0025e4a0 (same source with `i * STRIDE` and `struct H { char p0[OFF]; }` changed: 96/0x30, 96/0x60, 144/0x60, 240/0xf0, 288/0xf0, 320/0x140);
  - 0020f600.
  - The keys beyond the 15-off draft notes:
    - `qmtc2` must be `__asm__ volatile` too. As a barrier it stops the scheduler, which (1) leaves retail's unfilled `bne` delay slot and (2) drops the mfc1->qmtc2 hazard nop here (not everywhere: 001ba4c0, 001bac10 and 001bb1c0 keep it with the volatile form).
    - Bit clear: `unsigned int k = i >> 6; unsigned long m = ~((unsigned long)1 << (i & 0x3f)); b->m8[k] &= m;`.
    - mult `i*(n-1)` with retail's rs=i and the product in the n-1 register: `int k = n - 1; k = i * k;` with `#pragma opt_arithtransformation off`.
  - The file template is src/ovl_1a2380/f_0020f600.cpp / f_00204030.cpp. 002619f0 and 00261f40 use the same iterator and are EXACT too (hand-match.md note 225).

# Batch 34 additions

## By-value vector/matrix classes (2038c290, 001b8660, 002184c0, 00218bb0: exact)

- 2038c290: `#pragma always_inline on`; union V {float f[4]; __int128 q;} with q-copy ctor and operator=.
  A ctor `V(float x, float y, const float* q)` that loads z in its body gives retail's load/store
  interleave. GCC volatile asm base locals declared po, pm, pv (reverse of use).
  `#pragma opt_arithtransformation off` keeps the mul operand order.
- Dead copy `X -> stack` straight after `obj->field = X`: operator= returns the class BY VALUE
  (`V operator=(const V& o) { q = o.q; return *this; }`), same for a 4-row matrix.
- Reload after each such copy (`lq; sq; lq; sq`): opt_dead_assignments off keeps the stores,
  or GCC volatile asm for the first block of the inline (001b8660: GCC volatile block 1 + CW block 2).
- Component subtraction loading all of b, copying a, then loading all of a: NON-member
  `operator-(const V& b, const V& o)`; the member form reloads through `this` (001b8660: 19 off -> 0).
- `short` member used as an index: plain `s->m18 - 1` gives the dsll32/dsra32 pair once with the
  volatile asm + opt_common_subs off; an inline returning short doubles it.
- An empty 4-iteration loop of nops = default ctors of `V r[4]` (V has a user ctor). No loop in
  retail: declare the rows `__int128 r[4]` and reach floats with `float* Row(int i)` (002184c0).
- `addiu a1, s2, 0x50; swc1 0xc(a1)` per row = `m.Row(i)[3] = 0.0f`.
- Frame bigger than ours with otherwise equal code: the top slot is a larger return type
  (f_001eb640 returns M, not V: 0x30 of slack). Unused locals reserve nothing.

## Software-pipelined VU microcode loop (00218920, 15 off here; EXACT since: all vector pieces volatile GCC asm, `opt_dead_assignments off`, `opt_propagation off`, hand-match.md note 215)

- Loop laid out `b check; body...; beq exit; check: <kick>; b body` = `while (<kick statements>, Kick(..), 1) { body; if (i == n) break; }`
  (the comma expression in the condition holds the asm inline; also gives the 8-aligned nop).
- `(x > last) ? -1.0f : 1.0f` gives `c.ole x,last; bc1t` to the 1.0 arm. `__s_abs(x)` is abs.s.
- Constants kept in FPRs over loop and tail are named float locals (declared acc, x, lim, sc, last: first = highest).
- Whole t-register set shifted, hoisted invariants in t7-t9 instead of v1/a0/a1: that is the K=25
  deferral of docs/sregs.md. ONE missing temp in the loop caused it (retail's separate `lbu; andi 0xff`);
  `asm { andi key, r, 0xff }` (CW asm, not folded) restored it: 70 -> 28 off in one step. The exact version needs no such line: a volatile vector piece in the same block keeps the `andi` by itself.
- Order of the copy matters for temps: `prev = key;` BEFORE `r = ix[i*2+1];` moved the index temp a3 -> t1.
- Retail keeps a dead `lui 0x3e80; mtc1 f0` (0.25f). In the exact version it is plain C: the first value of the float that later holds the difference (`dq = 0.25f;`), kept by `#pragma opt_dead_assignments off`. Without that pragma any dead C float or CW asm on a variable is deleted;
  only `asm { mtc1 k, f0 }` (physical register) survives.

## 00388cc0 (EXACT): position/offset vector + object lookups

- `lwc1 f0; swc1 f0; lwc1 f0; swc1 f0` with f0 reused each time = plain member assignments
  `pos.f[0] = h->m[0][3];` ...; a 4-float constructor loads all three first (51 -> 21 -> 6 off).
- `vmul/vadda/vmadda` transform in place: input order is ("r"(pm), "r"(pd)), matrix pointer declared first.
- Two locals swapped in s1/s2 but assigned in the right order: declare the other one first without initialiser.

## 203a7670 / 203a9750 (EXACT): by-value V, flattened (x,z) points, distance difference

- `addiu a,sp,N; lwc1 (a); lwc1 (a)...` (stack vector read through a register, every float loaded twice,
  unfused mul/add): GCC `__asm__ volatile` in the function plus a LOCAL pointer in the inline
  (`const float* p = v->f; p[0]*p[0]+...`). A reference/pointer PARAMETER is propagated away, a local is not.
  One pointer per element (`const float* px = &o->f[0]; const float* pz = &o->f[2];`) when retail has
  `addiu t2,sp,0x110; addiu t1,sp,0x118`.
- `addiu v0,sp,T; lq v0,0(v0); sq v0,D(sp)` = `V p; p = f(...);` with operator= reading through a local
  `const __int128* s = &o.q`. `lq v0,T(sp)` direct = copy constructor.
- `bnez a1; addiu a2,sp,P` (address before the null-default select): `V* pp = &p;` statement before the call.
- Address registers of A,B,C,D: declare `V* pB = &B;` right AFTER the following object's predecessor, i.e.
  interleaved with the constructors (25 -> 2 off).
- Exactly one dead `addiu v0,sp,T` per temporary: pass the temporary as `Len(&(const V&)Sub(a, b))` with
  `Len(const V*)`. By value or by const& gives 2 or 0.
- Slot missing at the top of the frame: the out-parameter is a bigger struct ({V pos, n;}).

## 203a67f0 / 203a88d0 (EXACT): rotate a constant by a Y matrix, scale, add, by-value V

- STACK SLOT ORDER is set by inline depth: caller locals, caller temporaries, depth-1 inline locals, depth-2
  inline locals, ... each level in evaluation order. To move a callee's result lower without moving its by-value
  argument, split it: `V Scale(V v, const float& s) { return ScaleP(&v, s); }` (argument stays a caller temp,
  `r` of ScaleP goes one level down). `return Impl(..)` adds no copy.
- Matrix by value: `M m(Identity())` in RotY, `const M& rot = RotY(a0)`; copy ctor = `for (i) r[i] = o.r[i]`.
- 4 rodata floats loaded and stored one at a time into a temporary: ctor with `const float&` parameters.
- `lwc1 f0; mfc1 t4,f0`: wrapper takes `const float& s`; innermost inline does `float k = s;` and CW asm `mfc1 t4, k`.
- Address registers vs address order are independent: DECLARE pointers so that the first has the highest register,
  ASSIGN them in emission order (`V* po; V* pv; pv = v; po = &r;`).

## 203a6f50 / 203a9030 (EXACT)

- Named result that keeps ONE dead `addiu v0,sp,N`: `V t(Mul(..)); Nop(&t);` with an empty
  `static inline void Nop(const V* v) { const V* p = v; }` (a stripped debug call in the original).
- Temporary passed to a virtual call with NO dead address: `static inline void Set(VObjV* o, const V& v)
  { o->v109(&v); }  Set(o, Mul(..));`. `o->v109(&Mul(..))` leaves two.
- Temp slot order: a Dist(a,b) inline that contains the Sub temporary puts it below the caller's temporaries.
- `li a0,1; beq v1,1; beq v1,2; move a0,zero`: `bool b = true; int k = x->m8; if (k != 1 && k != 2) b = false;`

## 203a6b70 / 203a8c50 (EXACT)

- One base register for a vector (`addiu t2,sp,N; lwc1 (t2); lwc1 8(t2); ... lwc1 4(t2)`): `V* pp = &p;` in the caller
  and a ctor `V(const V* o, float z)` reading o->f[0], o->f[2]; also read later fields through pp.
- Stray `addiu v0,sp,<member>` before the lq of a copy: Nop(&sp.mc) between `V t(Mul(..))` and its use.

## 203aa500 (EXACT)

- Boolean tail `li a0,1 (delay of bc1f); move a0,zero; andi s0,a0,0xff`: return the comparison itself,
  `return -Dot(pm, pn) >= 0.7f;`. `!(x < k)` gives xori, an `int b = 1; if (..) b = 0;` gives a different argument
  order in the following destructor call.
- RAII handle: `struct H { int m[2]; H(){ctor(this);} ~H(){dtor(this,-1);} };` gives the per-return dtor calls.
- `lui v0; addiu v0; jalr v0` with a known address: call through a local function pointer variable.
- Vector array: `struct AB { V r[2]; AB() {} } ab;` gives the empty +0x10 constructor loop, `V ab[2]` does not.
- `V Flat(const V* v) { V r(*v); r.f[2] = K; return r; }` leaves both dead addresses (r and the temp).

## 203a2d60 (EXACT)

- Frame 0x10 bigger than ours with nothing in the extra top slot: an unused first local whose address is taken:
  `V u; V v; V* pu = &u;` (emits no code, keeps the slot).
- Clamp to unit length: `if (LenXYZ(a1) > 1.0f) v = Norm(&SetW(*a1, K1)); else v = SetW(*a1, K2);` with
  `SetW(V v, const float& w) { const V* p = &v; V r(*p); r.f[3] = w; return r; }`.
- Virtual returning a byte (`andi v1,v0,0xff`): VCLASS(K, unsigned char, ()).

## 203b7740 (EXACT; same class as 203b7b40)

- `(f & m) ? b : (b & ~n)` over a byte: take the byte by `const unsigned char&` to avoid a leading `andi`.
- `d.f[1] = d.f[3] = 0.0f;` shares one `mtc1 zero`; two statements make two.
- `lui v0; addiu v0; lw 0x14(v0); lw 0x18(v0)` on a global: `Cam* cam = &D_x;` first.
- `lw; sltu at,zero,v0; beqz at` = bounds-checked At(0): `i < (unsigned)count ? m[i] : 0`.
- Dot through plain references (`a.f[i]`, no local pointer) keeps sp offsets and x,x,y,y load order.

## 002a7790 (EXACT): push-out accumulator over 0xc4 slots

- Returned struct written field by field through a0 and `move v0,s5` at every exit: write it as an explicit first
  parameter `Res* f(Res* res, ...)`; a C++ by-value return builds a local and copies.
- `lw v0,m(v1)` scheduled before index arithmetic but coloured first: NO local for it
  (`if (m5c == 0) p->q = 0; else p->q = m5c->m20.q;`, the CSE temp is numbered last). A `T* t = m5c` local swaps v0/v1.
- Range check with a dead result keeps its branches when assigned to a local (`E* self = w->At(t0);`).
  `if ((i < 0xc4) == 0) return 0;` gives sltiu/bnez.
- `acc = Add(&acc, pd)` inside `static inline void AddTo(V& a, const V* b)` puts the operator temp one level lower.

## 2038c3e0 (EXACT): quaternion -> matrix by three nested rotations, M returned by value

- Rows computed LAST argument first while their temporaries are numbered first argument first: pass the nested
  products to a plain inline FUNCTION (`MkR(row0, row1, row2, pos)` returning M(...)). A constructor evaluates its
  arguments left to right, an inline function right to left.
- Hidden-pointer callee into a named slot: declare it `void f(V* out, X*)`; same code, free choice of slot order.
- Result slots of the inner products below all outer ones: route the inner call through one more inline level
  than the outer one (In2 -> In3 -> QMul2 -> QMul vs Out1 -> QMulT); one level less is not enough.
- By-value operand with one dead address: `Out1(V a, const V& b) { Nop(&a); return QMulT(&a, &b); }`.

## 203cdaf0 (EXACT in 4 compiles with the rules above; note score.py's `differing 0`-style count can hide a wrong branch target, always finish with match.py): segment against triangle iterator

- Stray `sb zero,0x27c(sp)`: `char tag[1];` declared first, `tag[0] = 0;` at that point.
- `madda/adda` fused dot products and `c.ole`: Dot(const V* a, const V& b) read directly, results in named floats.
- `dsll32 24; dsrl32 31` = a 1-bit field at bit 7 of a byte; `>> 7` gives sra.
- Vectors inside a class with a constructor add an empty +0x10 loop: store them as `__int128 v[2]`.
- Two-element copy loop with dst in a1 and i in a2: inline `Copy2(V* d, const V* s) { int i; ... }`.

## 203cd580 (EXACT, 9 compiles)

- Comparison stored as a byte and tested (`bc1t; li v0,1; move v0,zero; andi v0,0xff; beqz`): bool inline returning
  `x * y <= 0.0f`, result kept in `unsigned char bt = Between(..); if (bt) ...`.
- Object with a destructor ending before the return expression: put it in its own `{ }` block, then `return !hit;`.
- Switch whose value is never used keeps its three empty branches: `int k = Kind(a0);` with an inline switch.

## 203abed0 (EXACT, 406 ins): same quaternion -> matrix as 2038c3e0, but into a local M, then two calls

- Stack slots were made to agree by declaring every V local up front in slot order (`V a, q, pos, t1, t2, nn, dd;`)
  and calling V-returning callees through a hidden out pointer (`void f(V* out, ...)`, `f(&t1, ..); cur = t1;`).
  `x = Inline()` always adds one more temp; use `...To(V* o, ...)` inlines ending in `*o = r`.
- Array constructor loop that runs late but sits in a high slot: M is a POD (`__int128 r[4]`), and the inline Fill does
  `V* p = (V*)m; do { p++; } while (p != (V*)(m + 1));` then stores through pointer locals s, t, u, w. Writing
  `*s = a` BEFORE t, u, w are declared freed the pointer's register (t4 -> t1).
- `xor; sltiu 1; beqz`: equality returned by an inline and kept in a plain int: `int e = Same(a, b); if (e)`.
- Position of `mov.s f12/f13` among the argument moves gives the true parameter order of the callee:
  f_003ab650(ret, V*, V*, V*, V*, float, u8*), f_003aaaf0(ret, V*, float, Ob*, float, V*, V*, V*, Ob*, u8*).

## 002ce100 (EXACT, 4 rounds): read a target position from a byte stream

- Plain switches, `char*& s` stream cursor in an inline Key(); Rot(q, v) and Xf(o, m, v) from 0029f0d0 / 0028xxxx.
- Matrix address in v1 and vector address in v0 for an in-place transform: name both at the call, matrix FIRST:
  `const M* m = &n->m90; V* p = &d; Xf(p, m, p);`. The reversed declaration order swaps the two registers.

## 0021be00 (frame and all loops right here; EXACT since, hand-match.md note 225): key-frame sampler

- Keys/S as in 001b8660 / 001b92f0. In the exact version V is simply returned by value, one `return Dec(..);` per path, and the compiler makes the home by itself. This draft: the out pointer lives in memory, `V* volatile out`, also for the inline LastK
  (second copy at 0x7c), each followed by a dead `lw v1,(&out)`.
- `t < key[m1c].t` loops: `TB(S* s, int i) { int o = i * 8; K* e = (K*)((int)s->m4 + o); return (float)e->t; }`,
  common subexpressions ON, member re-read in source (no local index).
- Left here, gone since with return by value, `short` read through `Tm(K* k)` and locals `y`, `w` before `u = y / w;`: `addiu a0,&out; lw a1,out; sq; lw v1,(a0)` (we fold the address), one sign extension too many in LastK,
  and `div f0; .. mov.s f12,f0` (ours divides straight into f12).

## Older open notes (all solved since but 002a17a0)

- 002619f0 / 00261f40 (36 off each then; EXACT since: there is no colouring trick, the two pointers are the 4th and 3rd argument of the virtual call `D_0037efd0->v00(m60, v10, v20, v50, dt)` whose prototype was too short, hand-match.md note 225): retail keeps the m50 pointer in t0 and the copy source in a3. Same shape in
  00262490, 00262b10, 00251a50, 002154c0, 00254bf0, 002631a0, 002639b0 (not attempted for that reason; all EXACT since, hand-match.md note 207 and 225).
- 002a17a0 (26 off, later 18; never exact, proven equal in `equivalent/`): only FPR colouring; retail diff in f0, constants f1/f2; ours diff f2, constants f0/f1.
- 001e8c00 and 001e8d30 are EXACT since with `#pragma peephole off` and `!(!Odd(D))` (hand-match.md note 194). Before that, 2 off: `Flip(Flip((D & 1) != 0))` with `static inline unsigned char Flip(unsigned char b) { return b ^ 1; }`
  gives the bool chain; the same spelling takes the existing 001e8d30 draft from 8 to 2 off.
- `p == 0 ? D : p` gives `bnez p; lui at; b; lw p,D; nop`.
- `bnez $zero` (203c7240, 203c8db0, 203c9c90, 203ca680, 2038bc70) is SOLVED: `#pragma opt_foldconstants off` and a plain inline `Find(0)`; all five are exact (hand-match.md note 199).
