# Hand-matching one function

The brief for matching a single function by hand (a person or an agent). Goal: C/C++ source
that the compiler turns into bytes identical to retail. Only an exact match counts, but a
close result with a clear account of what blocks it is still useful.

## Read first

- `README.md`: the compiler ("The compiler is patched", "Optimiser settings differ by source
  file"), the tools, the findings and the open families.
- `include/auto.h`: the macros sources use (`FIELD(type, ptr, off)`, `SFIELD`, `BITF`, `VObjV`,
  `FMax`/`FMin`).
- Hand-matched examples: `src/elf/f_001af330.cpp` (inline accessor classes, a stack lock class
  named after its vtable, volatile busy-waits), `src/elf/f_00137930.cpp` (volatile busy byte,
  copy and xor loops), `src/ovl_1a2380/f_00200750.cpp` (packet building, declaration-order
  tuning), `src/elf/f_00124630.cpp` (start-up routine, a VU0 asm block, a call through a cast).

## Tools (from the repo root)

- `python tools/py/look.py 0xADDR`: retail disassembly, calls named `f_<addr>`, data `D_<addr>`.
  The first line names the module; an exact file goes in `src/<module>/f_<addr>.c(pp)`.
  It misdecodes `lqc2`/`sqc2` as `bbit032`/`bbit132`.
- `python tools/py/match.py FILE`: compiles and compares to retail: "N/M exact" or a positional
  side-by-side diff (ours | retail).
- `python tools/py/score.py FILE ADDRHEX`: instruction counts and an alignment-aware count of
  differing instructions. Use it as the score; the positional diff misleads once lengths differ.
- `python tools/py/look.py calls 0xADDR`: callers (argument count and types).
- `python build/_best.py ADDRHEX`: the automatic drafter's closest reading, where it has one.
- m2c is at `tools/m2c` (structure only).

## Source rules

Function names `f_<8 hex>`, globals `D_<8 hex>`; declare externs and callee prototypes yourself
(in a `.c` file `int f_xxxxxxxx();` is enough). Start with `#include "auto.h"` and
`#pragma tailcall off`. Use `.cpp` only for C++ features. One function per file; work on
scratch copies under `build/_hand/` and put the file in `src/` only once it is exact.

## What decides the output

- Declaration order of locals decides registers even when the statements are unchanged: the
  first-declared long-lived local gets the highest register of its run, optimiser temporaries
  the lowest. A loop counter declared after the other loop locals, two declarations swapped, or
  a local declared inside a loop body rather than at the top of the block each move whole
  register chains. Among stack locals the first-declared gets the highest address.
- Repetition is usually one inline function or macro: get one instance exact.
- Several plain `return` statements in place give branches into the epilogue; an inline
  function's returns meet at a join.
- A compare through `$at` usually means the compared value came from an inlined accessor.
- Typed struct members behave differently from `FIELD()` casts (address hoisting, operand order
  in `a0->e[i].val`). Volatile members are re-read. A busy-wait is `while (p->flag) { }` on a
  volatile member.
- `bool` locals set to true compile to `daddiu`.
- Swapping two independent statements can change one register.
- Loops are normally not rotated; if retail has a guard plus a foot test, add
  `#pragma opt_rotateloops on`. A `for` with a constant trip count is unrolled x8; a `do-while`
  is not.
- Pointer steps: `p[0].x = ..; p[1].y = ..; p += 2;` gives retail's separate `addiu` steps.
  The compiler folds `p++` steps in pairs and `p += N` steps fully (only into uses without
  an offset), as retail does: a pointer stepped in pairs in retail was written `++`, often in
  a plain `for` loop the compiler unrolled x8; a fully folded one was written `+=`.
- A value stored in an int local first, rather than written inline in a 64-bit OR chain, flips
  the final `or` operand order.
- A call through a register (`lui/addiu/jalr $v0`) is a cast at the call:
  `((void (*)(char))f_xxxxxxxx)(1)`.
- In an `asm { }` block write `daddu v0, x, zero`, not `move`; a C local can be a register
  operand there and is then pinned.
- If a whole class of difference resists source changes, try one optimiser pragma around the
  function (`#pragma opt_common_subs off` ... `#pragma opt_common_subs reset`; also
  `opt_loop_invariants`, `opt_dead_assignments`, `opt_arithtransformation`, `opt_propagation`,
  `opt_dead_code`): some retail files were built that way.

- A locked accessor (`int n = obj.total();` with a stack lock inside) must be a statement of
  its own: inside a `||`/`&&` chain or as an argument, the lock's destructor is called out of
  line. `opt_common_subs off` makes stack locks addressed off `$sp` instead of saved registers.
- `x += y` puts x first in the `addu`; `a - -b` forces `addu a, b`. `(char*)(w + (int)a0) + 0x40`
  gives `addu w, a0`; `&a0->buf[w]` gives the other order.
- `!(x > 1)` compiles to `slti $at`; `x < 2` uses a free register. `sltu; xori` is `!f()` returned
  from a bool inline. `andi 0xff` on a 0-or-1 value is an int narrowed at the test
  (`if ((unsigned char)b)`).
- A value left in `$v0` across a loop comes from an inline member that contains the loop and
  returns the value.
- A local assigned before a stack object's constructor (`int r = 0; Lock l(...)`) is set in the
  constructor call's delay slot.
- The stream object, its `Mutex`, the stack locks `Kl_0014e8a0` and `Kl_0014e928` and their
  accessors are in `src/ovl_1a2380/f_001af9e0.cpp` and its neighbours: copy them.
- (Solved by 160: the status read as `__asm__ volatile`, `int s = 0`, mutex result in a bool local) Functions that inline the interrupt lock (`mfc0` asm block) keep an empty if/else after
  each mutex call in retail (`bgez $v0, L; nop; b L; nop`) and a dead `move reg, $zero`; no
  spelling with the plain `asm` block, pragma or single optimiser pass had reproduced it (exact now: `src/ovl_1a2380/f_001b11c0.cpp`; old draft `build/_hand/f_001b11c0_best.cpp`).

- Unrolled loops (a counter stepped by 8, a `count - 8` limit, eight bodies, then a remainder
  loop) are plain `for (i = 0; i < n; i++)` loops: never write the unrolling out. A
  variable-count one needs `#pragma opt_rotateloops on` and the count read once into a local
  (`int n = a0->m1c;`); with the member in the condition the loop is not unrolled. Paired
  pointer steps are `*p++`; fully folded ones are indexed `a[i]`. Examples:
  `src/ovl_1a2380/f_001f0230.c`, `f_0020dd60.c`, `f_001d0c10.cpp` (a container-clear template
  with nine siblings; an inline bitfield setter gives `andi $v1, $zero, 1; sll`).
- An `lq/sq` copy from `0($sp)` reloaded before each store is `*p++ = *(__int128*)&local;`.
- An inline accessor `if (i > 100 || count < i) return 0; return &e[i];` gives
  `sltiu $at; beqz` with the zero return in the middle.

- A second loop in the same function needs its own counter (and often its own count local).
  A parameter used as the count unrolls without a local copy. `opt_propagation off` and
  `opt_common_subs off` each stop the unrolling.
- Pool families: `src/ovl_1a2380/f_002b69e0.cpp` (allocate + flag loop + bitset reset; eight
  siblings) pairs with the `f_001d0c10.cpp` clear family.
- `(int*)((int)base + idx * 64)` gives `addu base, idx`; `&base[idx]` gives the other order.
  `h->m8 = (char*)h + (int)h->m8` (pointer member) gives `addu h, m8`.
- `if ((len = f(x)) > 16) len = 16;` compares on `$v0` with the move in the delay slot.
- `sltu $at, $zero, n; beqz $at` ahead of a pointer load is an inline accessor written
  `for (unsigned i = 0; i < count; i++) return &data[i]; return 0;`.
- A count re-read with no call in between is a `volatile` member. An address returned from an
  inline (`static inline Mutex* Get() { return &D.mutex; }`) is not folded into `$at` loads.
- `beqz obj; move a1, obj; addiu a1, a1, 0x14` is a second-base upcast (`struct T : A, B`).
- Typed virtual slots (`VC100(void, (int, unsigned char))`) redo `andi 0xff` at each call;
  the variadic `VObjV` slots compute it once.
- `build/_best.py` can run for minutes or fail: wrap it in `timeout 100`.

## Finishing a drafter near miss

`build/_rpdump/<addr>.txt` holds the drafter's closest text and the remaining difference. It
lacks extern types and typed-callee declarations: rebuild them (a wrong extern type shows as
`lb` where retail has `lw`/`lhu`/`lwc1`). Fixes that recur:

1. Float parameters sit among the ints in declaration order: the place of `mov.s $f12` among
   the `$aN` loads gives the float's position; an `$f12` set with no float argument in the
   draft is a dropped argument.
2. A swapped `addu idx, base` (or `lw base` / `sll idx` order, or swapped `bne` operands after
   it) is a typed array member `a0->e[i].m` on a real struct pointer, `unsigned` index when
   the guard is `sltu`.
3. `addiu r, zero, 1` where retail has `daddiu` is one `bool` variable in a `.cpp`; a final
   `andi v0, s0, 0xff` vs `move` means the return type is `bool` too.
4. `slti $v0` where retail has `slti $at`: write `if (x > K-1)` instead of `if (!(x < K))`;
   in C++ `(x < K) != 0` becomes `!(x > K-1)`. `slt $at, x, $zero` is `0 > x`.
5. Counter set before the loop guard: `i = 0; if (0 < n) { p = ..; do {`.
6. `bnez +2; b epilogue` where retail has `beqz sN, epilogue` and `$v0` is never set: the
   function is `void`.
7. A dead-looking `addiu $t9, obj, K` before `jal f_001425c0` is a pointer-to-member call:
   `(obj->*obj->pm[0])()` with `//@ __ptmf_scall at 001425c0` (see
   `src/ovl_381180_b/f_203a84e0.cpp`).
8. If/else-if with gotos and an inverted last test is a `switch` (cases compare in reverse
   source order). `v = 1` in each branch is not merged. An `lq` temp is `__int128`.

9. A stray `nop` after an override, with later targets 4 bytes late, is the wrong if shape:
   `v = t + 0xc; if (t == 0) v = 0;` -> `if (t == 0) v = 0; else v = t + 0xc;`. The nop is
   8-byte alignment of a skip label; if/else joins are not aligned.
10. `mul.s`/`add.s` operands swapped with a constant: `t = (float)x; t *= K;`, `m += K;`.
11. `daddiu r, zero, K` with K other than 1, or in a `.c` file: the variable is
    `unsigned char` (one variable, no chain of copies).
12. `daddiu a0, zero, 2; and; or` is a bitfield set through an inline `set(S*, bool)` called
    with `true`.
13. `bnez x, L; ...; L: b end` where ours branches straight to `end`: a `return;` after the
    inner if in a void function.
14. Drop arguments the draft passes to virtual calls that retail does not set (an extra
    `andi a1, a1, 0xffff`).
15. Stack locals: declaration order sets slot order; frame size gives array sizes.
    A load in the wrong place: move the read to its own statement, or assign inside the
    expression (`if (a0->m1360 == (i = a0->m1364))`).
16. A member load that sits before a store in retail: read it into a local first
    (`q = a0->mc4; a0->m104 = v; ((V*)q)->v04(v);`). Flip a two-member compare
    (`a->x < a->y` -> `a->y > a->x`) to swap two adjacent loads.
17. `andi v0, a3, 0xffff; andi v0, v0, 0x4000` with the raw register passed on: the parameter
    is `int` and each test is `((unsigned short)a3 & 0x4000)`.
18. `bnez v0, L; lw a0, 0x6c(sp)` (delay slot); `b end; move s0, zero`; `L: sw a0, 0x60(sp)`:
    an inline lookup taking the id by value with a local copy inside (see
    `src/ovl_1a2380/f_002da6f0.c*`).
19. Early exits are in-place `return 0;` statements, not gotos to a shared exit. An
    assignment inside a test (`if ((r = f()) != 0)`) and a separate statement differ: try both.
20. `sltu $at, a, b; bnez $at` is `if (!((unsigned)b > (unsigned)a))`. `move a2, s0` where
    ours has `andi a2, s0, 0xff`: give the callee a typed prototype with a `bool` parameter.
21. A temp assigned once is substituted into its use whatever the statement split; a
    self-referential assignment (`t = t * u`) keeps its statement.
22. `sltu $v0, $zero, $v0` before the branch on a call result: `r = f() != 0; if (r == 0)`;
    tests that fall through to the next test are one `&&` chain.
23. `xor; sltiu r, r, 1; bnez` is `(a == b) == 0` in a `.cpp` (a `.c` file folds it to `bne`).
24. Match the call's argument list to what retail sets: junk arguments pin locals to argument
    registers and move whole register chains.
25. `addiu sN, t, off` kept and stored through as `0(sN)`: keep the slot address in a local
    (`t = (i << 2) + a0; p = t + 0x70;`).
26. A global loaded before a range test: read it into a typed local first. Fix 2 needs a real
    struct-pointer parameter or typed global; a cast from an int parameter does not work.
27. A second `lwc1`/`add.s` where retail reuses a value: keep it in a temp (`t = x + D; m = t;`).
    A local that takes two values in turn (`t8 += m`, `if (n-- == 0)`) uses one register.
28. Constant stores to a stack vector: write them as int stores in ascending offset order.
29. `dsll32 r, r, 8; dsrl32 r, r, 8` on a call result is `w & 0xffffff` on an `unsigned`.
    `lui $at, K; addu` is pointer arithmetic on a constant address.
30. Callee prototype names must use letters only before the underscore (`gv_00270ef0`), or
    match.py reports LOOSE.
- (All three exact since. 001b8900: `sqrt.s` as volatile asm and `a0->At(a1).w`, note 330; 0029c580: three-float copy through `const F3&` with `opt_propagation off`, note 225) `$f` register choice among same-level temps in a float expression (0027a3f0, 001b8900,
  0029c580) had not responded to any source change tried until then.
31. `slt/sltiu` into `$v0`/`$v1` then `bnez` to the else part, where ours has `sltiu $at; beqz`
    or a clamp with an alignment nop: `if ((x < K) == 0) v = B; else v = A;`.
32. Virtual slot n sits at vtable offset (n+2)*4: a `lw t9, K(vt)` call drafted as a
    function-pointer field is `VObjVAt<vtoff>::v((K/4)-2)`; a call through `$t9` is virtual.
    Argument registers passed through unreloaded need not be mentioned for the bytes, but they are
    arguments all the same: write them in (`f(a0, a1)`), the bytes stay the same and the source
    becomes true. `tools/py/callcheck.py short` finds the places.
33. A stack `sw r; lw aN` round trip before a call: the callee takes a small struct by value
    (`Id t; t.v = a1; f(a0, t);`).
34. A busy-wait with the address hoisted and the load inside the loop:
    `volatile T* p = &t->m; do { x = *p; } while (x);`. An index through a bitfield struct
    (`a0->m28[a1->idx]`) gives retail's repeated `lbu; dsll32; dsrl32` reloads.
35. A vector stored to a member and to a dead stack temp from one `lq`: chained assignment
    `FIELD(__int128,&t,0) = FIELD(__int128,a0,off) = mk();` with `mk` a static inline.
- (Solved by 87 and 191: declare the parameter as another type and make its typed copy the last declared local) A parameter and a long-lived local both in saved registers; ours gives the parameter
  the higher one, retail sometimes the lower (003a3ba0, 203c9b30).
36. A result written into an argument register before the first test: the variable is a
    reused parameter (`a1 = f(); if (a1) ...`). A pointer register reused for the loaded value
    (`move a0, v0; beqz a0; addu a0, a0, off; lhu a0, K(a0)`): reassign the same variable.
37. Before dropping an argument as junk, read the callee's own disassembly for its real
    argument count (constants in `$t0` are real arguments).
38. A local copied from a global (`S s = D;`) loads through a `lui/addiu` base and `ld/lq 0(r)`;
    field copies go through `$at`. Typed parameter structs stop member-address hoisting.
39. A frame 0x10 larger than the draft: a local object is bigger than drafted.
40. `bc1t L; move v0, zero; b end; ... L: addiu v0, zero, 1`: `if (c) goto L; return 0;
    L: return 1;`. A one-case switch gives `beq` to the case plus `b` to the default.
41. When retail works on a copy (`move rX, v0; beqz rX`), assign the call result to a dead
    parameter (`a0 = f(); if (a0 != 0) g(a0);`); failing that, `#pragma opt_propagation off`.
42. A lookup inline whose "return 0" branch is threaded to the outer join (`b X+4` where retail
    has `b X`): return a typed element pointer (`&b->m20[id]`) and cast at the caller.
43. Destructor null tests: keep the first as `(int)a0 + K`, write later ones as
    `(int)&a0->mK != 0` with typed stores.
44. A `sw` to a stack slot then `lbu` from it: `int s[1]; s[0] = x; ... *(unsigned char*)s`.
45. In `.cpp`, list walks `while ((p == head) == 0)` give `xor; sltiu; beqz`. A divide by an
    unfolded element size is `(char*)(b + 1) - (char*)b`. A big stack copy from a global is
    `struct T { int w[0x21]; } s; s = D;`; a 128-bit copy chain is `s30 = dst = src`.
46. Externs loaded with `lwc1` must be `float`; float arguments need a full prototype.
47. `iabs` as `if (x >= 0) return x; return -x;` gives `bltz; negu; move`.
48. `addiu vX, sp, K; swc1 f, 0(vX)` then `lbu` from the stack: a union of a float and a
    bitfield struct copied whole (`FB u = *(FB*)(p+8); use(u.s.b);`).
49. A nested sub-object destructor chain is an inline taking `&a0->sub`, not stores at a0+off.
50. A found-index loop: set the result before the loop (`v4 = -1;`), then `v4 = i; break;`.
51. Mixed float/int prototypes: ints after floats go in `$t0`..., floats in `$f12`-`$f15`.
    Cut unused parameters: a smaller signature removes stray `mov.s` copies.
52. Loop pointers and temps live in dead parameter registers: assign them to the parameter
    (`a2 = (int)a0;`). `#pragma opt_common_subs off` stops CSE of repeated `&global`.
53. In `.cpp`, `int f();` rejects arguments: use `(...)`. Inline asm binds a C local named like a
    MIPS register (`t2`, `a0`) to that register. VCLASSAT names must be unique per file.
- (Solved by 68 and 74) Frame 0x80 in retail vs 0x70 ours in the 203b7df0-203b8870 family: a filter functor passed by value, with a typed virtual call.
54. A one-case test with a default (`if (x==K){v=..;goto L;} v=0;`) is a one-case switch with
    `default:`. Symptom: b/nop pairs and a reversed compare.
55. `bne a1, v0` vs `bne v0, a1`: copy the loaded value into a temp before the compare.
56. Retail recomputes `sll` per iteration: `#pragma opt_strength_reduction off`.
57. A divide by a constant that retail does with `divu` (ours: `multu` by a magic number):
    `#pragma opt_arithtransformation off`.
58. `mtc1 $zero; swc1` where ours has `sw $zero`: make the parameter `float*` and write
    `s = (p == 0) ? 0.0f : *p;`.
59. A sret virtual call (`jalr $t9`, sret in `$a0`) plus an `sq` to a dead stack slot:
    `*a1 = a0->v30(); FIELD(__int128, &s, 0) = a1->q;` with `__int128 s[1]`.
60. `sltu v1, zero, v1` before a branch: an inline `bool` member `(x & m) != 0` into an int temp.
61. An `|` chain in one expression is reassociated; separate `r |= ...;` statements keep order.
    An 8-byte struct by value goes in one GPR via `sw; sw; ld`. `(unsigned long)u32` gives `lwu`.
- No C spelling gives `max.s`/`min.s`: use `FMax`/`FMin` of `include/auto.h` (inline assembly; a `__asm__ volatile` helper where the code around it looks unoptimised). Open at the time: FP register numbering in float distance/Hermite code.
62. Frame 0x10 too small with `int s60; int s64;` slots used through FIELD: a real array local
    `T* arr[N]`. The 0x0031fd10/0x00396510 family (`arr[8]`, `l = 1; if (n > 1) do ... while`)
    is one template: derive siblings from src/ovl_381180/f_00396510.
63. `if (0 <= r)` or `if (!(0 > r))` gives `slt $at, v, $zero; bnez`; `r >= 0` gives `bgez`.
64. `default: return;` in a void switch gives a separate `b end; nop` default block.
65. A bitfield in a struct member (`a0->m.b6 = 1`), not `FIELD(struct BF, a0, off)`, removes an
    `addiu a1, s0, off` address temp.
66. `(unsigned)(float)` written as the plain cast gives the full 2^31 branch sequence.
67. A struct copy from a typed global folds into `%lo` loads; declare the global `char` and copy
    into a `char[]` local for the base-register form.
- (All solved since: clamps by 79 and 211, the bool tests by 23, the dead move by 371, C++ exceptions on) `movn` clamps (`l < 0 ? 0 : l` always branches); `xori; sltiu; bnez` tests; dead
  `move s0, s3` after a constructor call (003f6290, 003a4180, 003f9d90).
68. Filter template (`m[k++] = m[i]` loop, `sltu $at, zero, n` return, frame 0x10 too big,
    `sw a1, 0x3c(sp)` reloaded into s0): a functor passed by value, `P* f(S* a0, F f)` with
    `struct F { T v; bool operator()(P*) const; };`, `opt_rotateloops on`, `n = a0->m314` local,
    a `First()` accessor. Template: src/ovl_381180_b/f_203b8370.cpp.
69. Lock guard: a stack class with an explicit trailing vt member (constructor sets vt, takes
    the lock; destructor resets vt and unlocks). Template: src/elf/f_0012c5b0.c(pp).
70. Index inline: `unsigned i = (e - base) / 0x80; if (i >= 0xc4) return -1; return i;` (the
    `if (!(i < K)) i = -1;` form adds an alignment nop before `bgez`).
71. Stack copies of globals with lq/ld/lh: an aligned(16) array struct on both extern and local.
72. 64-bit divide: call `f_0010b538` explicitly, or write a plain `/` on longs and add the line `//@ __divdi3 = f_0010b538` (without that line it emits `jal 0`).
    `#pragma opt_unroll_loops off` with `opt_strength_reduction off` stops constant-trip unrolling.
    `0.0f * x` folds only when 0.0 is a literal (use a local struct member to keep it).
73. `#pragma opt_propagation off` also fixes: a global argument 0 that retail loads last; a
    loop retail unrolls with explicit pointer steps; a local pointer kept in a register
    (`float* fp = (float*)&x; *fp = v;`); stack-object address hoisting.
74. Filter functors with a virtual call: `VCLASS(V, bool, ())` (fixed the frame-0x80 family).
75. A lookup giving `bnez; b join; move zero`: `if (q == 0) r = 0; else r = q;` and
    `if (id >= K) return 0; return &t[id];`, not a ternary or `&&`.
76. Inside a search inline copy the count to a local (`int c = n; for (i = 0; i < c; i++)`) to
    fix a swapped `slt` operand order.
77. A bool test inline that returns int (`return (x & 1) != 0;`), tested `== 1`; a bool return
    adds `andi 0xff` / `xor $zero`. bool parameters in .cpp give `andi 0xff` tests.
78. `volatile` on a dead stack array keeps its `sq` without turning off dead-assignment removal.
    Float temp register numbers follow declaration order. A switch emits its compares in reverse
    source order. Inlining stops at depth 3.
- (The clamp is solved by 79, 80 and 211; 00202e80 is exact, see its section in docs/vu.md) The `movn` clamp (about 10 spellings tried) blocked at least 9 functions; parameter
  saved-register order; CSE across loop test and body (00202e80); tail merging retail keeps apart.
79. movn/movz come from `?:` or from a clamp in inline assembly (notes 210, 211: zero held in a register, or an `andi 0xff` on the flag); an `if` never converts ( `#pragma conditional_move` is on).
    `x = c ? A : B` gives `movz`, `x = c == 0 ? A : B` gives `movn`. Arms: both integer
    constants, or true arm a register variable and false arm a register or literal 0. A compare
    needing `slt/sltu/slti` into `$at` converts; one with a direct branch form (`l < 0`, `l == m`)
    stays a branch. The clamp `slt $at, l, $zero; movn l, $zero, $at` is `l = (0 <= l) ? l : 0;`.
    In C++ `(a < b) == 0 ? x : y` keeps the compare in `$v0`.
80. The stack list (vtable 0x0015e2a8): read the count as `n = FIELD(int, &list, 0x314);
    n = (0 <= n) ? n : 0;`. Loops over it: `opt_rotateloops on` + `opt_strength_reduction off`.
    Templates: src/ovl_381180_b/f_203e6150.cpp, f_203b9370.cpp, f_203afbc0.cpp.
- (Solved by 211, all ten exact: the clamp is inline assembly, `i = Lo(i, 0, i < 0);`, no compiler pass) Keyframe-search family (001d3cf0, 001d4aa0, 001d8700, 001d8a00, 001ddaf0, 00218060,
  0021e270, 0021e020, 00231cf0, 0021dd70): retail's movn sits in a `b` delay slot with zero in a
  register; the guess then was the backend ConditionalMoveOptimization pass (0x4c48b0) that never fires in
  our build. Best draft build/_hand/f_0021e020_best.cpp.
81. Give each loop its own counter and count variables, declared in retail's register order.
82. new + constructor giving `beqz v0; move sN, v0`: `void* t = new_fn(..); T* p = (T*)t; if (t != 0)`.
83. Retail keeps a global pointer in a register across stores: `G* g = D; g->a = ..; g->b = ..;`.
    Retail reloads it: make it `volatile`.
84. `bool z = !(x != 0); if (!z)` gives `sltu; xori 1; bnez`. A `daddiu 1` flag is an unsigned
    char local initialised to 0. `__s_abs()` is the abs.s intrinsic (`__fabs` is not).
85. An unannotated `lui at; addu at, idx, at; lw lo(at)` is FIELD at a constant address.
- (001b99b0 exact since: docs/vu.md, `SOLVED the "base+K folds" family opener`) An inline asm operand `base+K` always folds to `K(base)`.
86. Register allocation (colouring at 0x4c45b0, read from the compiler): virtual registers are
    numbered parameters first, then declared locals in DECLARATION order, then optimiser temps
    (`?:` results, strength-reduced loop pointers), then codegen temps; coalescing keeps the
    lower number. Simplify pushes in ascending number; select colours in reverse push order and
    takes the lowest free register, so the first call-crossing value coloured gets s0. A value
    live across a call with 8+ unpushed neighbours is deferred and coloured first (lowest s-reg).
    Of two overlapping temps, the later one gets `$v0`.
87. Parameter in a lower s-register than a local: copy it through a type-changing cast into a
    local declared after the ones that should sit above it (`S* s = (S*)a0;` with a0 `int` or
    `void*`). A same-type copy is propagated away. Two cast copies give `move s2,a0; move s1,a0`.
88. s0/s1 swap in a small function: change the neighbour count, e.g. `v = a - b; v &= K;`.
89. v0/v1 swaps: reuse the result variable if it is returned (`v = h->mc; v += h; return v;`);
    put an address in a declared local to make it take `$v1`.
90. Argument 0 (a global) loaded after the other arguments (`lw aN, off($a0)` before
    `move sN, a0`): `#pragma opt_propagation off` and read the member argument into a local in
    its own statement before the call. Templates: src/ovl_1a2380/f_003008a0.c, f_002de610.c.
- (Solved by 183: the parameter types decide the order; 203e0010 has `opt_propagation off`, note 90) A single swapped pair of independent argument loads (203e0010, 00401bf0, 003a6ab0) is a
  scheduler choice, not allocation.
91. Float parameters between int ones: if retail sets `mov.s $f12` between `move a3`/`t0` and
    `t1`, put the float at that position in the prototype; ints still take registers in order.
92. Tree walkers over f_0028a680/f_0028a4d0: copy src/ovl_1a2380/f_0028fcd0.cpp, change only the
    signature, callee and argument order.
93. 64-bit `dsll32/dsrl32` bitfield reads then `andi 0xff`: write `(bf & 0xff) != 0` literally.
94. Pointer-to-member-or-null tested on the member's value: an inline
    `if (l->m60 == 0) return 0; return &l->m60;`. A by-value struct seen as `sb; sb; ld a1` is a
    small struct parameter. `__ptmf_scall` files need the `//@ __ptmf_scall at 001425c0` line.
95. Nested inline calls used as arguments (`Set(Get(x), v)`) can stop the inner one inlining
    (`jal 0`): use temporaries.
96. Undrafted functions: write them from `look.py` and the nearest matched neighbours' classes.
    Easy by hand: bitfield/float struct code, float clamps and conversions, hand-made virtual
    slots, list and tree walks, small structs by value, 128-bit copies, FPU math, packet
    builders, recursion. Hard: VU/asm, elf-module scheduling. (Interrupt-lock constructors were on this list until note 160.)
97. A stack scalar passed by value as an int (`sb`/`sh` into a slot, then `lw a1`): an inline
    with `union { int i; struct { uchar a, b; short c; } s; }`.
98. FPU fusion: `A*B + (C*D + E*F) - G*H` gives `mul; mula; madd; msub`.
99. An s-register base hoisted before a loop: spell the access `*(T*)((char*)p + K)`.
    A loop with its preheader at the function end (`b pre; ...; pre: x; b test`) appears when an
    invariant is hoisted and the loop has no for-init.
100. `if (s->m20 < 0) return 0; return s->m14[s->m20--];` puts the zero move in the delay slot.
- (Solved: the float stores by 199, one `__asm__ volatile` in the same block; the preheader by 120 and 229) Constant float stores to the stack become integer `sw` (retail `lui; mtc1; swc1`,
  002649d0 family); the guarded preheader with a for-init (00203420 and 8 siblings).
101. The position of a float parameter in a callee's prototype changes the order the integer
     argument registers are set up: if `$aN` setup order differs around a call with a float
     argument, move the float in the prototype.
102. A ternary store keeps a constant float on the FPU (`m10 = c ? (float)x : 1e9f;` gives
     `lui; ori; mtc1; swc1`); the if/else form gives an integer `sw`. Try it on the open
     constant-float-store family.
103. A ternary return vs if/else changes which label gets the alignment nop.
104. Clear-then-OR bitfield groups through one pointer (`mc &= 0x7fffffff; mc |= v; m2 |= 8`) are
     an inline `Mark(E*, unsigned v)` called with a constant v: one base load.
105. Two conversions in sequence where ours computes the second first: reassign the parameters
     (`a1 = (unsigned short)(unsigned)(...)`) instead of using short locals.
106. A constructor with base classes: call `Free()`/`Alloc()` directly; a nested inline calling
     both is emitted out of line (`jal 0`).
107. A bool kept in an int temp gives `sltu` + `beqz/bnez` instead of a direct branch on the
     field: `{ int b = x != 0; if (!b) return; }`. `int z = (f() != 0) ^ 1` gives xor-bool results.
108. A short parameter (or a short through an inline) adds `dsll32/dsra32` re-sign-extension: if
     retail has it, declare int and cast `(float)(short)x`; if not, widen the inline parameter.
109. Field-pointer locals (`int* p4 = &s.m4`) give retail's s-registers holding stack addresses.
110. The elf lock family 0013d770-00140ac0 (21 functions) is one template: src/elf/f_001300c0.cpp.
111. Null-checked base conversion: `if (e == 0) x = 0; else x = (X*)((char*)e + 0xc);` gives
     `bnez; addiu (delay); move zero` with no alignment nop. In a Get inline put the final range
     check `if ((k < K) == false) r = 0; else r = &t[k]; return r;` in its own nested block.
112. Inlines that must keep reloading: make them member functions of the struct they read.
113. A bool inline returning 1 on the fast path: `unsigned char r; if (Cond() == false)
     r = call(); else r = true; return r;`.
114. `beqz` then `sltiu $at; bnez`: `if (k == 0 || !(k <= K-1)) return false; return true;`.
115. A duplicated compare (`c != 0 && c != 0`) is not merged: retail's double branch.
     `(int*)((char*)&G + off)` through a local keeps a global field address in a register.
- A constant one-trip loop (`i < 1`) is always folded; 203ea400 is exact with a bottom test the compiler does not work out: `int i = 0; do { ..; i++; .. } while (i == 0);` in an inline (see also 118, 120).
116. One more inline level gives a separate join block (a lone nop branches land on).
     `static inline int Sub(int v) { if (v == 0) return 0; return v + 0xc; }` gives
     `bnez; addiu (delay); move zero` (the ternary does not).
117. A 4-byte struct copied by value gives lwc1/swc1 only with `__attribute__((aligned(4)))`.
118. A one-pass loop retail keeps: `for (unsigned i = 0; i <= 0; ...)` (`i < 1` is unrolled away).
119. Store into a stack object without keeping its address: write through a second struct view
     (`((QV*)&q)->n = x`).
- (All exact since: 203c8290 with FMax; 203ddad0 `d = d*d + dz*dz` with dx kept in d, note 169; 002de740 with the select inside the argument list, note 225; 002d5370 `opt_propagation` and `opt_lifetimes off`, note 248; 00123d90 `opt_reverseloops off`) Batch 20: min.s (203c8290); fused vs unfused madd (203ddad0); base+index recomputed after
  a call (002de740); an add kept as a separate addiu (002d5370); loop reversal (00123d90).
120. (Fable) Loop setup placed after the loop body (`b pre; body; ...; pre: setup; b test` at the
     function end) = per-file `#pragma opt_rotateloops on`: the 00203420 family (10), 203b7650,
     203f84e0 (see note 229 for the real cause). A one-pass loop `for (i = 1; i < 2; i++)` with the call chain inside matched
     003a5070/00414c80/00419b40 without the pragma.
121. (Fable) Commutative operand order in mult/mul.s: per-file `#pragma opt_arithtransformation off`
     and write the product in retail's order in its own statement (`t = v->m0; t = val.i * t;`)
     (203daa70, 203dacf0).
122. (Fable) Delay-slot fill / 128-bit copies: copy quadwords through one `__int128 t` and
     `FIELD(__int128, &obj, 0)`; keep the float temps as a 16-aligned struct (00219cf0, 0021e700).
123. (Superseded by 369: with the default compiler `3.0b38-switch` a plain `switch (x)` with the real case values gives `addiu` too; use `x - K` only when retail reuses the difference.) `switch (x - K)` with cases renumbered from 0 gives retail's `addiu`; `switch (x)` with cases
     K.. gives `addi` (203e4930, 203f19c0, 203d6120).
124. A stack object built inside an inline function gets a lower stack address than block-scope
     objects in the caller: move a block into an inline to fix stack order (20386f80, 203d6120).
125. A lookup inline that returns the field value or 0 (not a pointer), with the table pointer
     loaded before the bounds check: `lw` before the branch, null case falls into the compare.
126. (Not what the final files do: both have no volatile and no local for the entry, the member is written out at each use, `#define ENT(i) (..a0->m18c)[i].mc`; docs/sregs.md) `R* volatile field` makes a cached pointer field reload; a local copy of the base
     fixes `off + base` addu order (002394c0, 00239400).
127. With `opt_propagation off` a constant or return value held in a local stays in a register:
     loop-hoisted constants, an s0 return value, a separate pointer increment.
- (Solved by 160) interrupt-lock prologue `sb`/`sw` order when the lock is constructed first
  (00141160, 00125680, 001b2f10, 001383d0, 00125d20); lock destructor stores scheduled before
  volatile stores (001b1f40). Not by 160: `v - 1000` recomputed in a case body (002c7550: the compiler patch of note 369); register rotation
  in a loop with hoisted limit + induction offset + pointer (00239400: no local for the entry, docs/sregs.md).
128. A single-case `switch (x) { case K: ... }` gives retail's `beq x,K,L; b skip` shape that an
     `if` cannot (00239f20).
129. Pointer-compare operand order follows source order (`(T*)head == n` vs `n == head`); writing
     the head expression inline, not in a local, stops it being hoisted out of a non-rotated loop.
130. `if (cond == 0) c = 0; else c = &x;` removes an alignment nop; the ternary flips polarity.
131. A `slti $at` loop test (not `slti $v0`) comes from `i <= K-1` (002f05a0).
132. Under `opt_propagation off`, write a constant-start counted loop by hand
     (`if (n > 0) { i = 1; do ... while (i <= n); }` with a manual pointer step) (003035e0).
- (All exact since: 003fa1a0 by the numbering model of docs/sregs.md, 002ef9c0 note 265, 00296490 `= {0}` note 188, 003ace00 notes 200 and 201 and docs/lock.md) Batch 22: s-register rotation not fixed by declaration order (003fa1a0); hoisted
  stack-address register vs a pointer local (002ef9c0); alignment nop in a tiny byte-clear loop
  (00296490); 24-bit extract via dsll32/dsrl32 (003ace00).
133. Scaled-index temp `int t = i*K; p = (T*)(t + (int)base);` fixes addu operand order.
134. `FIELD(struct VF3, ...) = FIELD(struct VF3, &D_x, 0)` copies 3 floats as lwc1 f2,f1,f0 then
     swc1 (004103d0, 203e8480, 203f6980).
135. `static inline int Tst(unsigned char b) { return b; }` around a uchar flag test gives `andi v0`.
136. `int ne = !x.Empty(); if (ne)` gives the xor/sltiu/xori/andi materialised bool.
137. A value loaded into $a1/$a2 just before a call with no visible use is an extra call argument.
138. A switch emitted as a beq chain where retail has a jump table: add explicit empty low cases
     (`case 0: break;`) so the case range is dense (00278e30).
- (All exact since: 002de740 note 225, 203c3430 note 218, 203cf420 note 235, 103877c0 notes 200 and 201, 003aa740 note 217, 002cdd50 note 267: a real class with constructor and an array member) Batch 23: base+index CSE'd across a call where retail recomputes it (203c3430, 002de740);
  argument load from $a0 before the move to an s-register (203cf420); strength-reduced index
  (103877c0); lazy andi on lhu (003aa740); empty-constructor vector loop never emitted (002cdd50).
139. bool-ok return: `bool ok = cond; if (ok == 0) return 0; return X;` gives sltiu/bnez; a member
     `bool Busy() { return b0 != 0; }` used as `bool busy = Busy(); if (busy != 0)` gives sltu.
140. `#pragma opt_loop_invariants off` stops vtable/constant loads being hoisted out of loops.
141. A retail call with no setup for an argument still passes it: it is already in its register.
142. do-while when the retail loop has no entry guard; `if ((x = f()) == 0)` gives `move s, v0`
     before the branch.
143. Copy the `__int128` member of a union (`a->x.q = c.q`), not the whole union.
144. Unused pad arrays are removed even if volatile; a used `volatile int cnt[4]` keeps the frame.
- (All exact since: 00304fc0 int and unsigned parameters, note 325; 00408fa0 `opt_lifetimes off`, note 150; 003a6fc0 by the same register rule; 003a1230 and 203bf090 note 267) Batch 24: argument-load order before a call (00304fc0); s-register for a0 when the shape
  already matches (00408fa0, 003a6fc0); a variable below strength-reduced pointer registers
  (003a1230); jump-table delay slot unfilled + alignment nop (203bf090).
145. `(a == b) != 0` gives `xor; sltiu`; an explicit `& 0xff` on a bool/uchar inline result gives
     the `andi 0xff` test.
146. Assign through a block-local (`{ R* r = (R*)x->v28(); r->m470 = 1; }`) so a constant is not
     hoisted into an s-register.
147. For `b end` arms write clamps as if / else-if assignments, not ternaries or early returns.
148. Flatten inline-calling-inline-calling-inline into the body when it gives `jal 0`.
149. A virtual call through a member typed with the wrong signature costs argument moves: give it
     its own VCLASSAT type with the real argument types.
150. (Fable) Saved-register numbering beyond declaration order: see docs/sregs.md. In short:
     the last simplify pass is coloured first, highest virtual number first, each value taking the
     lowest free register. Numbers: parameters, declared locals (declaration order, all scopes),
     inline-expansion locals, optimiser `@NN` temps, codegen temps. A value live across a call with
     8+ unpushed virtual neighbours is deferred and so gets a LOW register. What silently renumbers
     a variable: (a) a reassigned variable is split by IRO lifetimes - later ranges become `@NN`
     temps numbered after all locals; `#pragma opt_lifetimes off` keeps it one node; (b) a local
     whose every use needs a conversion (uchar passed as unsigned, uchar loop bound vs int counter)
     becomes a temp - give it the type its uses need; (c) a pointer local assigned from an inline's
     return becomes the inline's return temp; (d) a strength-reduced loop pointer is a temp -
     declare an explicit stepping pointer before the counter. Tell-tales for `opt_lifetimes off`:
     one role keeps one register through several blocks, lower than a0's; or a value keeps its
     saved register after its last call. Floats follow the same rules (f20 first).
151. A value computed through an inline (returning a field or pointer) gets a higher vreg number:
     use it to block propagation/CSE or to flip two locals' registers (00395970, 00288c60).
152. `(k << 2) - -(int)a0` puts the index first in the `addu` (203ed410, 003205d0; the final 0030be00 indexes a typed base instead, `Base(a0)[a1].m178`).
153. Unsigned range tests: `x > K-1` gives the `$at` form where `!(x < K)` does not; against an
     expression, `(unsigned)(expr) > x`.
154. For a `move sN, v0` join after an inline returning 0 or a buffer, give the inline a different
     return type from the variable (`short*` cast to int), or use `opt_propagation off`.
155. Interrupt lock as a real class `Kl_0014e928 { bool on; ctor; virtual ~Kl_0014e928(); }`
     gives retail's `sb`-then-`sw` constructor order.
- (All exact since: the lock by 160, 203ed060 note 229, 0039ef20 note 228, 00128ff0 by the declaration order of five int locals, note 225) Batch 26: lock constructed and destroyed in one function - the vptr address is CSE'd into
  an s-register (001b1d20, 001f4740, 00138230); rotateloops guard placed inline instead of at the
  end (203ed060); loop-invariant hoist vs strength-reduction order (0039ef20); a short argument
  routed through a stack sw/lh (00128ff0).
156. In allocation blocks declare the container local before the new-object local; when retail
     branches on the raw allocation (`beqz v0` with `move s0,v0` in the delay slot) write
     `{ T* t; if ((t = alloc) != 0) t = Ctor(t); n = t; }` with an inline ctor without null check.
157. An `int` parameter passed `(unsigned short)x` or `x & 0xffff` gives retail's andi.
158. unsigned char bitfields fill from the low bit: a field retail reads with `dsll32 0x18;
     dsrl32 0x1d` (the top 3 bits) must be declared last (002b48c0).
159. An early-true bool inline with the call result in a block local:
     `{ int k = f(); return (k & 3) != 0; }` (10382de0, 00271a40).
160. (Fable) Interrupt lock: read the status with a GCC-style VOLATILE inline asm, which is a
     scheduling barrier (see docs/lock.md):
       struct IL { unsigned char on; char pad[3]; void* vt;
         IL()  { int s = 0; on = 0; vt = &D_vt;
                 __asm__ volatile ("mfc0 %0, $12" : "=r"(s));
                 if (s & 0x10000) { f_0011c2a0(); on = 1; } }
         ~IL() { vt = &D_vt; if (on) f_0011c2f0(); } };
     This fixes the ctor sb/sw order, the lock built and destroyed in one function, destructor
     stores scheduled early and the IL guard under cse off, with no pragma. `int s = 0` gives the
     dead `move reg,$zero` before mfc0 (it vanishes when the lock comes first). Replaces the
     `daddu s, zero, zero` asm spelling of the 001300c0 template. Mutex helpers keep the result
     in a bool local (`bool r; if (f(id) < 0) r = false; else r = true; return r;`) for the empty
     `bgez; nop; b; nop`; unlock() then needs `#pragma always_inline on`.
161. (Fable) A void-looking function whose temporaries start at $v1 is declared `int` with no
     return statement. A real 64-bit OR `((unsigned long)(unsigned)(int)p << 32) | K` stored into
     an `unsigned long` gives the DMA-tag `dsll32/dsrl32/dsll32/or/sd` sequence.
- (All exact since: 002d8310 and 002d8450 by the general bit setter of note 376, called with the mask 0xffffffff) `sw zero,mc; dsll32/dsrl32 v; lw mc; or; sw mc` (002d8310, 002d8450) - a `long`
  32-wide bitfield gives it but with sdr/sdl; 001b0ac0 was 44 off then and is exact (`src/ovl_1a2380/f_001b0ac0.cpp`, not the old draft at the end of docs/lock.md).
162. A volatile read of a member, parameter or global forces retail's reload and breaks CSE.
163. When retail branches straight to the epilogue, use if/else rather than an early return.
164. Comparison direction decides which branch falls through: `0 <= x ? x : 0` vs `x < 0 ? 0 : x`.
165. An inline with an index parameter passed as a constant (`At(0)` with `(unsigned)i < cnt`)
     keeps the sltu-at compare that writing the constant directly loses.
166. A stack temporary with a real ctor/dtor in its own block scope gets the vtable store right.
167. Float (batch 29): abs as `(x >= 0.0f) ? x : -x` gives `c.olt; bc1t`; a `__asm__ volatile`
     abs.s/sqrt.s inline keeps its placement and avoids hazard nops (203ca060 FSqrt recipe).
168. Float: reuse a float parameter or local for a later value, and accumulate into the result
     (`r = a; r /= b;`, `t = a - b; t *= 3; t += c;`) to fix the destination register; float
     locals' declaration order decides their registers (`float f, n, cx, cy;`).
169. Float: unfused squares `d = d*d + dz*dz` with dx kept in d, then sqrt; `2.0f * a * b` lets
     the compiler share `2a`; a comparison used as a value (`x >= 0.0f`) is fine.
170. A chained `FIELD(..,&w,0) = FIELD(..,&q,0) = FIELD(..,&t,0)` keeps dead stack copies;
     a `(char*)a0 + K` pointer local keeps a vector base register; `R* g = D_x;` avoids a second
     lui/lw pair.
- (All exact since: 001b87c0 with the inline-assembly clamp of notes 210 and 211; 20398180 with `abs.s` as `__asm__ volatile`, which leaves the slots unfilled, note 199; 002bed20 note 180; 0021f5b0 note 225) Float: movz/movn clamp to short (001b87c0); unfilled bc1f delay slots in fmod/angle code
  (20398180); bc1t vs b delay-slot fill (002bed20); vector-operator stack temps (0021f5b0).
171. Float (batch 30): a V4 class with an lq/sq copy constructor and by-value operators reproduces
     retail's dead stack copies; operator shape picks the slots: `V4 r(*this); r.x op= ...;
     return r;` = copy, operate, return copy; `V4 r; r.x = x op k;` writes into the temp;
     operator= / += returning V4 by value give the extra dead sq; a non-inline
     `operator/(k) { float i = 1/k; V4 r(*this); ... }` gives reciprocal-then-copy (001d3190).
172. Struct-returning helpers: declare them with an explicit out pointer, so the target keeps its
     slot and no RVO copies appear (002eb8b0, 00231690).
173. `At(s,i) { return &s->m4[i]; }` gives `addu base, idx`; plain `s->m4[i].f` gives `addu idx,
     base`. Writing `s->m48 - 1` at each use instead of an `n` local fixes colouring.
174. The "li 1 / compare / move 0 / andi 0xff" bool: an inline returning `int` set to 1 then
     cleared to 0, tested as `(unsigned char)f()` (a bool return does not give it).
175. Angle difference: `d = 2pi - d; s = !s;` in that order. mul operand order: put the slope or
     accumulate term in its own local (`float sl = ...; r = y + sl * dt;`). A float constant
     compare through a tiny inline taking the constant as a parameter puts global in f1, constant
     in f0.
- (Closed since: 0021cb40 by 176; 001d2250 with both times named first, `1.0f / (c - a)`; 0026a920 note 315; 0027e1b0 is not exact but proven equal, `equivalent/f_0027e1b0.c`) Float, batch 30: adda operand order (0021cb40); div.s scheduling (0027e1b0: draft build/_hand/me_0027e1b0.c is 21 lines off in the setup only, after `p = out; ... p += 4;` before a rotated loop and decl order p,i,x,y,t,step; retail loads the 2pi constant before n-2); float load
  order in `(a.t - b.t)` denominators (001d2250); fused-op `.word` mula/madda (0026a920).
176. Float: put sub-products or denominators in declared single-assigned float locals, in the
     order wanted (`ww = w*w; o[0] = ww*a;`) to keep operand order and registers (0021cb40).
177. When retail interleaves int and float argument moves before a call, declare the callee with
     int and float parameters interleaved (002783a0, 002d4770).
178. A float compare as a value with `c.ole; bc1f; addiu 1; move 0; xori` comes from a bool inline
     returning `t > f` (`!(t <= f)` and `f < t` do not give it).
179. When retail strength-reduces an index whose base is short-wrapped, add a separate
     `int idx = s; ... t->m30[idx] ...; idx++;` (00313cc0); or write `j*16 + 16`, not `16*(j+1)`.
180. abs-then-multiply with the mul duplicated into both arms (`bc1t; nop; b; mul` / `neg.s; mul`):
     an abs inline `(x >= 0.0f) ? x : -x`, assigned to a block local first, then
     `d * f0` (002bed20). Written inline the multiply operands come out swapped.
181. Vector-unit (VU0 macro, COP2) code: follow docs/vu.md (batch 32 recipe: GCC `__asm__ volatile`
     is a barrier, CW `asm {}` is not; templates, register rules, open classes).
182. A 64-bit accumulator starting at zero after the loop guard and stepped by `daddiu K` is a
     strength-reduced `(long)i << n` inside the loop, not a separate variable (0027c630: 42 -> 13).
- (Solved by 193: `opt_lifetimes off` AND the step through an int, `p = (T*)((int)p + 0x10);`) The final `p += 2` before `f(x, p, 0)` stays a separate `addiu s1` in retail; ours folds it
  into the argument (draft build/_hand/me_0027c630.cpp, 2 instructions off). propagation/CSE
  pragmas, a block-local copy, `p += 2` in the argument, a struct pointer: none of these helped.
- (Exact since: a call was one argument short, note 268, and the 6th parameter of f_00271610 is `int`, docs/argorder.md) 002d4770 was 4 off: retail loads the two out-param stack
  words for a call in reverse (sub then id) and puts a switch constant in the dead pointer's t0.
  Early returns that share the epilogue came from `#pragma opt_propagation off`; the float
  arguments interleaved as (G*, int, float, id, float, sub, ...) per fix 177.
183. (Fable, docs/argorder.md) Order of independent argument loads before a call (and which goes
     in the jal delay slot): the scheduler takes the longest path first, ties in source order. A
     no-op conversion on an argument (int->unsigned, pointer->int) adds a copy, so that load is
     picked first. The argument retail loads first is the one whose PARAMETER TYPE differs from
     the value's type: change the callee prototype (`f(int, unsigned, int)`) or cast at the call
     (`(unsigned)a2->m18`). int->void* does not count. (002d0e30, 003a6ab0, 00401bf0, 00304500,
     203fb000)
184. A pointer local substituted into its single use is built after the right-hand side, so the
     index loads before the base. Use it twice to keep it a variable:
     `e = &a->m4[i]; e->c = *a3; s0[0] = e->c;` not `s0[0] = e->c = *a3` (001d29c0).
185. `addu rX, rY, zero` where retail has `move` (daddu) is an unfolded `x + 0` (strength-reduced
     pointer init under opt_arithtransformation off). Fix: an explicit walking pointer
     (`p = a0; ... p = (S*)((char*)p + 4)`), declared last, with opt_loop_invariants,
     opt_arithtransformation, opt_propagation and opt_lifetimes all off (00402a80).
186. (True only for the movn the compiler makes itself; the 0021e020 family is an inline-assembly clamp, note 211, and that is why zero sits in a register and the slot is filled.) movn (backend conditional move, 0x4c48b0) only fires on the code generator's own `?:`
     diamond whose arms are register moves (not li), which is why retail holds 0 in a register.
     A branch-target arm carries a label pseudo-op and is rejected. Without the asm clamp the `b` delay slot
     stays unfilled (0021e020 family).
189. Not C, leave alone (113 entries, 1,924 instructions of the open list): 0012a440-0012b1f8 and
     00131670-00132560 are two hand-written unpackers split at their jump-table targets;
     0014e110-0014e268 is data (type names such as `std::exception`); 0012f410-0012f528 are arms
     of the switch in the function around them.
190. From the never-batched functions (2026-12-23):
     - `slt; beqz` guard ahead of a loop whose test is at the bottom, where ours has `b test`:
       `#pragma opt_rotateloops on` (0013a440, 001f7180, 0026a3e0, 0026c3b0).
     - An argument or operand loaded in the wrong order: make one side `unsigned` (parameter, member
       or local). Fixed 002b4440, 203ed640 and the `addu` operand order in 0026c3b0.
     - The same member loaded twice in a row with no call between: a `volatile` member (203adb00).
     - Case ranges (`case 0 ... 30:`) are tested in reverse source order (203bc940); swapped `li`
       constants in a compare chain are the `case` labels in the other order (002b8bf0).
     - A negative index that leaves the previous pointer as the result is `if (i < 0) return e;`
       with e the default entry (002890a0).
     - Check the return value first: 001be740 returned the index, which fixed all its registers.
     - `dsll32 1; dsrl32 1` then `lui 0x8000; or` is `m &= 0x7fffffff;` (or, as the final file has it, a read of the 31-bit field, `m = ((BF*)&m)->lo;`) and `m |= 0x80000000;` (203ecf50).
     - (Solved: 002ca070 by 191, 1038a340 by 193, 0013a550 by 366) A parameter that ends in the lowest saved register, below later ones (0013a550,
       002ca070, 1038a340). A copy of the SAME type, an inline and a real member function do not change it; a copy from another type, declared last, does.
- (Solved: the switch constants by missing arguments, note 268, and `int k = 1` passed as an argument, 203b10c0 in note 199; `p += 2` by 193; 002de740 by note 225; 001b04b0 is proven equal, `equivalent/`) A switch constant one register too high (002d4770, vu_203b10c0, 002ee1c0);
  `p += 2` folded into the call argument (0027c630, 001e3e20); 002de740, 001b04b0.
- (Solved by 90; 00401bf0 also needed the unsigned cast of 183) retail loads argument 0 (a global) after the other argument registers
  (20387430, 00401bf0, 203d2b90, 002d1500); nothing tried before `opt_propagation off` had moved it.
187. Old drafts in `build/_rpdump/` that are 1 to 10 words off usually need a typed rewrite, not more
     permuting. `python build/_hand/me_open.py` lists the drafts with no exact version anywhere under
     `src/` (look in `src/gen/` and `src/auto/` too, not only for `f_<addr>` files). What closed them:
     - Real structs and array indexing instead of `FIELD(base + (i << n))`.
     - Locals declared in the other order swap their two registers.
     - A result copied to a register nobody else needs (`move a1,v0; beqz a1`) is a dead parameter
       reused as the local: `a1 = f(...); if (a1 != 0)`.
     - The alignment nop before a join marks a statement `if`: `if (x) return v;` and if/else
       statements get it, `?:` does not. Mixed nops mean mixed forms.
     - `opt_propagation off` keeps `float x = p->x; r = q->x - x;` in the written load order.
       `volatile` members do the same for two counters bumped side by side.
     - `opt_common_subs off` for a halfword or a pointer that retail loads again.
     - An `unsigned` member passed to an `int` parameter moves that argument's load first (see 183).
     - `x > 2` and `x >= 3` differ: the first gives `slti at` with the short test, the second `slti v1`.
     - Passing only the arguments the callee takes can free the register retail used (00138530).
     - A second base class at 0x90 gives the null-checked `addiu t1,a0,0x90` of 0030c480.
188. A null-checked byte loop over a stack object (`addiu p,sp,N; beqz p; sb zero,(p); addiu n,n,-1;
     addiu p,p,1; nop; nop; bnez n`) is `S s = {0};`. n is sizeof(S) in bytes. Nothing written as a
     loop matches it. All 17 functions holding it were open; solved: 00391a70, 0039e5f0, 003a4de0,
     20384ce0, 203d9b40, 203de0b0, 203de250. Left then, all exact since in the same way: 00296490, 00392070, 003ff900, 002f58c0,
     203a5c40, 203c5490, 203dc710, 203e2000. Two outputs side by side in it are one struct.
     - `jal 0010b538` is the 64-bit divide: write `a /= n` on longs, with the first line
       `//@ __divdi3 = f_0010b538`.
     - `andi x,zero,1` ORed into a byte is a bitfield set to 0.
     - A constant shared by a `switch` and the default result needs `default: case 0:` (2038e0b0).
     - A `volatile` member read before a union store keeps retail's load order (203dc610).
191. Nine more (12-23), what each needed:
     - Parameter in the lowest saved register: declare it as `int a0_` and make the typed copy the
       LAST declared local, `N* n; int r; M** a0 = (M**)a0_;` (002ca070, 203c9b30; fixes the
       registers of 0013a550 too). A copy of the same type is folded away and changes nothing; the
       copy placed before the other locals does not work either.
     - A constant stored through a call result (`f()->m = 1`) is evaluated before the call and takes
       a saved register, which shifts every other one. Name the result first:
       `{ R* r = f(); r->m = 1; }` (00391750, 23 lines to 0; 203e9bd0, 38 to 8).
     - Deleting destructor: `S* f(S* a0, short a1)`; the `short` fixes the s0/s1 order (002bab30).
     - `p += 2` folded into the call argument: `#pragma opt_propagation off` and named locals (002d89a0).
     - `xor; sltiu 1; beqz` test: `static inline int Eq(int a, int b) { return a == b; }` tested as
       `(unsigned char)Eq(..) == 0`; loop counter declared before the stepping pointer (203a4cd0).
     - Quadword copied to two places: chained assignment `b = m = a;`, not an `__int128` local (001e6740).
     - `max.s` helper: call result into an int local first, subtraction written in the argument (2039a5b0).
     - (Solved by 222: the setter takes `int`, the caller writes `S0(f() & 0xff)`) `andi a0; lw v1, D_003f5318` in the script-result ending: our value and pointer registers
       were swapped in every spelling tried before (203dfb50, 203df9d0; everything else in both matched).
       Exact since as well: 203caf80 (note 222: name every temporary), 001b8900 (note 330), 203a1340 (note 363: `for (;;) { n = p->a; if (n == 0) break; p = n; }`).
192. Batch 35 (2026-12-23), 34 exact; the function each point comes from is in brackets:
     - (002f58c0) A `b` whose delay slot holds a copy of the join's first instruction and jumps to join+4
       (`b J+4; addiu v1,v0,K` with `addiu v1,v0,K` also at J), plus an extra nop after `div.s` in that arm
       (the pad pass saw a shorter block): the value comes from an inline with two plain `return`s and K is
       added by the caller: `v = Conv(g, f) + 0x3c;`. `?:`, if/else and an int temp leave the slot empty.
     - (002f58c0) `lhu a0; dsll32 a1,a0,0; dsra32; dsubu` on a `ld`-copied field: an `unsigned long lo : 16`
       bitfield, `unsigned long q = e->b48.lo; int e = q; m194 = (long)e - (long)p->b38.lo;`.
     - (00392070) saturated counter: `unsigned long v = (unsigned)(*p + 1); if (v > 0x7fffffffUL) v = 0x7fffffff; *p = (int)v;`
       gives `sltu $at` against 0x80000000 with one shared sign extension after the join (`!(v < K)` does not).
     - (203e2000) stack copy of a global whose size is not a multiple of 16 (`lq; lwc1; lh; lbu` or `lq x3; ld; lwc1`):
       plain struct of the exact size, and `__attribute__((aligned(16)))` on the two VARIABLES (extern and local),
       not on the type (on the type the size is rounded up and it becomes all `lq`).
     - (203a5c40) `sw a1,0xc0(sp); lw v0,0xc0(sp); bnez` and slots 0x10 apart (0xa0, 0xb0, 0xc0) are the compiler's own
       spill slots when all nine saved registers are taken: write a plain local/parameter. One spill too many means a
       strength-reduced index: use an explicit walking pointer beside the counter.
     - (203a5c40) `andi v1,v0,0xff` after a 4-bit field extract: accessor `unsigned char Hi() { return (unsigned char)(int)b11hi; }`.
     - (203a5c40) a stack slot of an inline has to go below another inline's: put the variable one inline level deeper.
     - (203ab650) `addiu a1,s2,8 ... lwc1 f2,(a1)` (address of a member of a parameter materialised) after a CW `asm {}` scale:
       the forward substitution of addresses only stops after a GCC `__asm__ volatile` that has text and an operand.
       Write the last line of the scale as `__asm__ volatile ("sqc2 $vf3, 0(%0)" : : "r"(po));` behind the CW block.
     - (203ab650) stack depth rule for V-returning inlines: r of an inline sits at (wrapper levels) + (1 for every enclosing
       inline call it is a by-reference argument of). `Norm(&Sub2(a,b))` puts Sub's r one group below Norm's; a Scale
       that has to be one group lower still needs one wrapper more (Scale -> Scale2 -> ScaleP).
     - (203ab650) two dead `addiu a0,sp,T` before a live one for `Norm(&Scale(v, Dot(..)))`: name the float first
       (`float dt = Dot(..);`) and pass it by `const float&` through every wrapper. With the call as argument there are none.
     - (203ab650) object with constructor/destructor in the top slot although constructed later: a 4-byte unused local with its
       address taken declared first, then the vectors, then `struct H { int m[2]; .. } h;`.
     - (203ab650) dead `lw v0, D(at)` before an indirect call: volatile singleton pointer passed as an unused inline argument.
     - (203aaaf0) `addiu a1,sp,N; lwc1 4(a1)`, `addiu a1,sp,N; lwc1 (a1)`, one address per use inside a loop with calls: a named
       pointer (`V* ppl = &pl;`) defined BEFORE the loop. It gets no s-register and is recomputed at each use. Do not write three inlines.
     - (203aaaf0) a named pointer that should be coloured last (a3) but is coloured first (v0) is one interference over the
       deferral limit. Computing the scalar before the copy in an inline that reads it
       (`float w = -Dot(d, p); V r(*d); r.f[2] = w;`) removed the one neighbour.
     - (203aaaf0) `li a1,-1` far before a call and also stored: the same constant is the call's second argument.
     - (203aaaf0) `slt at,x,zero; bnez at,L; ..; b E; nop; L: move x,zero`: inline `Max(int a, int b) { return b <= a ? a : b; }`
       called with 0. `slti at,n,2` on a counter: write `n > 1`, not `n >= 2` (that one uses v0).
     - (203aaaf0) by-value temporaries of a derived class returned as the base class cost an extra stack slot: give the odd
       constructor to V itself with a different parameter list (pointers instead of references).
     - (203aaaf0) two float constants swapped (f0/f1): an inline with both as named locals, the one used first declared first.
     - (00312110) `jal; slti at,v0,17; bnez at,L; move s4,v0; li s4,16; nop`: `if ((len = f(x)) > 16) len = 16;`. With the
       assignment as its own statement the test reads s4.
     - (00312110) `move i,zero` in the delay slot of `slt at,zero,n; beqz at` before a do/while: `int i = 0; if (i < n) { do ... while (i < n); }`.
     - (203da600) `lbu; xori r,r,1; sltiu r,r,1; bnez`: `if ((v->t == 1) == 0)` in a .cpp. `!(t ^ 1)` gives sltu; xori.
     - (203da600) two loads of the same field with no store between them (one for `x &= ~bit`, one for the old bit value): the
       compiler merges them unless the types differ or one is volatile. Exact with `*(volatile int*)&v->i` in the expression;
       naming the value in a local changes the registers.
     - (203da600) operand order of `or`: a no-op conversion on the first operand (`s.u | v->i`, `(unsigned)(int)s.f | v->i`)
       keeps it first; without it the compiler puts the other one first.
     - (003125e0) byte-mask setter over a list: one inverted mask local before the loop (`inv = mask ^ 0xff`), then
       `p->fl = v | (inv & p->fl)`.
     - (00419d80) `beqz x; ..; b epilogue; nop` for two tests at the top: `if (a() || !on) return;`. `c & 0xffffff` is
       `dsll32 8; dsrl32 8`.
     - (003a9a30) `slt at,i,zero; bnez at,Z; lw; sltu at,i,n; bnez at,OK; Z: move r,zero`: inline
       `if (!(0 <= i) || (n <= (unsigned)i)) return 0; return X;` (`i >= n` puts the test in v0).
     - (0026a1b0) `bnez p; b join; lw (delay, first instruction of the join)`: nested ?: `p == 0 ? 0 : raw ? a : b`. The same
       logic as if/else or early returns leaves two nops there.
     - (0026a1b0) `lh r` in a compare's delay slot and a `dsll32 16; dsra32 16` in the block: `int k0 = n->kind;` before the
       test, `short k = k0;` inside it.
     - (00299030) index from pointer, then table read, no alignment nops: `if (t >= K) i = -1; else i = t;` followed by
       `n = (i < K) ? tab[i] : 0;`. The form `i = t; if (..) i = -1;` puts a nop after `li -1`, the two if forms put one
       after the table read.
     - (00299030) `move a3,0; jal; move a2,s2`, the variable argument last: it is assigned in the argument list,
       `f(p, mem, k = n + 1, 0); x = k - n0;`.
     - (00299030) one base load shared by two pointer-to-index computations: read the second through the global again
       (`D_0037fe88->base`); reading both through the local pointer loads it twice.
     - (002daac0) registers of four temporaries follow declaration order, last declared gets the lowest register.
     - (003aea40) pointer-to-member call `if (o->cb) (o->*o->cb)();` needs two directive lines, not one:
       `//@ __ptmf_scall at 001425c0` and `//@ __ptmf_test at 00142650`.
     - (003b13b0) stack copy lq/lq/lq/ld/lwc1/lh from one base: `struct S { char c[0x3e]; }` with `aligned(16)` on the extern and
       on the local, plain initialisation.
     - (002bbd20, 2 off then; exact with C++ exceptions on and real classes, note 371, and WITHOUT the pragma named here) `addiu v0,obj,0x210; addiu a0,v0,0x80` not folded: `#pragma opt_propagation off` with the
       subobject pointer in a named local passed to an inline. Two vtable stores with one address reused, and the register
       order retail has: an inline member `Init()` called twice on the two subobjects.
     - (0028e900) `move v0,zero; nop; move s3,v0; bnez s3`: an inline's result kept in v0 and copied to a named local.
       The compiler joins the two when the types agree. Exact with `#pragma opt_propagation off`; returning `void*` and
       casting to int also keeps the copy but swaps two registers.
     - (00397f70) `beqz a1; lw (a1); bne; ..; move s0,a1` (the parameter is tested in its own register and copied later): the
       parameter has another type than the local, `int a0; if (!a0) return; if (*(int*)a0 != K) return; I* a = (I*)a0;`.
     - (002ad850) `xor r,p,o; sltiu r,r,1; beqz r,body` at a list loop's bottom: `while (((int)e == (int)o) == 0)`.
       `lw s1,(s4); b test; lw a0,(s3)`: the variable loaded in the delay slot is the one declared first.
     - (00280a60) a pointer stored to the stack and reloaded every iteration (`sw 0xa0(sp); lw 0xa0(sp)`) = a one/two entry local array
       `L* l[1]; l[0] = r->l;`. A load or copy in the delay slot of a null test = declare it before the `if` (`int k = c->kind;`, `N* last = root;`).
     - (00397170) nested inlines `Find()` / `Get(t, id)` with a by-value `unsigned id` whose address is taken give the stack round trip;
       index through a real array of structs (`l->e[c].kind`).
     - (003aabb0, 0031b4e0) `o->a = o->a + (unsigned)(16.0f * D);` then `if (o->a > 0x80)` with a store and a fresh `lbu` in between, no `andi 0xff`:
       file needs `#pragma opt_propagation off`, sum written as `o->a = o->a + d` with `int d` (`+=` keeps an andi; without the pragma the first lbu moves up).
     - (003aabb0) `dsll32 1; dsrl32 1` on a word field = `x->id &= 0x7fffffff;` on a plain unsigned, not a bitfield (`top = 0` gives a byte insert).
     - (0038e560, 0031b4e0) `andi v0, v0, 0xff` on an inline bool/bitfield result = `(Valid(k) & 0xff)` at the test.
     - (203eacb0) `addu v1, a0, v1` operand order of an index `base + id - 1`: cast the unsigned base to int and keep the index in a named int.
       `cur == 0 || cur == id` as two forward tests = nested `if (cur != 0) { if (cur != id) goto no; }`.
     - (203f8860) saved-register order when a call result is only a receiver: chain the calls
       (`g(o, 13)->v12(g(o, 7), h(o, 0), ...)`) instead of naming them; a shifted index kept across calls = `int k = i * 4;` plus byte access.
     - (002a4490) destructor of a row of counted pointers: `addiu v0, this, off; beqz v0` = inline `Rel(S* s)` that starts with `if (s != 0)`.
     - (003a4180, exact since, note 371) nested inline constructors need `#pragma always_inline on`; the clear loop `for (i < 24) n->m18c[i] = 0` unrolls by 8 like retail.
     - (batch 35, all solved since: the dead `move` by 371, `bnez zero` by 199, the movn clamps by 211, the two `xori` by 194) dead `move` in the first inline constructor (003a4180, 003f6290); unfolded `bnez zero`
       (203c5490, 2039b5f0); movn clamp family (0021e020, 001d4aa0, 001d8700, 001d8a00, 001ddaf0, 00218060,
       0021e270, 001d3cf0, 00231cf0); two unmerged `xori 1` (001e8d30, 001e8c00).
193. Old near misses closed on 12-23 by going back over the register-only ones:
     - Last pointer step folded into the call argument (`jal; addiu a1,s1,0x10` where retail has
       `addiu s1,s1,0x10; jal; move a1,s1`): `#pragma opt_lifetimes off` AND the step written through
       an int, `p = (T*)((int)p + 0x10);` (0027c630, 001e3e20). Either one alone changes nothing.
       When it is right except for one branch target, look at where the branch really lands: 001e3e20's
       "early return" jumps to the last store, so it is an `if` around the body.
     - A `?:` value kept across calls is a late temporary; written as `if (k == 0) c = X; else c = Y;` it
       is a declared local and follows declaration order: `int c; int i; R* r;` (003af860, 1038a340).
     - One counter reused for two loops: give the second loop its own (00127af0, counter and
       stepping pointer were swapped).
     - `int f = 0;` belongs after the value computed before it in retail's order (002d9490).
     - `opt_lifetimes`, `opt_strength_reduction`, `opt_dead_assignments` and `opt_loop_invariants` off
       were tried on 24 saved near misses: none helps on its own.
194. `#pragma peephole off` (2026-12-23): the unfolded bool chain `andi 1; sltu; xori 1; xori 1; andi 0xff`
     that no spelling reached. The peephole pass merges the two `xori`; retail built these files without
     it (they are vector-unit files full of inline assembly). Recipe, 7 of 7 exact (001e8c00, 001e8d30,
     001e8e60, 001e8f70, 001e9060, 001e9140, 001e9220):
       `#pragma peephole off`, `static inline int Odd(int n) { return n & 1; }`,
       `bool c = !(!Odd(D)); __asm__ volatile ("vmul.w ..."); D_out = c ? -1.0f : 1.0f;`
     Suspect it wherever retail keeps something redundant that ours merges: two `xori`, a repeated
     `andi 0xff`, a load that could reuse a stored value, a base address not folded into the offset.
     Adding the pragma to an old draft that was tuned without it usually makes it worse: start again
     from the plain form. `build/_hand/me_bulk.py` compiles thousands of small spellings in one file and
     searches the output for a wanted instruction sequence (12,000 in about a second).
195. Hours/minutes split: reuse one variable, `m = t / 60; h = m / 60; m = m % 60;` (003b2650, 1038d140);
     a separate seconds variable moves every register.
196. Batch 36 (2026-12-23), 66 exact:
     - (0013d270) x8 unrolled constant loop that keeps a second loop (`sltiu i,8` main, `sltiu $at,i,16; beqz`, then one by one up to 16; same with 7/15):
       int counter against an unsigned constant, `for (int i = 0; i < 16u; i++) *d++ = *s++;` with `opt_rotateloops on`.
       With an unsigned counter the compiler knows the trip count and drops the remainder loop.
     - (0022cdf0) packet builder where the write pointer really steps (`addiu s1,s1,0x10` before `sd (s1)`, `sw 0(s0)` through a saved q = p + 0xc):
       `#pragma opt_propagation off`, `p += 2;` / `*p = x; p++;` as statements; `*p++ = f()` in one arm costs one instruction order.
     - (20397640) index recomputed every iteration (`sll v1,i,2; addu v1,a0,v1; lw 0x1a8(v1); lw 0x208(v1)`) in one loop while another loop in the same
       function is strength-reduced (so no pragma): accessor with an UNSIGNED index called with the int counter, `E* Get(unsigned i) { return m[i]; }`.
     - (2a1b30; 304aa0 is exact since without a volatile) a global base pointer reloaded for each inline use with nothing stored between: `extern D* volatile D_x;`.
     - (203adb30 family) `xori v0,v0,4; sltiu v0,v0,1; beqz` on a call result: `if ((f(x) == 4) != 0)`.
     - (0040cc20) `sltu a0,zero,v0` scheduled before the inlined destructor's vtable store: a bool/int computed inside the object's block
       and tested outside: `int ok; { Ld l; h = f(&l); ok = h != 0; } if (ok) ...`.
     - (203aee40) order of two pointer/int locals around an inline: open-code the inline once in a block with the locals declared in the wanted order.
     - (002a5d40, 002a5f10, 002a60e0) counted-pointer operator=: a stack `S t(a0)` whose constructor and destructor bodies are written out in the class
       (no nested Rel() call, or `~S` is emitted out of line), then release/assign. Register order a1 s1, a0 s2, r s3, b s4:
       `int b; R* r; S* a0 = (S*)a0_; S* a1 = (S*)a1_;` with `void*` parameters.
     - (203dfd70) `sltu v1,zero,v1; xori v1,v1,1; sltiu v1,v1,1; beqz; ..; beqz v1` : `bool ok = Bit(a) == 1 && a->lo == 0; if (ok)`, Bit returning a bool bitfield.
     - (00239960) a member reloaded in the loop but cached before it: `opt_common_subs off` plus the
       first use kept in a named local, second loop written as guard + do/while.
     - (2038f560) flag bits set through a stack copy with `andi v0,zero,1` : union {bitfields; float; int}, `W u = r->m8; St(&u, false); W o = u; r->m8.i = o.i;`,
       St(W*, bool) setting the three bits. Declaration order of u and o gives the stack slots.
     - (002a6a20) `beqz; move v0,zero; lbu; andi 0x80; xor v0,v0,zero; sltiu v0,1; beqz v0` : inline `if (!t->m11) return false; return (t->m20 & 0x80) == 0;`
       The single `a && b` form drops the `move v0,zero`.
     - (00407500) `daddiu v1,zero,1; .. ; andi v1,v1,0xff; beqz` : `bool ok` set in two arms, tested as `(ok & 0xff) == 0` (`!ok` or an unsigned char cast loses the andi).
     - (2039a3f0) an `else`-shaped arm with an empty then (`beqz a1,X; nop; b Y; nop; X: li a1,0xe`): `if (t != 0) t = t; else t = 0xe;` (final file: `if (t != 0) r = t; else r = 0xe; return r;` in an inline).
     - (2e4790) GNU range cases compile: `case 2 ... 7: case 12:` gives `beq 12; sltiu 2; bnez; sltiu 8; bnez; b` (list the range before the single value).
     - (002b12f0) `volatile` on two struct members fixes argument load order in a call (the plain load before a shift expression).
     - (203a06d0) two nested inlines `GetR(Id(x))` (a switch returning a pointer, then a null check) give `bnez a1; b; move v0,0`; one inline does not.
     - (003a5f40, 00415b50, 003fb170) `if (new) construct` loops: `void* t = new; o = (O*)t; if (t)` with the pragmas of f_0039cee0.cpp; the outer locals' order
       (`int i; int w; int h; l; o; s; k; p; t`) is the only thing left to permute.
     - (20385370) `int o = expr; ptr = (T*)(o + (int)a1 + 0xc)` gives `addu a1,a2,a1` (index first). Same for a table read: `*(int*)((k << 2) + (int)a2 + 0x34)`
       with `int k = a1 - 1000` keeps the subtraction from folding into the offset (002c7390).
     - (002c7390) `bnez a1` straight after an empty-else table read: `r = cond ? tab[i] : r;` instead of `if (cond) r = tab[i];` drops the alignment nop. (203cf240 clamp too.)
     - (203f7ad0) a pointer to a member kept as its own `addiu s1,v0,8`: `E* e = &b->e;` handed to a helper.
     - (00392f30) an `int` inline returning `~x != 0`, tested as `!Done()`, keeps the `sltu`.
     - (002bc960) `e = g->n < 8 ? g->tab[g->n] : 0;` for a bounds-checked load with a zero arm.
     - (00373650) a static-init function is just float globals assigned in ascending address order.
     - (00314fe0) one reused float local for successive products picks the FP registers; `v = v * h` and `v = h * v` give different `mul.s` operand order.
     - (0022eb10) a pointer and an offset both stepped by -4 with a down counter, and the member reloaded each time: do/while with explicit `i--; q -= 4; o -= 4;`
       and `opt_common_subs off`; a callee whose a0 is never set up is called as `int f(...)`: `f();`.
     - (2039abf0) `sqrtf` as the first thing of a block brings alignment nops; `__asm__ volatile ("sqrt.s ...")` inline (as in f_203d3d00.cpp) does not.
197. Shape twins (2026-12-23): compare every open function's opcode skeleton with the matched ones before
     hand-matching. 002649d0 came straight from 002652e0 and 00212780 from 00243c60 by renaming. Twins open that day (all exact since; the nine big ones by one generated template, note 205)
     worth two or more each: 002488f0, 0024bbd0, 0024eeb0, 0025b9d0, 0025ebe0, 00204770, 002586f0 (2,738
     instructions each, only the source array's stride differs: 0x60, 0x30, 0x90, 0xf0) and the pair
     0020fbe0, 00255370 (2,778); 003b2b80/1038d670, 003b1ee0/1038c9d0, 003afb40/1038a620,
     003ace00/103877c0, 003a7680/004165f0, 0026e6c0/00270380, 003249c0/00324bb0.
198. (Superseded by 211: all solved, no pragma, the clamp is inline assembly `i = Lo(i, 0, i < 0);`) Keyframe-search family (nine functions, see 79 and 186): `#pragma opt_propagation off` with
     `opt_strength_reduction off` and `static inline int Max0(int i) { int z = 0; return (i < 0) == 0 ? i : z; }`
     gives retail's `move v1,zero; slt v0,i,zero; movn i,v1,v0` exactly. All that was left is the `b` after it:
     retail fills its delay slot with the `movn`, ours leaves a `nop` (draft build/_hand/me_0021e020.cpp). About
     150,000 spellings and 20 pragma settings never filled it, and the conclusion drawn (a compiler pass, not a source form) was wrong: see 211.
199. Batch 37 findings (2026-12-23, 35 functions). The bnez $zero class and "peephole-off looking" vector code are both solved here:
     - (002649d0) The "constant float stays on the FPU" stores (`lui; mtc1; swc1` x4) and `lwc1; mfc1; nop; qmtc2` both come out with plain stores plus one
       `__asm__ volatile ("qmtc2 %0, $vf5" : : "r"(global_float))` in front; the 4 row copies are 4 member assignments. No pragma. `#pragma peephole off` gives the same
       tail, but makes the code before the first call read the saved copies (s0/s1) instead of a0/a1.
     - (001e6de0) `addiu sp` before the first `addiu v0,a0,0x10` in a leaf: write the FIRST VU block as `__asm__ volatile` too (a CW block there lets the base address float above it).
     - (203cb960) A loaded base pointer that must take the higher register (`lw v1; lw v1; addiu v1` against `addiu v0,sp,0`): `#pragma opt_propagation off` and one named local
       per step (`M* m = p->m0; char* n = m->ma4; char* q = n + 0x10;`). Without it the chain is code-generator temporaries, coloured first (v0).
     - (203cb960) `mul; mul; add` unfused: reuse the x difference, `d = dx; float z = dz; d = d*d + z*z;` (as 203d3d60). `#pragma peephole off` also stops the fusing.
     - (203c6da0, 203c7240, 203c8db0, 203c9c90; 24 functions hold it) `bnez $zero` is SOLVED: `#pragma opt_foldconstants off` (per file). The source is `N* Find(const char* n) { if (n == 0) return m5c;
       if (m58 == 0) return 0; return f_00239960(m58, n); }` called as `Find(0)`; with folding off the compare of the constant argument stays. Exact first try. All 24 retail
       functions with the word 0x1400xxxx: 00272080 00273960 00294500 0029ea00 0029fda0 002a1100 002a2090 002a24f0 002c0b20 002c8e10 00386930 00387680 2038bc70 20394840 2039b5f0
       203c5490 203c6da0 203c7240 203c7c80 203c8460 203c8db0 203c97f0 203c9c90 203ca680.
     - The compiler accepts many more `opt_*` pragmas than the docs use (names are in its string table: opt_foldconstants, opt_optimizecontrolflow, opt_rebuildconditionals, opt_treetransformation,
       opt_unpromotetypes, opt_scalarizebitfields, opt_pulloutconstants, opt_moveinvariantsinaddressexpr, opt_addtogetherconstantpartsoftreeexpressions, ...). Worth a sweep on other stuck classes.
     - (203c97f0, 203c8460) A GCC `__asm__ volatile` block ANYWHERE in the function also changes code far from it: the delay-slot filler no longer pulls the first instruction of the
       fall-through block into a `beq`/`bne` slot (retail `beq a0,v1,L; nop; li v1,1`), and stack-address temporaries are not hoisted. When the only leftover is such an unfilled slot,
       turn the CW `asm {}` block into the volatile form before trying anything else (4 and 55 lines off to 0).
     - (00386930) Two argument loads that tie (`lw t1,4(s4); lw t0,(s4)`, ours reversed): make both parameters `unsigned` in the callee and pass the values through an inline wrapper with int
       parameters (`Snd(id, a->m0, a->m4)`); the inline's right-to-left evaluation gives the reversed order. Plain locals `y` then `x` under opt_propagation off do the same.
     - (002649d0, 001bb1c0, 001ba4c0) RULE: a GCC `__asm__ volatile` switches the peephole pass off for ITS OWN BASIC BLOCK only. In retail that shows as `lbu; andi 0xff; andi 1` in the
       block holding vector code but a plain `lbu; andi 0x40` in the next one, and `lwc1; mfc1; nop; qmtc2` / `lui; mtc1; swc1` next to vector code but `sw` elsewhere. So a mix of merged and
       unmerged code in one function = no pragma, all vector pieces (including qmtc2) written as volatile GCC asm. Only a function unmerged everywhere needs `#pragma peephole off`.
     - (001b6990) A GCC `__asm__ volatile` EARLIER in the function also stops the constant folding of bitfield stores after it: retail `addiu 1; andi 1; sll 4` (unfolded) for `b4 = 1` means that
       the vector piece before it is volatile; a CW `asm {}` there gives the folded `daddiu 0x10`. Register of a pointer operand: naming both pointers right before the asm (`d` declared first,
       assigned last) recoloured 20 lines at once.
     - (001b75b0) Second pointer argument set up before the first (`addiu a1,s0,16; jal; addiu a0,s1,16` / a2,a3,a0,a1): `#pragma opt_propagation off` AND named locals in that order
       (`V* q = &b->m10; V* p = &a->m10; return f(p, a, q, b);`); either alone does nothing. The same pragma + `BF* q = &b->b;` before the `||` test keeps `addiu a0,s0,12; lbu a0,(a0)`.
     - (203b10c0) A `case 1:` compare constant sitting in an argument register (`addiu a2,0,1; lbu v0; beq v0,a2`) belongs to a local that is assigned 1 again later and passed as that argument:
       `int k = 1; switch (x) { case 0: ... k = 1; o->v08(4, k, 0, k); ...`. The switch constant then shares k's register.
     - (002992d0) Register order of two address operands (`lw v1,..; addiu v0,sp,48; addiu v1,v1,16`): give the loaded base and the final pointer the SAME variable, with the other pointer assigned
       in between: `Ob* v = a->m10; float* q = d; v = (Ob*)&v->m10; asm(v, q)`. This also fixed the order of an unrelated `lwc1`/`mtc1` pair after the asm.
     - (002992d0) Unfilled slots / plain ternary branches all over a function but filled slots around the VU block: the volatile piece is another one, here `abs.s` as
       `__asm__ volatile ("abs.s %0, %1" : "=f"(r) : "f"(x))` instead of `__s_abs`.
     - (0022f350) Constant/converted-int product coloured the wrong way round (retail `mul.s f2,f2,f3`, f2 = 0.5, f3 = cvt; ours swapped): hide the product in an inline with a FLOAT parameter,
       `static inline float Hf(float a) { return 0.5f * a; }` called `Hf((float)n)`. An int parameter does not do it. Then `float y = K - Hf(..); y = y + k;` for the add operand order.
     - (0022f350) Retail branch to an unconditional branch (`bnez v1,L; ...; L: b end; nop`): the taken arm holds a coalesced pointer copy. Write `if (..) { ..; r = s; } else { r = s; .. } a->m = r;`.
     - (203b7170) `sltu at,0,v0; beqz at` for "count > 0" = an inline with an index PARAMETER: `Ow* At(unsigned i) { if (i < (unsigned)m314) return m0[i]; return 0; }` called `At(0)`
       (a local `i = 0`, or `Size() > 0`, folds or keeps a register). A dead second copy of a returned vector = one more by-value wrapper around the inline.
     - (00385cb0) `slti at,v0,K+1; bnez at` = the test is written with `>`: `if (k > 0x78)`. `>=` / `!(k < 0x79)` gives `slti v1`. (Same for `sltiu at` / `slt at`.)
     - (002a7dc0) Stack slots of inline temporaries: one more inline wrapper level (`#pragma always_inline on`, `V Add2(const V* a, const V& b) { return Add(a, &b); }`) puts the result temp BELOW a temp of
       a one-level inline. A dead `addiu v0,sp,N` = an empty inline taking the address: `static inline void Nop(const void* v) { const void* p = v; }`.
     - (001f38b0) A C load into the register that `cfc2.i v0,vi2` then overwrites = a tied in/out operand: `int k = tbl[j]; __asm__ volatile ("cfc2.i %0, $vi2" : "=r"(k) : "0"(k));`. With the VU pieces as volatile
       GCC asm no `opt_common_subs off` is needed. Load order of a two-pointer test: `int c; X* o = a0->m4080; c = a0->mc; void* x = o->m94;`.
     - (001e9ef0) PS2 `mula.s / madd.s / adda.s / madd.s` is plain `x*x + y*y + z*z + w*w` (no pragma). FP constants kept in f20/f21 across calls = local floats under `#pragma opt_propagation off`, assigned AFTER the
       dot product; their declaration order picks the registers (first declared = f21).
     - (203cba20) `r % 10` and `r / 10` in one argument of a virtual call: `O* oo; int id = (unsigned char)(r % 10 + 25) + 50 * (unsigned char)(r / 10); oo = a0->m0; ((PV*)oo->m70)->v76(id, 0);` - naming the id
       lets `li 10` fill the slot of the branch before it, and naming the object load after it puts that load ahead of the `div`.
     - (002a7b80) Two registers swapped between a loaded pointer and a neighbouring address chain: do NOT name the pointer; write the load twice (`if (!r->m5c) o->q = 0; else o->q = r->m5c->m20.q;`) so it becomes a CSE
       temporary, which is coloured before the chain. A named `N* n` always got the second register (10 variants). Also: `if ((i < 0xc4) == 0) return 0;` for `sltiu v0; bnez v0`; a dead lookup call whose branches remain =
       the inline's result assigned to an unused local; `lwc1 (v0)` through `addiu v0,sp,N` = a named `const float* x = &p.f[0]`.
     - (002091c0) DMA kick inline: one int variable reused for the scratchpad base and then for 0xf0000000 gives the late `lui a3,0xf000`; two separately named values (`int m = n * 4; ... int q = m + 1;`) instead of
       `q++` fix the remaining register numbering. Rest is the twin of 00208f40.
     - (001fffd0) 64-bit bitset word address, base first and index second in retail's registers: integer arithmetic `(unsigned long*)((int)b->m8 + ((unsigned)idx >> 6) * 8)`; `&b->m8[idx >> 6]` swaps v1/a0. Loop
       test at the top (`slt at,0,n`) = `#pragma opt_rotateloops on`.
     - (0028ae60) Was "21 off": all VU pieces as volatile GCC asm gives the two extra nops; the x component's register order = ONLY that component through a named left operand
       (`float ax = d.x; d.x = ax + s.x;`), y and z stay plain `d.y = d.y + s.y`.
200. (0026e6c0) `t == 10 || t == 1 || t == 9 || t == 0 || t == 8` is folded into range tests; `!(t != 1)` and `!t` for some terms keeps
     the five compares apart and in order. (003249c0) `sltu at,zero,n; beqz` = the zero is a named unsigned local (`unsigned z = 0; if (z < n)`)
     under `opt_lifetimes off`; two swapped registers = write `a0->mc` out at each use instead of a local. (003ace00) An UNSIGNED index
     parameter stops strength reduction of a table lookup.
201. (003ace00, 103877c0) A loop pointer that sits in a HIGH s-register in the first loop and in the lowest one in later loops is one
     function-level variable reused by all of them: lifetime splitting turns its later ranges into temporaries, which are coloured
     first. Here `Slot* s; int i2; int j2; int i3; int j3; int i4; int j4;` (one s, separate counters, s declared before the first
     loop's counters, each i before its j). To find such a mix, score each loop separately and enumerate which loops share which variable.
     An id that must keep its declared register: fill it through a reference parameter (`Id5(i, id)`); a returned value replaces the local.
202. (003a7680, 004165f0; 365 instructions) Big scalar function with 2D distances. (a) A volatile asm `sqrt.s` inline is what keeps the
     small vectors in memory and stops strength reduction (`i << 4` redone at each use); with `sqrtf` everything moves to registers. (b) Its
     block has no peephole pass, so an unsigned short radius must be cast plainly, `(float)t.m6`; through `(unsigned)` it leaves an
     `andi 0xffff`, and an int local or parameter leaves `dsll32; dsra32`. (c) An inline setter evaluates its arguments right to left:
     declare it `Set(V2* p, short y, short x)` when retail reads x first. (d) A distance fused into `mula.s; madd.s` or left as
     `mul; mul; add` depends on how the differences are formed: plain `a.x - b.x` against an inline `Dl(const float*, const float*)`.
     (e) Two pairs in the same two float registers are two function-level floats reused. (f) A lookup whose result looks dead may be the
     next call's argument: check a1..a3 at the call. Use `build/_hand/me_align.py` for functions this size; match.py's side-by-side
     columns shift after the first inserted line.
203. Loop entry block at the function end, short form (`b end; i = 0 ... end: s1 = &tbl; b test; s0 = s1`;
     003afb40, 1038a620): something in the loop body must be left for a late pass to hoist.
     - A masking inline called with a *variable* holding the constant does it: `unsigned v = 0x80000000;`
       before the loop, `Mark(e, v)` inside, with `m = v & 0x80000000; mc &= 0x7fffffff; n = m; mc |= n`.
       A literal argument does not (the mask folds too early).
     - An address used by two loops: declare `int* q;`, assign `q = tb.v;` *inside* the first loop's body,
       and use `q[i]` in the second. Assigned before the loop, it is emitted there (4 lines off).
     - `do { if (x) break; n++; } while (n < 4);` for a counting loop with no preheader branch.
     - Test for the layout with a small function first (`build/_hand/me_go6.py`): the overall diff count hides it.
204. Save-data pair (003b1ee0, 003b2b80 and twins 1038c9d0, 1038d670):
     - A field read *and* a whole-struct copy that share one load: go through one reference and call the operator on it,
       `const St& r = *s; int hp = r.m0; dst.operator=(r);`. With `dst = *s` (or `dst = r`) the field is loaded twice.
     - Local pointer one s-register *above* `a0`: test the member, then read it: `if (a0->m4 == 0) return; Save* s = a0->m4;`.
       `Save* s = a0->m4; if (s == 0) return;` puts it below `a0`.
     - Constant loop unrolled by 8 that keeps its remainder loop (16 -> 8 + 8, 32 -> 24 + 8): int counter, unsigned limit (`i < 16u`),
       own `int i` per loop, `opt_rotateloops on` (see 0013d270).
     - Two bounds-checked slot helpers read the global themselves (free inline, not a member of the global's class) when retail reloads it
       after the index test.
205. Particle trail builders (002488f0 and eight stride variants, 2,738 / 2,778 instructions, 3.8% of all code): write one loop template,
     generate the 24 copies (mode x flag x colour case) from a script, and tune switches on the generator (`build/_hand/me_fam*.py`).
     - Loop header, typed `V` union and pragmas come from the solved 00204030 family.
     - Each quad copy goes through pointer locals: `{ V* d1 = &h->v1; V* s1 = &p->v1; d1->q = s1->q; o->v0.q = d1->q; }`.
     - Declaration order picks the registers and assignment order picks the code order: `V* d1; Hs* nn; V* s1;` then
       `d1 = ..; s1 = ..; nn = ..;`. When registers are swapped but the code order is right, vary only the declarations.
     - Fade: `x = f; x -= a * (float)j; max.s x, x, z` in the loop, `x = f - a; max.s x, x, z` for the last vertex.
     - Two statements in swapped order in one loop of 24 is normal: give each copy its own override.
     - Stride variants differ in one pad size (0x30, 0x60, 0x90, 0xb0, 0xf0, 0x120, 0x140, 0x170). Read it from the `pref` offset.
206. Particle update with its bytecode interpreter (002138f0, 002654e0; 1,361 / 1,359 instructions). First VU random-number code:
     - `static inline float Rnd() { float r; __asm__ volatile ("vrnext.x $vf31, $R\n\tqmfc2.i %0, $vf31" : "=r"(r)); return r - 1.0f; }`.
       It must be `qmfc2.i` (interlocked); the listing prints both forms the same way. Spread: `d->x += s->x * Rnd() - 0.5f * s->x;`.
     - The assembler's operand order for `vadda` without broadcast is swapped in the listing: compare the raw word.
     - No string joining in asm statements (`"lqc2 $vf" #r`): expand register numbers in the generator.
     - A byte read into an `int` local has no `andi`; into `unsigned char` it gets one before each use as an index or compare.
     - `d = &p->v30; J3(d, arg);` (named pointer passed to the inline) keeps the base in a register; `J3(&p->v30, arg)` folds the offset.
     - Load order of a float compare: name the value loaded first (`float lim = p->m134; if (!(x < lim))`).
     - Local structs that sit above later ones on the stack are declared first, at the top of the loop body.
     - Null-checked `+0x140` on a non-null pointer = cast to a second base class (`struct P : Pb, Tl`). In 002654e0 the array element is
       only the first base (stride 0x140), so retail writes those fields into the next element: a bug in the game, kept.
207. Three more particle pairs (002154c0/00254bf0, 002631a0/002639b0, 00264ba0/002642a0), all cut down from note 206:
     - One local register differs because of a shared `1`: when a `case 1:` body builds a bit mask, the mask is built in steps:
       `unsigned int k = i >> 6; unsigned int s = i & 0x3f; unsigned long m = 1; m = ~(m << s); b->m8[k] &= m;`. The other cases use the plain form.
     - The same float constant loaded once per store (`lui 0x437f` four times): it came from an inline returning it (`c.x = F255();`).
     - `qmtc2` of a global as plain `__asm__` floats up past other loads; `__asm__ volatile` keeps its place and gives the padding nop.
     - A counter used in two branches is two variables (`int cnt` inside each branch), or every register after it shifts by one.
     - Two loads through the same pointer field that are not merged: `count = a0->ma0->m0; mode = a0->ma0->m3;`, the later-used one first.
     - Switch bodies in memory order 1,3,2,5,6 with tests 6,5,2,3,1: write the cases in memory order.
208. GS packet builders (0027c920 solved; 0027d250, 0027d5d0, 0027ce00, 0027d970, 0027e3a0 drafted here, all exact since: notes 213, 239, 240, 241) and the
     bitfield constructor 001ff570:
     - 0027c920: `opt_lifetimes off` + `opt_rotateloops on`, `p[0] = v; p[1] = tag; p += 2;`, but the last step before the send is
       `p = (unsigned long*)((int)p + 0x10);` (gives `addiu v0,v0,0x10; move a1,v0`). With `p += 2` it folds into `addiu a1,v0,0x10`.
     - Two halves of one word evaluated left to right need an inline: `int Uv(int u, int v) { int a = ..; int b = ..; return a | b; }`.
     - 0027d250 / 0027d5d0: s-registers are right only with ONE pointer variable and `opt_lifetimes` left on (14 lines left), but then
       the last pointer step folds. Solved in note 213: a separate pointer variable for each packet, with `opt_lifetimes off`.
     - 0027ce00 / 0027d970: every instruction is right, only register numbers differ. Both exact since, notes 240 and 241.
     - 001ff570: one `Q t;` reused for all vector constants, filled by an inline and copied as `__int128` (addresses of t stay in registers).
209. Static initialisers that fill tables of pointers to member functions (00379220: 48 entries, 00373c60: 75, 00374fe0: 256; 5,754
     instructions together). Each is `T[i] = Ci;` for every entry, with `struct V { float f[3]; }` (three named floats do not match),
     one extern array for the destination and one extern constant per source, 16 bytes apart. The first entry copies with ld + lwc1, the rest
     with three lwc1: the compiler does that by itself from the alignment. `build/_hand/me_tab2.py` traces (source, destination) pairs;
     `me_tab3.py` generates the file. Tell-tale: no branches, no calls, a third of the instructions are lwc1/swc1.
210. Packed rotation keys (001df0e0, 001df370, 001dfa70, 001dfd60). A `movz`/`movn` clamp with a redundant `andi 0xff` on its flag is
     hand-written: `static inline int Hi(int v, int m, bool c) { __asm__ volatile ("movz %0, %1, %2" : "+r"(v) : "r"(m), "r"(c)); return v; }`.
     - Tell-tale: everything after the first such statement in the block keeps its redundant `andi 0xff` and `dsll32/dsra32 0x18` (no peephole
       in that block, notes 189/199), while code before it and in later blocks is clean. The same goes after an asm `sqrt.s`.
       `#pragma peephole off` restores the extensions but loses compiler-made movz, so it is the wrong lever here.
     - 24-bit value: fields are `signed char`, stored with plain casts, read back as `c`, `*(unsigned char*)&b`, `*(unsigned char*)&a` into ints.
     - 001df0e0 is one nested expression, `*out = Sub(last.G(), first.G())`: unnamed temporaries get ascending stack slots in creation order, named
       locals descending. Needs `#pragma always_inline on`. `Q operator=` returning by value leaves a dead lq/sq at the end.
     - A constant and the converted value with swapped float registers: convert outside the decoder (`(float)I()` with I() returning int).
211. Keyframe search family, solved (0021e020, 001d3cf0, 001d4aa0, 001d8700, 001d8a00, 001ddaf0, 00218060, 0021dd70, 0021e270, 00231cf0). The
     `move v1,zero; slt v0,t0,zero; b test; movn t0,v1,v0` that notes 79/186 and argorder.md section D treat as a compiler-made conditional move
     is the asm clamp of note 210: `i = Lo(i, 0, i < 0);`. No pragma. Zero sits in a register because it is an asm input, and the movn fills
     the delay slot because it is an ordinary instruction. Loop: `{ int j; while ((j = i + 1) < n && !(f0 < a0->e[j].T())) i++; }`.
     - For 8-, 16- and 48-byte short/float keys the time is read through a member getter `float T() const`; a plain field swaps v0 and v1.
     - `i = a0->cur; n = a0->n;` in that order (the other order swaps the two lh).
     - Before blaming the compiler for a movz/movn, try the asm helper. About 40 open functions contained one when this was found (SDK library code not counted).
212. Texture cache (0026c1c0 lookup, 0020de40 allocator). `struct Cache { int m0, m4; Blk b[256]; Ent e[256]; unsigned char next[256], prev[256]; ..;
     short slot[0x140]; unsigned char m28f0; }`: Blk at 8 is {key, off, size, up, down, state, frame}, Ent at 0x1008 is {id, obj, TEX0}. Its helpers in the same
     range (0020da50, 0020dbd0, 0020dd60) use the same struct.
     - `addu rX, index, base` everywhere = member arrays of a real struct; pointer arithmetic gives `base, index`, even written the other way round.
     - Stepwise value: `c = o->m2c; c -= 2;` reuses the loaded register, `c = o->m2c - 2` does not.
     - A switch default that jumps to a block holding only `b end`: one inline doing `if (flag) { switch (..) { cases return; } return w; } return w;`.
       The cases leave directly, the default goes through the first `return w`.
     - The bare `movn` between two constants (00304850, 00406510) and `flag ? K : 0` (0023a480, 0022aaf0) are compiler-made; only clamps are asm.
213. **GS packet builders** (0027d250, 0027d5d0): `#pragma opt_lifetimes off` + `#pragma opt_rotateloops on`; a separate pointer variable for each packet
     (`p` for the first, `r` for the second); parameters taken as `int a0_, int a1_` and copied through casts into locals, declared in the order that colours them
     before the pointer (`unsigned long* p; int i; long h; unsigned long* r; S* a0; void* a1; int n;`); last step before a send is
     `p = (unsigned long*)((int)p + 0x10);` or `p += 2`.
     - (Solved later, notes 240 and 241: the rounding helper returns `int` and the caller widens it; before that no order could work.) 0027ce00 and 0027d970 share a vertex block where only the colouring is left. `X0 |= ..; X3 |= ..;` scores lower but is wrong: retail keeps
       the packed value and the plain X in different registers. About 2,900 orders of declarations and statements did not solve it.
214. **Re-sweep old drafts with pragmas.** A draft written before its fault was understood can be one pragma away: 0038a010 = `opt_loop_invariants off`,
     003a2400 = `opt_propagation off`, 001e9b60 = `opt_common_subs off` + `peephole off`. All single pragmas, pairs and triples were run over every saved
     draft on 12-23 (`build/_hand/me_near.py`, `me_near2.py`, `me_near3.py`), so only new drafts need it.
     - One line flagged although both sides print the same `move`: the opcode differs (addu against daddu). `__asm__ volatile ("move %0, $0" : "=r"(x));`
       gives the addu form that hand-written code has.
215. **Batch 38** (35 exact of 70; per-function findings from the agent):
     - (002a2090) Unfilled branch slots all over a function that has no vector code: the volatile piece is `sqrt.s`, written in place: `__asm__ volatile ("sqrt.s %0, %0" : "+f"(x)); return x;`
       (`"=f"/"f"` gives a different destination register). It also stops `addiu s1,e,0xc` (a pointer to a bitfield sub-struct) and chained member addresses (`+0x90; +0x40; +0x30`, one named pointer per level) being folded.
     - (002a2090) FP registers of `-d - m + q` (retail loads m into f1, q into f3, sum into f1): pass both operands of the last add through `static inline float Ad(float a, float b) { return a + b; }`. Locals do not do it (11 forms).
     - (002a1100) Saved-register order that one declaration order cannot reach: give EVERY int/pointer local its own function-scope declaration (loop counters, the object pointer used in one block, the second
       call's result `r` apart from the found index `k`), then search the order automatically (hill climb: move one declaration at a time, accept equal or better aligned diff, about 2,000 compiles = 1 minute).
       A void* parameter with a typed copy among the locals takes part in the order. `rsqrt.s` = `__asm__ volatile ("rsqrt.s %0, %1, %0" : "+f"(b) : "f"(a))`.
     - (002a1100) three address registers at an inline VU block (`m`, `v`, `o`, with v == o computed twice): name all three inside the inline and permute both declarations and assignments; retail order here
       `const M4* m; const V* v; V* o; m = m_; v = v_; o = o_;`.
     - (002a24f0) `lwc1; swc1 (tmp); mov.s; swc1 (local)` for a 4-byte bitfield word = a union with a float member returned by value from a member (`A8 Ga() { return m8; }`; a local inside adds a third copy); the store back
       `lwc1; swc1 tmp; lw; sw` = `static inline void SetA(M* m, A8 v) { m->m8.i = v.i; }`.
     - (002a24f0) `if (g->x == a->id) .. else if (g->x == b->id)`: put the compare in an inline with an int id (`static inline bool Is(int id) { return D->m830 == id; }`); the re-used global field then takes v0 and the ids a0/v1.
       Written out, all three were rotated (16 forms and declaration orders).
     - (002a24f0) `x | (b << 9) | (c << 10)` with the c part computed first: name both pieces, `int q5 = b; int q8 = c << 10; f(.., q8 | (part | (q5 << 9)))`.
     - (002a24f0) angle kept in f21 through `fmod` and `+ 2pi`: two statements, `ang = Ang(&v); ang = Norm(ang);`.
     - (2038bc70) The whole quaternion-to-matrix body is that of 2038c3e0 / 203abed0 with every V local declared up front in slot order. New pieces: `V m_[4];` plus `V* p = m_; do { p++; } while (p != m_ + 4);` is the empty
       constructor loop at a chosen place; 4-row copy with a self test = `if ((void*)d != (void*)s) for (..) { V* a; const V* b; b = &s->r[i]; a = &d->r[i]; *a = *b; }` (second pointer assigned first);
       the frame 0x10 too big at the top = `V u; V* pu = &u;` as first local.
     - (0029ea00) Exact on the third compile from known pieces. `lbu g; bnez; nop; mtc1 zero; b; nop; nop; L: lwc1` = `if (g == 0) return 0.0f; return D;` in an inline (the `?:` form drops the nops).
       `lq t; sq o; sq d` with d a dead slot above t = `V d; V t; f(&t, b); *(volatile __int128*)&d = *(__int128*)o = *(__int128*)&t;`. Passing the pointer local that the VU block used (`V* p = &v; .. f(x, p)`) keeps it in a1.
     - (203ca680) `lw v1,0x14(a0); sll v0,i,2; addu v0,v1,v0; lw a0,0(v0); beqz` in a loop with the base re-read each time and no preheader copy = `E* q = *(E**)((int)a0->m14 + i * 4);` or an unsigned index accessor; plain `m14[i]`
       swaps the addu operands and hoists. Pointers feeding a VU block and wrongly swapped (v1/a0) = declare them in the opposite order as named locals before the call to the asm inline.
     - (20394840) 418 instructions, 3 rounds. `mtc1 zero,f1; c.olt.s f1,f0; swc1 f1` clamp = `float z; float y; y = d.y; z = 0.0f; if (z < y) d.y = z;` (z declared first gets the HIGHER register).
       Rule for VU operand registers: the locals fed to the asm take v0, v1, a0, .. from the LAST declared to the first, whatever the order of the assignments (which sets the order of the addiu's).
     - (002c8e10) Yaw test with a flag. `beqz a0,L; nop; b E; nop; L: neg.s; nop; E: abs.s f21,f21; c.ole.s` = `d = s ? d : -d;` followed by `__asm__ volatile ("abs.s %0, %0" : "+f"(d))` in an inline: `__s_abs` lets the
       scheduler pull the abs into the delay slot of `b` (abs appears twice). Values that keep one f20..f23 register over several assignments (`dst = ..; dst -= ang; dst = fmod(dst)`) = `#pragma opt_lifetimes off` with the wrap
       written as a macro on the variable. A 64-bit packed record is `unsigned long long id:16, sub:8, id2:16, sub2:8` then `unsigned short` fields; `ld; dsll 0x18; dsrl32 0x10; dsll32 0; dsra32 0` is the 16-bit field at bit 24.
       A field re-read after `if (e->kind == 0 || ..)` = read it the second time through another struct type at the byte. `move s1, v0` after a Find() inline = pass the result through a cast to int (`(N*)(int)o->Find(0)`).
     - (00272080) here f_00220290's prototype is `(int, int, float, int)`, not `(int, int, int, float)` (three other exact files declare it the second way: the registers are the same, only the load order tells). Tell: after `move a1`, one call site has `mov.s f12` BEFORE the jal and `li a2` in the slot, another the reverse; a float parameter placed
       earlier in the prototype fits both. Try the float at every position of a prototype before anything else. Existing sources of this callee may be worth re-testing with it.
       `lw a1; move a3; lw a2; lw a0,global` = the second parameter unsigned and the field int (rule A1). `beqz; addiu s3,a0,4 (slot); lbu 5(s3)` = take the pointer before the `if`, otherwise the address folds to 9(a0).
       The dead branch with a string default: `if (n == 0) return f(m, "default"); return f(m, n);` called with 0.
     - (00387680) 514 instructions. `andi v0,s0,0xff; beqz` on a flag built with `daddiu s0,1` = an inline returning `unsigned char` tested with `!= 0`. An inline used as an argument of another inline gets the lower stack slot; put its value in a
       local first (`float q = RotY(x); Rot(&v, q);`) to get the slot in source order. `lh a0; lh v1; or` = both shorts read into ints first, `if (ox | oz)`. Distance with one register for dx and the root: `x = x*x + z*z; x = Sq(x); return x;`.
     - (203c5490, 7 off here, exact since: the call in `case 1` lacked its argument, `f_003cec20(1)`, note 268) Only the switch head was left: retail `lbu v1; .. li a0,1; beq v1,a0` with the 1 reused by `m12 = 1` in case 0, ours puts the state in a1 and the 1 in v1 (same cause at 002d4770).
       Useful: `li v0,4; L: sb zero,0(v1); addiu v0,-1; addiu v1,1; nop; nop; bnez` behind a `beqz v1` = `unsigned char kb[4] = {0};` declared at that point. `addu a2,v0,s0` with the product first = pointer arithmetic:
       `(int)((char*)(x * 10000) + id)`. A volatile `abs.s` in the function also stops the reuse of `&a0->m[i]` across calls. `addu v0,v0,s5` (index first) for a member array at a non-zero offset is plain `a0->m24[i]`.
     - (002c0b20) `li v0,1 / c.ole.s x,0 / bc1f / move v0,zero / L: mtc1 zero,f0 / andi v1,v0,0xff` (the andi sits after the next statement's `mtc1`) = `unsigned char p = d2 > 0.0f; unsigned char q = d1 > 0.0f;` (the final source has `bool` for both) written directly, not through an inline helper: an inline's return adds a block end that keeps the andi in front of the mtc1.
       `lui/li a2,10` in the delay slot of `beqz w` in front of the call = `int k = 10;` declared before the test. `andi v0,v0,0xff` after a call whose prototype returns int = `(unsigned char)f(..)`.
     - (001d7b40) Function writing its result through a first param that lives in memory (`sw a0,0xc(sp)`, `addiu a0,sp,0xc; lw a1,0xc(sp); sq; lw v1,(a0)` with the dead load): `void f(Q* volatile out, ..)` with `{ Q* o; Q* volatile* p = &out; o = out; o->q = q.q; *p; }` (from 001b92f0).
       Loop count in the lowest register (a0) = the bound written in the loop condition (`i < a1->m1c`) and hoisted, not a local.
     - (0026b1c0) GIF packet `q->a = ..; q->u.b = ..; q++;` with an `addiu v0,v0,0x10` per entry = `opt_propagation off`. Two equal 64-bit constants must not become one IRO temporary (it is coloured last, s0):
       store one of them through an `unsigned long` lvalue and the other through `long`. They still share one register, but the value is numbered like a code generator constant.
     - (0026a630) same function family as 0026a1b0: `int t = n->kind;` in front of the id test and `short k = t;` inside; Mem() as one `?:` expression (an if/else inline leaves alignment nops).
     - (203e7a90) Fixed-array query object: `for (int i = 0; i < q.N(); i++)` with `N() { return 0 <= idx ? idx : 0; }`, `At(unsigned i) { if (i < idx) return buf[i]; return 0; }`. `x->ma4->a` / `x->ma4->b` written twice (no local for ma4) gives the retail numbering.
     - (002175f0) Transpose inline: the destination address in a named local (`M4* d = &b->m150; Tr(&b->m90, d);`) comes first and in t8.
     - (002a54d0) circle/segment: `opt_lifetimes off` with the centre and the hit point in the same variables, `bool k = true; return k;` for `daddiu v0,1`.
     - (2038f8f0) distance argument in f14: `static inline float Dst(const V* a, const V* b) { float x = a->x - b->x; float z = ..; x = x * x + z * z; return Sq(x); }`. `addiu a1,sp,..` before `addiu a0,sp,..` = second parameter
       declared `unsigned` and called with `(int)&r` (rule A1). Global manager in a local (`G* g = D_0037fe88; Tb* tb = g->m30;`) removes the second lui/lw.
     - (002a75e0) `paddub v0,v0,zero` between two sq of one value = the 128-bit move intrinsic `__asm__("paddub %0,%1,$0" : "=r"(u) : "r"(t))` (NOT volatile) with `#pragma opt_propagation off`. It is also the cure for
       s-registers handed out in the opposite order (a0 in s1, loop counter in s3 where retail has a0 s3 .. counter s0): no declaration order, pragma or class form changed that, a GCC asm in the function did at once.
     - (203c89b0) `opt_rotateloops on` + `opt_common_subs off`; y rotation inline that takes `float* x, float* z`, reads both into locals before the sin/cos call, and declares `float s = o.w, c = o.z;` in that order. The z member goes through a local
       pointer (`float* pz = &q.z; *pz = nr;`), w stays direct. `declared n, i, e` = e s1, i s2, n s3.
     - (00218240, 00218920) VU loops with `lbu; andi 0xff` and unfolded addresses: write every VU piece as GCC `__asm__ volatile` (note: it switches the peephole off in its block, that IS the extra andi), abs.s and pinteh as
       non-volatile GCC asm inlines. A constant loaded into an FP register and never used (`mtc1 v1,f0`, 0.25f) = the initial value of the float that later holds the abs difference, kept with `opt_dead_assignments off`.
       Loop entered by a jump into its tail: `while (d = .., idx = .., Kick(..), 1) { ..; if (i == n) break; }`. The last 20 registers came from searching statement order of the initialisers together with declaration order.
     - (002bedc0) `mtc1 zero,f0; swc1 f0` for a plain `v.y = 0.0f` = the block has the peephole off: its abs.s is a VOLATILE GCC asm. With abs volatile, length asm volatile, `*(volatile int*)&a1` for the homed parameter
       (`sw a1,0x4c(sp); lw v0,0x4c(sp)`), `c ? f(x, z) : f(x, y)` with `0.0f != z`, and `S* o = a0;` (this in s0) it is exact. `mov.s f4` / `sqrt.s f4,f4` = root and discriminant are one variable.
     - (00269f60) colour pack loops: all VU/MMI as GCC volatile asm. The assembler parser refuses `pextlb`/`ppach` followed by another line in the same string ("illegal operand"): give each of
       pextlb, ppach, ppacb its own `__asm__` statement (`$t0` carries the value). Pack result in t0 / address in a3 = inline `{ int r; int* p; p = d + i; r = Pack(); *p = r; }` with r declared before p.
     - (001ec7a0) VU skinning loop, `vcallms 832`: small volatile inlines Ld/Go/Wt/Ou, `lw a2,4(a1)` in front of `pref` = `va = a1->m4;` written before the pref statement; `pref 0,0x40(%0)` needs its offset inside the asm string.
     - (001b3b00) constructor: `sb a1` with a1 = 1 right before a call = the callee takes 1 as second argument (check the callee's own first lines). Clear loops need `opt_rotateloops on`.
     - (203bebf0) vector pipeline `Len(SetY(Sub(p, q), y))` with every intermediate copied on the stack: V with lq/sq copy constructor and `operator=` through `Set(&o.q)`, inlines `V r; r = a; ..; return V(r);`, results of
       struct-returning calls taken with `As(&p, &(const V&)f(a))` (gives `addiu v0,sp,..; lq v0,0(v0)`), `opt_propagation off`. FP order of the length: only y and z in locals, `return Sq(p.x * p.x + y * y + z * z)`, and
       `Sq` with separate operands (`"=f"(r) : "f"(x)`) when retail has sqrt.s fd != ft.
     - (001ef230, 0026cdb0) `addiu a2,a2,2` in place on the loaded count = `nx += 2;` before the index expression; ix computed before iz. 
     - (001c4ab0) GS packet writer: `*p++ = value` on `unsigned long*`, giftag nibble as a bitfield byte (`lo : 4`) after `*p = 0`; struct-by-value 4x4 of __int128 with user copy constructor and by-value operator= gives the double sq.
     - (001eb280, 001e63e0) matrix class whose `operator[]` returns `float*` (`float* operator[](int i) { return r[i].f; }`), indexed `m[i][j]`: gives the separate `addiu base,obj,off; addu; lwc1 0(x)` address and the right registers.
       A row struct with its own `operator[]` or a plain 2D array gives the same instructions with other registers or folded offsets. `(float)(unsigned)(a == b)` = xor/sltiu + bltz conversion. A dead loop variable and a later one share a register when the source reuses the variable.
     - (001e63e0) `bool Eq(a,b) { if (a == b) return true; else return false; }` keeps the unthreaded `bne; daddiu v1,zero,1; b; move v1,zero; bnez v1`; `Sc(x, 1.0f)` as an inline (`return x * s;`) keeps the multiplication by one.
     - (001b4e20) frame larger than ours by N*0x10 with nothing using the extra slots: plain unused locals are dropped, but `V u0; V u1; V u2; V* w = &u0; w = &u1; w = &u2;` (or a use under `if (0)`) keeps them. First declared = top of the frame.
       `beq v1,1,body; b past` = `switch (x) { case 1: ..; break; }`. Camera update family: V(x, y, z, 1.0f) constructor, `b = Sub(b, a)`, M with by-value operator=.
     - (001c4610, 001c41d0, never exact, proven equal in equivalent/; the dead loads are explained in note 370) everything but the 8-instruction head is reproduced: globals of the loop in locals before it, `v > 0xffff` (not `>= 0x10000`) for `lui at,1; slt at`, float bits through a union-returning inline and `Two(int a, int b)`
       = `((long)a & 0xffffffffL) | ((long)b << 32)`. The head keeps `addiu a0,v1,0x3c60` and two dead `lh`; volatile shorts give the two loads but fold the base.
     - (0026d2b0) `add.s` chain into one register with a separate `mul.s; sub.s` (no madd) = accumulating statements `t = a[i-1]; t += a[i+1]; ..; t -= 4.0f * a[i];` (no `fp_contract off` needed, the exact source has none). `V* d` declared outside the inner loop and reused after it keeps the same register.
       `x++` before a volatile asm inside `for (..;..;)` puts the addiu ahead of the asm. Final colours: exhaustive order of the 5 declarations x the order of the two dimension loads.
     - (002619f0 / 00261f40, 14 off here, exact since; the reading in this entry is WRONG, see note 225: the pointer is an argument of a virtual call whose prototype was too short) a pointer that retail keeps in t0 or a3 although it never reaches a call = the same VARIABLE is reused later as that argument: `p = &e->m50; ..; { u = d; p = 0; f(a0, v, c, u, p); }` puts p in t0 (5th argument)
       and u in a3 (4th). This was the open item of docs/vu.md for the 00262490 family. Left then: case 1 of the switch reuses the compare constant 1 (no second `li`), and the last call moves a3 before a0.
     - (203931f0) `#pragma opt_rotateloops on` for this function only; the byte argument is narrowed at the inline call (`All(m, (unsigned char)a1)`) and the element pointer comes from an inline returning a pointer.
     - (001b5b00, 60 off here, exact since, note 344) constants proved by the compare form: `n > 1 ? 2 : n + 1` = `slti at,n,2; bnez`, and `0 > d` = `slt at,d,zero; beqz` where `d < 0` gives bgez. The 0x68(sp) clamp is a V(0,0,z,1) constructor plus `if (v.f[2] > lim) v.f[2] = lim`.
       Left then, solved by reading the order of the register numbers from retail (note 344): loop counter should be v1 with the first &v pointer in v0, and FP colours of the final eight stores.
     - Tried without gain at that time. Exact since: 00273960 (note 225), 0020da50 (note 236), 203c5490 (note 268), 002c7b80 (also a missing argument, `f_00283360(.., 1)`), 001cd4f0 (`opt_dead_assignments off`, a dead `c = 0;` before `w` and `h`, the loop as `if (0 < n) do { } while (i < n)`). Never exact but proven equal (equivalent/): 002a17a0, 001f5930, 002196f0, 001b8d70. The counts of then: 002a17a0 (18, FPR colours only, 3240 variants); 001f5930 (10, about 5000 orders: place of the two 0.5f constants and `move s1,zero`); 00273960 (declaration and call-shape sweeps, 3-4);
       001cd4f0 (18, temp registers of the bitfield inserts); 002196f0 (10); 0020da50 (88 of 94 instructions); 001b8d70 (92 of 106); 203c5490 and 002c7b80 (7 and 5, only the switch head).
     - (001ec3e0, never exact, but a C version is proven equal, note 382) t0-t6 clobbered around plain lw/lb with i in s0: the integer loads were probably inside a hand-written asm block. C-only form 260 of 239 instructions.
216. **Functions with few branches that match on a careful first read** (0040dfb0, 00219430, 00374da0, 001ae360, 002bf2d0, 001aea50; 120-185 instructions each):
     - `pcpyld rX, zero, rY` after a 64-bit constant: the literal has no suffix and does not fit a signed 64-bit value (0xccdefacd32432146, 0xffffffffffffffc7),
       so it becomes a 128-bit constant. Smaller literals of the same row stay plain (001aea50).
     - `dsll32 x,4; dsrl32 x,4` on an address: `(unsigned)p & 0xfffffff` (00219430).
     - Static initialiser with a pointer kept for `ctor(p); p->vt = ..`: the inline copies its parameter first, `N* m = n; f(m); m->m48 = vt;` (00374da0).
     - Vector results from virtual calls: a real class with `virtual V Get(float)`; the position goes on as an unnamed temporary, `virtual void Pos(const V&)`,
       and `#pragma opt_dead_assignments off` keeps the by-value operator= copy (002bf2d0).
     - Virtual slot names count in tens: `v33` is slot 33, vtable offset (33 + 2) * 4.
217. **Loop that keeps `offset += 4` and does `addu v1, base, offset` again after every call** (002ef150): `opt_strength_reduction off`,
     `opt_common_subs off` and `opt_arithtransformation off`, a second loop variable `o += 4`, and one pointer variable set again for each group of
     statements: `q = (S*)((char*)a0 + o);`. Array indexing, unsigned accessors and `i * 4` all turn into a walking pointer.
     - (002c0980) `lwc1` of all three components before the first subtract = member-wise `operator-=` with the x line written
       `float t = x; x = t - o.x;`; `mov.s f12,f0` after each call = one float variable reused as the next argument (no inline); `sqrt.s` first in its
       block = the square root asm is volatile.
     - (002b99d0) two parameters in each other's s-register: copy both into locals and permute the declaration order (24 orders, one is exact).
     - (003aa740) `sltu at,i,n; bnez` in a range check = `if (0 > i || n <= (unsigned)i) return 0;` with n unsigned; the masked id is a second variable.
218. **Packet loops with their own counters** (00313440). `opt_propagation off` keeps one `p++` per qword. Strength reduction then does not run on the loop,
     so the counters are in the source: `int i = 0; if (0 < n) { int u = 8; int v = x; long yl = y; do { .. } while (i < n); }`, all set inside the guard.
     Write a 64-bit mask two ways (`0x00ffffff00000000UL` in one place, `(long)0xffffff << 32` in the other) when retail builds it twice; the same spelling shares one register.
     - DMA tag writers (0027ba90): find the source address before the destination.
     - `(int)buf` as an argument moves the `addiu a2,sp,N` ahead of the other arguments (003240f0).
     - `new` with a base constructor returning `this`: allocate into one pointer, construct through a second, copy back (203c3430).
219. **GS strips with a TEX0 parameter** (001c5fe0, 001c6610). TEX0 = `union { u64 l; struct { u64 tbp:14, tbw:6, psm:6, tw:4, th:4, tcc:1, tfx:2, cbp:14, cpsm:4, csm:1, csa:5, cld:3; } t; }`,
     copied into a local and edited field by field (byte and halfword stores come from the bitfields).
     - (both also with `opt_rotateloops on`) 001c5fe0 = `opt_lifetimes off` + `opt_strength_reduction off` + `p = (Gp*)((int)p + 0x10)`. 001c6610 = `opt_propagation off` + `p++`. Try both on any packet writer.
     - The loop counter that starts at 8 is the same variable as the `8` stored just before (`p->b = 8; int u = 8;`).
     - `int w7 = w + 7;` before `p = *a1` lets the pointer take the register of `w`.
     - `h = h % 2 ? h + 1 : h;` is not the same as `if (h % 2) h++;` (one nop less).
     - `(u * 16) | (v << 20)` in a small inline keeps `u` and `u * 16` in separate registers.
220. **Packet writer whose first store uses the parameter** (00128b30): `int a1` cast on entry (`Gp* p = (Gp*)a1;`) keeps `move t0,a1`; a pointer parameter gets propagated.
     - Display environments (00129a30): declare every field. An array member is copied by a loop, named `u64` members give one `ld`/`sd` each, and members that are
       structs of two words give `lwc1`/`swc1` pairs, one pair at a time.
     - `0xffffffffff800fff` unsuffixed as a mask gives `pcpyld a0,zero,a0` (a 128-bit constant, see 216).
221. **Whole function right, registers rotated** (0030b950, 298 instructions): declare all locals first, in the reverse of the register order retail shows
     (last declared = v0, then v1, a0, a1, ..), then assign them; variables that share a register go next to each other. Took 310 lines to 137.
     - Read a size that is rounded later into its own local before the tag is written (`int q = z->m4; p[0] = ..; p[2] = QW(q);`): moves the load up (159 to 77).
     - `u64 w = (old & mask) | x; zero stores; dst = v | w;` puts the zero stores between the `or`s.
     - `k = (Pk*)aligned; k += i;` in two statements keeps the aligned base in the register of `k`.
     - `switch` with the case bodies in the order of the listing (0x14 before 0x13): the compares come out in the opposite order.
     - Same trick on `new` of a class with inline construction (002d5fb0): `Hd* h; void* n; N* m; n = alloc; if (n) { m = (N*)n; In((N*)n); Cf((N*)n, ..); n = m; } h = (N*)n;`
       with `opt_propagation off`. The copy `m` exists only so `move s0,v0` / `move v0,s0` appear around the call.
222. **`addiu v0,v0,0x10` then `move a1,v0`** (00303150, 001c5fe0, 0027d5d0): pointer steps retail kept apart while everything else is propagated. `opt_lifetimes off` together with
     `r = (u64*)((int)r + 0x10)` for every step; neither does it alone. `r += 2` folds the step into the next offset.
     - `if (x != 2) h = 0; else h = ..;` gives `beq` + `b` with `h = 0` in the delay slot; `if (t > 1) { store } else return;` gives `sltiu at` with two branches.
     - `((u64)a->m57c >> 6) << 32` on an unsigned int member: `lwu; dsrl; dsll32`. With the shift inside the cast: `lw; srl`.
     - Small register swaps (203caf80, 001d65b0): name every temporary in one declaration block, assign one per statement, `m = *a0; i = m->m18; l = m->m14; l[i]..`.
     - `andi a0,v0,0xff; lw v1,G; sw a0,(v1)` (203df9d0, 203dfb50): the setter takes `int v` and the caller writes `S0(f() & 0xff)` / `S0(r)` with `unsigned char r`.
       A setter with an `unsigned char` parameter gives the two registers the other way round.
223. **Second pass over parked near misses** (8 of 16 fell): things to try before parking a register-only draft.
     - Write through the pointer, then read back for the stack copy: `k->a.q = a2->q; p = k->a.q;` with one `int o = i * 0x30` (00231260; `p = a2->q` first was 13 off).
     - Bitfield stores on neighbouring globals: try all orders of the statements (10383e50, 11 off to exact).
     - `if (e->a > r) return 0; return e;` against `if (!(e->a <= r)) e = 0; return e;`: same code, different epilogue order (00230f50).
     - A shared constant declared before the first statement with `opt_propagation off`: `int t = 3; ..; a = t; b = t;` (203e9bd0).
     - Not solved by any of these: a compare constant one register too high (002d4770, 002ee1c0), `addu` index/base register (00289860). All three exact since: a missing argument for the first two (note 268), a struct with the wrong size for the third (note 354).
224. **Big constructors** (001f5310, 289 instructions, 5 rounds):
     - `slti v0,i,7` on a loop unrolled by 6 is `i < 13`: the 13th pass is the lone store after the loop (its `v +=` is dead and dropped).
     - A walker that starts at zero with `addu v1,base,off` each pass: `char* q = (char*)a0; q += o; ((S*)q)->arr[0] = p; o += 4;`. Written as `(char*)a0 + o` the base is folded into the walker.
     - `if (n = (Nd*)alloc()) Init(n);` tests `v0` before the copy to `s0`; `Nd* n = alloc(); if (n)` tests `s0`.
     - Array members built in line: `do { ctor(p); p++; q = next; } while ((void*)p != (void*)q);` shares the end address with the start of the next array.
     - 00322330 (17 lines off here; exact since, note 229: a loop-invariant value that goes through a second local, in an inline). All registers right; retail has a guarded loop setup after the body (`b pre; body; b end; pre: slt at,zero,n; beqz; setup; b test`)
       in an unrotated loop. No loop pragma gives it. `return;` after the loop inside a nested `if` gives the separate exit block.
225. Batch 39 findings.
     - (002619f0, 00261f40, 00262490, 00262b10, 00251a50: the whole "pointer in t0/a3 that never reaches a call" family, exact) There was no colouring trick to find: the pointer DOES reach a call. The virtual call
       D_0037efd0->v00 takes (m60, v10, v20, v50, dt); v20 already sits in a3 and v50 in t0, so no argument move is emitted. Rule: a pointer kept in a3/t0/t1 for a whole function = an argument of a later call that is already in
       place, usually an indirect call whose prototype the decompiler shortened. Take the matched sibling 002631a0 as the template; `opt_strength_reduction off` alone, NOT `opt_common_subs off` (that is what broke the reuse
       of the switch constant 1 by `Clr2` in case 1). When v20 must be moved again (`move a3,s0`), write `V* cc = &p->v20;` in front of the virtual call.
     - (00251a50) twin of 00254bf0 with a 0x80 element: `Pb* m14; Tl* t = (P*)&a0->m14[i];`. Diff the two listings with branch targets removed to see this at once.
     - (00273960) `lw a0,(s2); sll v0,v1,3; addu v1,v0,s3` = value loaded before the index is scaled, index first in the addu: `#pragma opt_common_subs off`, `int a = x->m0;` before the address, and the address from
       `static inline AB* At(AB* s, int i) { return &s[i]; }` called with the member array (`At(a0->e, i)`). With `S* s` as the parameter, or `&a0->e[i]` in place, the addu operands swap.
       The pragma in turn needs a named local for a field that is tested and then passed (`void* h = m58; if (h == 0) return 0; return f(h, n);`).
     - (203c5490, still 7 off here; exact since, note 268) State in v1 and the compare constant 1 in a0 needs no `int st = a0->m12` hack: plain `switch (a0->m12)` on the uncopied parameter gives the right `lbu v1; move s5,a0` head as soon as
       the constant 1 (kept alive into case 0, where it is stored) overlaps two other temporaries there, or is a variable: `int k; .. case 0: k = 1; if (..) m12 = k; break; case 1: k = 1; f(.., k);` reproduces the head completely, but then
       k lives across the calls of case 1 (s0, 5 lines off). What keeps the 1 out of v1 in retail: it is the argument of the first call in case 1, `f_003cec20(1)` (note 268).
     - (001d73b0, 0021f5b0) Dead `sq` copies on the stack after a vector assignment only survive when V is `struct V { float x, y, z, w; .. } __attribute__((aligned(16)))` with `*(__int128*)this = *(__int128*)&o` in the copy constructor and
       `V operator=(const V&)` returning by value (so in 001d73b0; in 0021f5b0 it returns void and the by-value `+=` and `*=` leave the copies); the same class written as a union with a __int128 member loses every one of them (33 lines off to 4). Slot order 0x0, 0x20, 0x10 of a three-vector struct copy = the first vector is in a base:
       `struct E0 { V a; }; struct E : E0 { V b, c; };`. `addu v0,v0,a2` for the last member store = `{ E* e = p->m4 + i; e->a.w = t; }`.
     - (0021f5b0) vector lerp by value, dead copies 0x60/0x70/0x80 above the working copies 0x30/0x40/0x50: compound operators that return by value and are themselves returned: `V Add(const V& a, const V& b) { V r(a); return r += b; }`, the same for Mul; Sub subtracts the members one by one and returns `r`.
     - (002be3c0) intrusive list walk whose end test is `sltu v1,0,s0; xori 1; bnez; .. xor; sltiu 1; beqz loop`: `bool Is0(N* n) { return n == 0; }  Lk* L(N* n) { return Is0(n) ? (Lk*)n : (Lk*)((char*)n + 0x30); }  bool Eq(Lk* a, Lk* b) { bool z = a == b; return z; }`,
       loop `while (Eq(n, end) == 0)`; a member pointer read through a possibly null node with a trailing nop: `V* Gv(N* p) { V* v = (V*)p; if (p) v = p->m0; return v; }`.
     - (0028b6d0) `move s3,v0` in the delay slot of `bnez v0`: the inline's result goes through a cast to the local: `void* Al(..); M* p; if ((p = (M*)Al(a)) == 0) return -1;`.
     - (002bdcf0) same table address computed four times: `opt_common_subs off`; first use through a pointer that includes no member offset: `S* q = (S*)((char*)a0 + i * 0x5c); q->e[0].m56`. Unfused squares: `x = x * x + z * z; return Sq(x);`.
     - (00373340) constructor of a global's member through a register (`addiu a3; sw 0(a3) ..`, all vtable stores kept): `T* t = &D.m78; Tc(t);`; written `Tc(&D.m78)` the addresses fold into absolute stores and the dead vtable stores vanish.
     - (2039e370) constant loop without entry jump: `int i = 1; do { ..; i++; } while (i <= 4);` (`slti at,i,5`).
     - (0021be00) hidden return pointer written through its own stack home. One `return Dec(s->m4);` per path (V returned by value, stack home at sp+0x1c). When one path keeps a SECOND home (`lw v1,0x1c(sp); sw v1,0x7c(sp)`, frame 0x10 larger) there
       the by-value inline is called in place with the computed argument, `return Dec(&s->m4[s->m18 - 1]);`, not through a wrapper inline. When only a branch target differs, look for an `else` in front of a loop: `if (a < 0) a = 0; while (..)`.
       match.py prints DIFF with zero coloured lines in that case (a masked branch offset); use `-v` and compare the `b` targets.
     - (001b3f70) ten corner vectors built in an array and passed to one VU block: `struct P10 { V v[10]; P10() {} }`, plain stores `p.v[i].f[0] = -x; ..` (setter methods with `const float&` add constant-pool loads), locals in order
       `n = 1.0f / m27c; x = 0.5f * (..); y = n * (0.5f * (..)); k = 2040.0f * n;` with `-k`/`k` in the stores. The 180-line VU body decodes mechanically into one asm string per run between `addiu` lines; no pragma but always_inline.
     - (0013e700) three zeroed ints first, then the pointers: `int c = 0; int d = 0; int e = 0; int* p = a1; int* q = 0;`, advance `p = (int*)((char*)p + p[1]);`.
     - (00230530) `int m4 : 16` field read into an int before the id test and compared as `(short)t == 4`; rotateloops on; `return`, not `break`, out of the search loop.
     - (2038d4c0) float chain kept in one register: `f -= 1; f *= .25; f += 1;` as three statements. (203c8290) constant that stays in a1 = second argument of the last call; opt_propagation off.
     - (002ec990) parameter copied to an s-register only after an early return = the rest of the body is an always_inline inline that takes it as a parameter.
     - (0029c580, 003a0670) three-float copy through a base register (`lui v1; addiu v1; lwc1 0/4/8(v1)`): `const F3& s = D; t.x = s.x; ..` with `opt_propagation off`.
     - (00304aa0) `(h & 0xffff) - 1 <= i`; `s <<= sh; *a = s;` on the short local. (00128ff0) pure declaration-order case, five int locals.
     - (203b90b0) twin of 203b7650: `!(0 > id)`, rotateloops on (nothing else). (20398180) V as four floats with __int128 copies, `operator=` by value.
     - (203aa930) guard and hoisted pointers above the loop: rotateloops on + strength_reduction off, V constructor that reads and writes through pointers (`float* d1 = &f[1]; *d1 = *py;`).
     - (203ef030) compare materialised as `xor; sltiu; beqz`: `bool Is(X* x, int id) { int v = x->Id(); bool z = v == id; return z; }`, used as `if (Is(..) != 0)`; the call first fixes the operand order.
     - (002a5210) operand evaluation runs right to left: `Ad(x * x, y * y)` gives `mul y; mul x; add`. `Dv(a,b)*Dv(a,b) + Dv(c,d)*Dv(c,d)` in one expression gives `sub; mula; sub; madd`.
     - (002de740) select kept inside the argument list, `f(D, a1 != 6 ? 0 : 4, ..)`, keeps the load of the global after the moves of the other arguments.
     - (2039abf0) `V* pv = &v; f(&u, pv, 0.0f);` flips the two `addiu` of the argument set-up. (002f5370) `slti at,a2,0; bnez` = `if (m8 > -1)`; `a1 & 0xff` at each of two stores into a bit field makes the value a shared temp.
     - (002a9f10) result of a test inline goes to a declared variable in an if/else (`if (Gt(&e)) a = e.a; else a = 0; if (a) ..`), not returned from the inline.
     - (0030ddd0) one 64-bit variable reused for count and later for the tag; `f = 0` written after the `if (n == 0)`. (001df550) sum of squares into the last operand's variable: `z = x + y + z * z;`. (2038c150) twin of 2038c290.
     - (0030c4f0) frame 0x70 larger than anything used: `#pragma opt_dead_code off` and an inline `Debug(int on) { if (on) { char b[0x70]; f(b); } }` called with 0. Alignment helper: `a += 0x7f; a &= -0x80;`.
     - (0013e910, 24 -> 7 off, exact since: two arguments the callee does not read, `f_0013e8b0(a0, 4, s->mc)`, note 269) values that must be coloured ahead of the locals: write the field expression in place (`s->mc`, `(short)s->m8`) so it becomes a CSE or hoisted temp, instead of naming it.
     - (001ef7c0, 134 lines off, never exact; proven equal with `int z = 0; z = n == 0 ? one : z; if (z) break;`, note 382) every inner loop ends with `move a0,zero; movz a0,t0,n; beqz a0,loop` (t0 = 1). About 20 `?:` spellings under six pragma sets never gave a movz. It is not a clamp, so the asm helper of note 210 was not used;
       probably the same kind of helper. Decide that first; the three loops, the branch copies and the rest of the draft are in build/_hand/f_001ef7c0_best.cpp.
226. **Address of a vector member kept in an s-register over calls, retail recomputes it** (001de030, 133 lines to 20, never exact; proven equal in equivalent/): spell the two uses differently, `ax.y` in the set-up and
     `((float*)&ax)[1]` later. The compiler shares an address only between equal expressions. Frame 0x20 too large with two extra s-registers is the sign.
     - Rank by the first differing line, not the total, while the frame size is wrong: a shifted frame makes every stack line differ and hides the right variant.
     - Never reproduced: `move v1,s1; addiu a0,sp,0x194; lwc1 (v1); lwc1 (a0)` in a dot product, a pointer copied right before its load. Pointer variables, reference helpers and stepped pointers do not give it. Draft: `build/_hand/me_001de030.cpp`.
227. **No declaration order separates two registers = one of them has no name** (00209a60, 146 instructions): `&a0->m728[n]` held in a local pointer stayed swapped with `n` in all 120 orders;
     `a0->m728[n]` written out at each use (a compiler temporary) fixed it. Sign in the listing: the first load uses the unfolded address (`lbu a3,0x728(a0)`) and later ones the pointer (`lbu a3,(v1)`).
     - Give each block its own offset variable instead of one shared `o`, declared after the pointers of that block.
     - Check a "dead" load before believing it: `lw t2,8(t5)` was the offset for the next `addu`.
     - SDK packet helpers (001252a0) write some members through a cast, `*(u64*)&c->v[i * 2 + 1] = ..;`: the address is then built on its own (`sll 1; addiu 1; sll 4; addu`) while the plain `.b` store
       next to it folds into the walker. Try the cast on one store at a time.
228. **Loop set-up order names the author's variables** (00316f30, 0039ef20; both `opt_rotateloops on`):
     - A walker set up before an invariant (`j=0; walker=a0; k=i+9`) is a written pointer, `int* q = (int*)a0; .. q[0x3c]; q++`. The compiler's own walker always lands after `k`.
     - `slt at,zero,n; beqz` with one counter zeroed in the slot and the next one after it = `j = 0; if (0 < n) { jo = 0; do { .. } while (j < n); }`; a `for` header zeroes both before the test.
     - Accumulators kept next to an unreduced `i * 64` = the accumulators are written by hand and `opt_strength_reduction off`.
     - An object used for one call and swapped with a value held longer: chain it, `f(a0, n)->v16(..)`, without a local.
229. **Guarded loop set-up after the body** (`b pre; body; b end; pre: slt at,zero,n; beqz end; setup; b test`): solves 00322330 and 203edab0, and corrects note 120, which credited `opt_rotateloops on`.
     - Cause: a loop-invariant value that goes through a second local. 203b7650 keeps the layout with the pragma removed and loses it when `unsigned s = ..; unsigned t = s;` is written as one expression.
     - Usual source: an inline that masks its own parameter, `void setMode(unsigned v) { v &= 0x7fffffff; mc &= 0x80000000; mc |= v; m2 |= 8; }`. `mc |= v & 0x7fffffff` puts the guard in front of the loop.
     - The layout also appears when the masked value is a constant and leaves no code (203edab0: empty set-up block). There the index also went through copies, `int k = m; int n = k;`.
     - A branch to the epilogue instead of the loop's exit block = an early `return`, not a nested `if`.
     - To find such a cause: take a matched function with the odd layout and change one part of its source at a time.
     - 203ed060 and 00324ff0 fell to the same rule straight away. 00203020, the last function with this layout (its third loop), is exact since; `build/_hand/me_guard.py` finds them.
230. **003a4180 / 003f6290, the dead `move s3,s0`** (both exact since, note 371: C++ exceptions are on and the copy is what the unwinder needs; no spelling of plain structs gives it): `build/_hand/me_dead.py` lists every function with a saved register that is written by one move and never read. These two are the only C
     functions in the game, so there is no matched example to take apart. Only the constructor with the 0x60 memset and the 24-word clear has the copy; its two siblings built on the same base do not.
     - Tried without effect: a second name for `this` in every position (252 forms), the same with propagation, lifetimes, dead assignments, strength reduction, common subs or invariants changed (120),
       real constructors with base classes and member classes, exceptions on (114; base and members also need DECLARED destructors, that was missing, note 371).
     - Untested idea, overtaken by note 371: the copy feeds the clear loop's `move v1,..` and a late pass redirects it to `s0`.
     - 00203020 (255 instructions) took two rounds: write y and z through `operator[]` and x lands on a plain stack offset while the others go through `addiu v1,sp,N`. Locals sit at falling stack addresses in declaration order.
231. **0040c0d0** (about 45 register lines off here; exact since, note 371: `#pragma exceptions on` and real classes with declared destructors, no order of declarations). Local array is 6 to 8 ints (`ids[4]` gives a frame 0x10 too small).
     - Retail has p s0, x s1, i s2, a0 s3, walkers s4/s5, n s6, y s7. By `docs/sregs.md` that means p, x, i and a0 are coloured in the late pass, so x and p must overlap at least 8 other values. Ours keeps them in the first pass.
     - No effect: declaration orders of the five locals (120) and with an alias of `a0` (96 orders), the loop body as an inline, constructor forms. Hand-written walkers change the structure, so the walkers are the compiler's.
     - 002ed000: `andi s2,zero,1` far from its `sll` looks like note 229, but masking the parameter in `setB1`/`setIds` (72 forms) does not separate them. Exact since, note 374: the id comes from an inline with two returns, kept in a local before the call.
232. **Long packet builders** (001beb50, 415 instructions, two rounds): write the whole thing plainly with a running `off` and `va`, then fix these from the diff.
     - A second loop whose guard lands at the end of the function although retail has it in place: give that loop its own counter, `for (int e = q; e < 10; e++)`, instead of continuing with `q` (the reverse of note 229).
     - A load shared by a rounding and a later sum: `int n = a0->m82;` once, used in both.
     - Poll loop ending `sltu v1,zero,v1; xori v1,v1,1; bnez`: `static inline unsigned char Busy() { return (REG & 0x100) != 0; }` with `while (Busy() ^ 1) ;`.
     - Stores past a variable index go through a cast, `*(u64*)&t->a[n + 3] = ..`, as in 001252a0.
233. **Vector constant copied through its address** (003f6660, 282 instructions, five rounds): `lui v1; addiu v1,v1,lo; lwc1 f2,(v1); lwc1 f1,4(v1); lwc1 f0,8(v1); swc1 x3` with the address in the lowest free register =
     a struct holding an array, `struct Arr3 { float v[3]; }; a0->m48 = D_0041ac68;` (one block copy). `struct { float x, y, z; }` copies field by field through `at`. A pointer local gives the right shape with the wrong register.
     - Bitset object: `unsigned i = n;` goes before `if (!ext) free(p);`, then `while (i != 0) { i--; p[i >> 6] &= ~(1L << (i & 63)); }` with `opt_rotateloops on`.
     - `003f6290` ends with the same copy.
234. **A conversion is numbered where it is first written** (00303c50, 252 instructions): one shared `dsll32/dsra32` pair for a 16-bit argument had `t7`, retail `v0`, and every constant around it was one register off. The pair was being created early by `p->m2 = h` into a `short` field and shared with the call. With `unsigned short m2` the store needs no conversion, so the pair belongs to the call and takes the first register. When one shared temporary is numbered too early, look for an earlier store or compare whose field has the wrong signedness.
     - Saved registers there followed declaration order directly: base, h, p, n, i, last declared = lowest register.
235. 203cf420: `lw a1,0x30(a0); lw a2,0x34(a0)` after `move s2,a0` = `int x = a0->m30; int y = a0->m34;` with `opt_propagation off`. 004181d0 is the 003f6660 set-up with other constants (one round): look for a matched sibling first.
236. **Re-try old drafts with the default pragmas** (0020da50, open for weeks at about 76 lines): the draft carried three `off` pragmas that hid the real shape. With none of them, and the clamp helper of note 210 (`n = Hi(n, 10, n < 11)`), it dropped to 6 lines. The rest:
     - `sll v0,v1,4; addu v1,v0,a0` (offset first in the sum) = `(E*)((i << 4) + (int)this)`; `i * 16` gives `addu v1,a0,v0`.
     - First local's load in the delay slot of the jump to the loop test = that local is initialised first: `int i = a0->m2008[0]; int k8 = ..; int k4 = ..;`.
     - 0027c810 (GS packet, one round): `opt_propagation off`, tag written through the same moving pointer as the registers.
237. **`slt at,v,zero; bnez at` for a lower limit** (203e74d0) = `static inline int Max(int b, int a) { return (b <= a) ? a : b; }` called as `Max(0, v)`. `(a < b) ? b : a` folds to `bgez`. The two spellings differ only when the limit is a constant.
     - `build/_hand/me_prag.py` re-scores every open draft under 12 optimiser settings (27 s). Run it after a batch. It found this draft and took 0027e3a0 from 521 lines to 128.
238. **Stack order shows inline depth** (002ce610, 340 instructions, 39 lines off for weeks). Locals of a helper called from another helper get lower addresses than locals of every first-level helper. Zero vectors below the quaternions = the zero vector is built one level deeper: `void setPos(v, fl, t) { if (v) f(this, *v, t); else { zro(t, t, t, t); fl = 0; } .. }`, `void zro(x, y, z, t) { P4 p(x, y, z); f(this, p, t); }`.
     - 0.0f loaded once and stored with `swc1 f12` on one path, `sw zero` on the other: the first caller passes a float local set before the vector is filled, the second passes literals, with `opt_dead_assignments off`.
     - `addiu s3,s3,8; lwc1 f0,(s3)` on a pointer that is dead afterwards = `v.z = *(p += 2);`. `p += 2; v.z = *p;` folds to `lwc1 8(s3)`.
     - `andi v0,v0,1; sltu v0,zero,v0; beqz` = the bit passes through an inline taking an `unsigned char` and returning `v != 0`.
239. **GS strip builder** (0027e3a0, 521 lines off to exact in eight rounds once the `off` pragmas went).
     - Empty loop over a stack array (`addiu v1,v1,0x10; nop x4; bne v1,v0`) = `struct AR { V4 v[12]; AR() {} }; AR ab;` where `V4` has an empty constructor. A bare `V4 v[12];` emits nothing.
     - `sqrt.s f12,f12` in place = `static inline float Sq(float f) { __asm__ volatile ("sqrt.s %0, %0" : "+f"(f)); return f; }`.
     - Vertex position with y first and 0.5f in the highest float register: `float h = 0.5f; return ((long)((int)(h + v->y) * 16) << 16) | (long)((int)(h + v->x) << 4);`. The constant must be a named local declared first; y uses `* 16`, x uses `<< 4`.
     - The strip pointer is assigned (`q = ab.v;`) before the packet pointer is fetched.
240. **Read the declaration order off the registers** (0027d970, right instructions but 54 register lines for days).
     - Test first whether declaration order does anything: if every permutation scores the same, the values are not what you think. Here the rounding helper had to return `int` and the caller widen it (`(long)X0 | ((long)X(y0) << 16)`); a helper returning `long` gives the same instructions with other registers. 54 lines to 10.
     - Then list retail's registers from highest to lowest and declare in that order: f11 t1, f10 x0, f9 by, f8 ay, f7 t0 and y0 = `float t1; float x0; float by; float ay; float t0; float y0;`. A shared load (`ay`, `by`) that sits between named values is itself a named local.
     - `s = (unsigned long*)((int)s + 0x20);` keeps a pointer step where it is written; `s += 4;` is merged with later steps.
241. 0027ce00 (sibling of 0027d970, 61 lines to exact in four rounds): note 240's vertex block carried over unchanged. The last two registers: a shared shift (`u << 4`) numbered after `i + 1` = it is not a local but an inline used at each corner, `static inline int Uv(int u, int v) { return (v << 20) | (u << 4); }`, called as `Uv((i + 1) * 64, 0)`. A value that behaves the same in every declaration order is a candidate for this.
242. **No local for a value that is only re-read** (0013df30, 7 lines to exact): retail had `sll t0,a2,2` (address) and `lw a2,(a3)` (chunk id), ours the two registers swapped. The id takes the first free register, so it is numbered after the address: it is `c->id` read in place, not `int i = c->id`. `while (c->id) { if (c->id == X) {..} c = (C*)((char*)c + c->sz); }` with one declared pointer per walk (`C* c; C* d; C* e;`), the third indexed `[a2 + 1]`.
     - `addu v0,t3,v0` (pointer first) = `((int*)c)[a1 + 4]`; `c->m10[a1]` gives offset first.
     - Same symptom, both exact since: 0013e910 (value a2, compiler-made walker a3; ours a3/a2) and 0030e3a0 (loop count t0, count - 8 t1). Reading in place did not change them. The first lacked arguments in its last call (note 269), the second needed the loop bound written out in the condition, `i < (int)(size4 >> 4)`, not in a local.
243. Near misses gone over again, open then, all four exact since (outcome at the end of each):
     - 203cf240: two drafts. Without a pragma, 2 lines (argument loads through `s2` instead of `a0`). With note 235's locals and `opt_propagation off`, 3 lines (`me_203cf240_p.cpp`: `f = (float)(100 - n); g = 100.0f; f /= g;` puts f in f2, retail f0). About 420 forms of the percentage; the two halves were never right together. Outcome (note 363): `int x`, `int y` as in note 235, propagation off, and `float d = 100 - n;`.
     - 00289860: `subu v1,v1,a0` for `subu a0,v1,a0` inside the `* 0x370` index. Ten spellings of the index, an accessor, a reference and six pragmas: no change. Outcome (note 354): the struct was too small, 0x310 for 0x370; the shifts of the index give the size.
     - 001ffaa0: `or a3,a3,t0` operand order. Reordered `|`, `+`, `^`, helpers taking either operand first: no change. Outcome (note 361): the helpers of the matched 00209cd0; `Clut(0)` and `Hi(bank)` are or-ed first, in brackets, and then with `v`.
     - 00322610: loop limit and flag swapped. A second flag, limit as `digits + 1U`, `k > digits`, counter declared outside: no change. Outcome: the parameter is `unsigned digits`; with an `int` parameter and casts the swap stays.
244. Start from the nearest matched function. `build/_hand/me_sib.py [min max]` ranks untried open functions by how many instruction 4-grams they share with a matched one; diff the two listings (addresses stripped) and edit the matched source. 002ab4e0, 002abb70 (from 002aaea0), 203fd030 (from 203fd460) and 003a2f20 (from 0039f4f0) all fell this way.
     - 203fd030: values reread across a branch were named locals, declared `p` (the pointer), `st` (the step), `k` (the pad word); found by note 240's order sweep.
     - 003a2f20, 003a33e0, 003a3610 share one lookup: `if (b > 0 && b < 5) { k = ((unsigned char)n + (unsigned char)(b - 1) * 50) * 2 + 0x44c; m = 0; for (unsigned j = 0; j < 2; j++, k++) m |= (unsigned char)f_00276fc0(&D_0037f850, k) << j; } else m = 0;`. The index comes before `m = 0`; splitting it into helpers with byte parameters does not match. When an odd constant shows up, grep the matched sources for it before trying spellings.
245. Small things from sibling work:
     - 203c7840: a compare constant in an argument register (`addiu a2,zero,1; bne v0,a2`) means a later call on the other path takes that constant as its argument (`f_003cb520(x, &v, 1)`): the two are shared. Check argument counts in matched callers first.
     - 203b4690: a member's address built only after a call (`addiu s2,sp,0x354` late, while the constructor stores `0x354(sp)` directly) needs `FIELD(int, &q, 0x314)` for the later reads; `q.count` and `int* c = &q.count` share the address with the constructor.
     - 0022c030: vector results stored through a by-value `operator=` leave one stack copy per assignment; use the V4 class in 002313a0 and `V4 r; r = f(..);`, not `V4 r = f(..);`.
246. More sibling work (00405100 first try, 002e61e0, 203a0d50):
     - 203a0d50: the reference-counted holder's destructor (`f_003ce120` / `f_003ce9f0` / `D_00380f90`) wants `int a; int b; R* r = m4;` when `this` of the caller is in `s0`; with `r` first the pointer takes `s0`. A dropped `sq` to a stack copy came back with `#pragma opt_dead_assignments off`. The switch constant in `a1` was the first call's argument again (`v21(1)`), as in note 245.
     - 002e61e0: `subu v0,1,x; bnez` is `if (Not(x) == 0)` with `static inline int Not(int x) { return 1 - x; }`; written in place the registers come out swapped.
247. 203e8f00, 2039b110, 00397330:
     - 2039b110: `sltu v0,zero,v0` on a one-bit field is an inline returning `int` (`return x->b3 != 0;`); `bool` folds it away. `andi v0,a0,0xff` before the test next to it is `In(x) & 0xff`. The angle helper on a parameter that lives on needs its own copy first: `float b = f2; b = Nm(b);`.
     - 00397330: two addresses kept for one entry (`+0x43c` and `+0x43e` both in `s` registers) means the entry is written out each time (`o->sel[i].n`), not through a local pointer. `if ((r & 0xff) != 0)` keeps the `andi` on a flag. The flag is set after the clear on one path and before it on the other.
     - 203e8f00: a constant stored through a call's result (`call()->m14 = 1`) goes into an `s` register unless the result is a local first.
248. Batch 40 (57 of 70). Findings by address:
     - (002f9220) `move a2,a1` at the top of a leaf-like head, then only a2 used: a dead third parameter reused as the index: `void f(A* a0, int a1, unsigned a2) { a2 = a1; ... Get(m, a2) }`.
     - (203933a0) `addiu t1,s0,0x38` early among the stores and `move a0,t1` at the virtual call, vtable loaded with `lw t9,0x44(s0)`: sub-object as a real polymorphic member type, an inline member `Ini()` for its constructor stores, then the virtual call through a free inline `Go(Kx* k) { k->v01(); }`, `opt_propagation off`.
     - (0040d520) s-register order a3 s0, a0 s1, a1/result s2, y s3, x s4: `int x; int y; int i; void* n; O* a0; int k;` with a0 and k copied (type-changing cast) BEFORE the `if`, the a1 copy inside it.
     - (203d95f0) bool result in a2, table pointer in a3: comparisons in an inline `bool Is(const unsigned short* k, O* o)` with one `bool r = true` and else-ifs, result named, then the setter inline taking int.
     - (0027fd30) branch lands on the exit label instead of on the alignment nop in front of it: `if (x) return 1; return 0;` instead of `return x != 0;` (match -v shows it, the diff is empty).
     - (00141580, 00141720) argument loads reordered around a `sync`: write it `__asm__ volatile ("sync");` (GCC form, a barrier); with CW `asm { sync }` the global's lui/lw moves up. The queue pointer field read twice in a row = two locals.
     - (001313b0) loop `sll; addu` redone per pass plus unfilled slots all over: `opt_strength_reduction off` and the closing `__asm__ volatile ("sync\n ei");`.
     - (001eec30) `abs.s` in the delay slot of `bc1f` on the other value: both abs taken before the compare, abs/min/max as GCC asm with in-place operands, `T* volatile` for the member read twice.
     - (00217970, 001b9bd0) quaternion/matrix refresh: `Tr` inline and class from f_001b9aa0.cpp, exact at once.
     - (002d5370) script argument reader: `addiu v0,a3,4; lw v0,(v0)` with `addiu a3,a3,8` ahead of the store: `{ int* q = p + 1; p = p + 2; u.i = *q; }` under `opt_propagation off` + `opt_lifetimes off`; float pairs read with `p = (int*)((int)p + 8);` between; the tested word goes into the dead third parameter (`a2 = (A*)*p; if (a2 == 0)`).
     - (0030e7f0) block list insert: exact at first compile from a B{id,size,prev,next} struct with the size kept in the (reused) 4th parameter.
     - (001261e0) `dsll 31; dsrl32 0` on a zero-extended word = `v << 31 >> 32` on an `unsigned long` local, `v &= 0xffffffffffffffc0` (unsuffixed) as its own statement.
     - (002d98e0) `not; sltu v0,zero,v0; beqz`: `bool On() { return ~mb5 != 0; }`, result stored in an int local, `if (b != 0)`. Pointer that changes type (`lw s3,(s3)`) = a second variable declared next to it, not reuse.
     - (001262a0) `beqz x,A; nop; b B; nop; A: li 1; b; B: li 2` = `switch (x) { case 0: k = 1; break; default: k = 2; break; }`.
     - (0020e260) running size: `sz += b->size; b->size = sz;` as two statements; cached list neighbour in one local only.
     - (003049c0) offset-to-pointer relocation loop: rotateloops on, `if ((h & bit) == 0) q += n * 4; else q += n * 8;` (test polarity gives the arm order), count taken before the version test.
     - (203e6a50) list destructor merged: single `int r = 0; if (v) r = v->f(); return r;`.
     - (0028a150, 003a1900) 4-byte flag word `addiu v1,sp,N; lwc1 f0,8(s2); swc1 f0,(v1); lw v1,N(sp)`: union with a float member returned BY VALUE from a member function (`Fl Ga() { return m8; }` then `.i`), write back `m8.i = Rf(f).i` with `static inline Fl Rf(Fl& f) { return f; }`.
     - (002e4790) `beq k,12; sltiu 2; sltiu 8` = `switch (w >> 12) { case 2 ... 7: case 12: r = true; }` (range labels; single labels give a jump table).
     - (0026dbd0) vtable addresses stay in the inner block while `10` is held in a register across the loop: `opt_propagation off`, explicit `int ten = 10;` and pointer walked by hand; `slt at,zero,n; beqz` = `if (0 < n) { do .. while }`. Swapped s-registers for locals fixed by reordering declarations (hill climb over the permutation, 100 compiles).
     - (001bd0c0) recursion returning bool, outer flag set after the call; loop bound read once into n before `r = false`.
     - (002c9dd0) one-pass counting loop kept in retail (`beqz i,top` after `i++`): inline `do { v |= f(id) << i; id++; i++; } while (i < n)` with n = 1 plus `#pragma opt_removeemptyloops off`; `sltu v0,zero,v; beqz` = inline returning bool stored in a local before the `if`.
     - (203b9750) compare-and-swap on `T*& p, T*& q` with `T* t = q; q = p; p = t;` gives the store order (first pointer's old value stored second).
     - (203df7c0) distance without madd: `d = d*d + dz*dz` where d is also the dx local (reuse of the live variable stops the fusion).
     - 20390c40, 002d5b50, 203d91a0: bitfield byte written with `andi x,1`/`or`: a one-line setter inline with a `bool` parameter, called with the value.
     - 0028bdd0: two compares in reverse order then a shared arm = `switch (..) { case 3: case 7: }`.
     - 0026ed10, 203a2b70, 002712b0: argument loads in the wrong order round float constants before a call = position of the float parameters in the prototype. All floats first (002712b0) or anywhere else gives a different load order while the registers stay the same. The signedness of the int fields passed also moves the loads (002712b0: `int` instead of `unsigned`).
     - 203b9750, 203ea400, 2038ceb0: only saved or pointer registers wrong: hill climb over the declaration order with all declarations at the top and the assignments below.
     - 002d3100: a field loaded after an unsigned-to-float conversion: opt_propagation + opt_loop_invariants off, explicit `float* py = &v.y` before the loop did NOT work; `unsigned tt = p->t; float t = (float)tt; t = t / 1000.0f; int c = p->c; p++;` with rotateloops on did.
     - 00406510: `addu rX,rY,zero` for a copy (note 185): explicit walking pointer declared last with arithtransformation, loop_invariants, propagation, lifetimes off. `movn` from `one = 1; c = i == 0 ? 0 : one;`.
     - 0029c9f0: a 0.0f kept in $f20 over calls and shared by several uses where retail reloads it: `#pragma opt_pulloutconstants off`. `bc1t; neg.s (slot); mov.s` for an absolute value = `x >= 0.0f ? x : -x` (`x < 0 ? -x : x` gives bc1f).
     - 002dd390: soft-double code written with native doubles; the helper names need `//@ _d_utod = f_00100270`, `//@ _dpflt = f_00100250`, `//@ dpsub = f_0010ea58`, `//@ dptoul = f_0010f1d8`, otherwise LOOSE. One variable reused for every step stays in one s register with opt_lifetimes + opt_propagation + opt_pulloutconstants off. A pointer one register too high: a dead third parameter used as the local (note 52).
     - 002024a0: `mul.s; mul.s; add.s` instead of mula/madd: `#pragma fp_contract off`. `sqrt.s f0,f1` with separate registers: "=f"/"f" asm. An address computed in the slot of the range test: declare the pointer before the test. `addiu v1,a3,4; lw 0(v0)`: read the index base through `int* q = (int*)((char*)t + 4)` inside an inline.
     - 002afaf0: `move a2,zero; andi a1,a2,0xff` sharing the 1 of an earlier compare: an `unsigned char` inline `return 0.0f == x ? 0 : 1;` tested directly.
     - 203ea400: `sltu; xori 1; bnez` = `bool b = !(x & *p); if (b) continue;`. `lui v0; addiu; lq v0,0(v0)` for a table copy = `T t = D;` with a 16-byte struct and a non-const extern, not an assignment and not a cast.
     - 203862d0: `lw; andi 0xfff; andi 0xff` instead of one lbu: `int e = ..& 0xfff; unsigned char c = e;` with opt_strength_reduction off; `case 10 ... 18:` for the range test inside a small switch; loop bound in a local `n`.
     - 002de350: `sltu at; bnez` against `sltu v0`: write `m[k] <= a2` instead of `!(a2 < m[k])`; three out-parameters declared `unsigned` changed the order of the global load.
     - 203dd7f0, 203dd5c0: angle difference: both variables declared first, b before a; the object read again through `(*a0)->`.
     - 203f95e0 (exact since, note 377): dead `move v0,zero` at entry and `daddiu v0,zero,1` before the break, taken here for a flag nobody reads: it is the function's own `bool` result. bool/int/long, inline return, empty uses and dead-assignment pragmas all lose it.
249. 00411150 and 203e98c0 (from 004181d0 and 203f7860):
     - 00411150: `slti at,v0,4; bnez at` for an upper limit is `if (3 < n) n = 3;`; `n >= 4` uses `v0`. A pointer hoisted out of the loop is a named local (`char* q = a0->mbc;`), and `i = 0;` is written before `a0->m14 = 0;`. A `short` virtual parameter does its sign extension in the call's delay slot.
     - 203e98c0 (1 line off here; exact since, note 354: a null entry ends the loop, `if (e == 0) break;`, the draft skipped it): `bne a0,t0` comes out as `bne t0,a0`. About 230 spellings of the compare, the id's type and a named local change nothing.
250. 002f9430 (234 instructions, nine saved registers): once only registers are wrong and there are eight or more long-lived values, search instead of reasoning. `build/_hand/me_46h.py` is the pattern (about 40 seconds): all locals declared at the top, assignments below, and a hill climb that moves declarations, turns locals into block locals, and copies parameters into locals with a type change (`void* p0` ... `a0 = (S*)p0;`; a copy of the same type is propagated away) placed anywhere in the list. 83 lines to 4, under `opt_lifetimes off`.
     - A raw parameter used once while a copy is used everywhere else (`sltu v0,a2,v0` next to `s6`) shows such a copy.
     - Last 4 lines: `lw a0; jal; lhu a1` in the slot against the reverse order was the callee's parameter type (`unsigned`, not `unsigned short`, for a `u16` field).
     - 001ffc50 ends with the whole of 001ffaa0, so it waited for the same `or a3,a3,t0` operand order; both exact since, note 361.
251. `build/_hand/me_climb.py SECONDS SEED [draft ...]` is note 250's search for any draft (no names = every open draft up to 60 lines). First pass over 64 drafts: the ones under 10 lines did not move at all, so declaration order, type-changing parameter copies and the three usual pragmas are not their problem.
     - 001e6cf0 / 001e9e10 (near-twins, never exact, 3 and 7 lines off here in registers only, were 22 each; proven equal, note 379): a function made only of `asm { }` blocks loses the alignment nops in front of branch targets. One `__asm__ volatile` block brings them back, and its place matters: before the C code it also moves the loads, after it (here the last `vcallms`) the loads stay as in retail. `peephole off` keeps the branches from becoming `movz`.
     - Left: the truncated flags should take t1, t0, a3 and ours take t0, a3, t1. A separate `bool` copy truncates twice, so it is not that.
252. 003aa1c0 and 203b15a0, both from the nearest matched function:
     - 003aa1c0 (235): `003aabb0` (fade) after `003a98d0` (two children). The busy flag is 64-bit (`daddiu a0,zero,1`): `bool b` in an inline returning `long`, with `b = (bool)1L`. A short forward branch that seems to rejoin at the index may land on the load: read the target address before deciding between "index 0" and "null pointer".
     - 203b15a0 (233): constructor from `203b4400`, matrix scale from `2038fcd0` (`opt_dead_assignments off`). `sltu v0,zero,v0; bnez` on a one-bit field with the "false" arm first: `opt_propagation off` and `bool k = f->b1; if (k == false) return A; return B;` in an inline. Without that pragma every spelling comes out as `beqz` with the arms swapped.
     - A member re-read after a bit-field store (`lw v0,0x20(s2)` again) means the setter and the next use are separate inlines on `a0->m20`, not one.
253. 002af6b0 (270) from `002afaf0`. The random helper is `unsigned long v = (unsigned long)seed * 1664525 + 0x3c6ef35f; seed = v; return (unsigned)v % n;`. With `unsigned v` the compiler keeps the last seed in a register for the next call in the same block; with the 64-bit `v` it re-reads the global, as retail does. A global load that sits before the other argument's load (`lui at; lw a0; jal; lw a1`) was once more the callee's parameter type (`unsigned`).
254. 0020cc20 (293) from `0022f350` (same class; two compiles). `move v0,zero` / `daddiu v0,zero,1` with a trailing `andi 0xff`: `bool Hb() { return m210 ? true : false; }` members, nested ones included; `&&`, `!`, and `if/return` spellings are 11 to 50 lines worse. An empty `b` over an else arm: assign the same pointer copy in both arms (`r = s;`) and use the copy afterwards.
255. 0027c0b0 (352: screen rectangle, six matrices, five multiplies, three transforms) from the vector helpers in `0020e430`; four compiles.
     - Which register holds which matrix comes from the operand order of the asm, not from the inline's parameter order. Three addresses per multiply: operands `(d, a, b)`. The first multiply, with one address for source and destination, is a separate two-operand inline `(b, a)`.
     - `Set(&v, x, y, z, w)` (an inline with four stores) evaluates its arguments right to left, which gave the y-before-x load order; four plain assignments did not.
     - Six matrices as plain locals with explicit `f_001ebf40(&m)` calls (declared `m, a, b, ro, sc, tr`, called with `sc` before `ro`).
256. 003a6210 (356) from `003a7680`:
     - The one-pass flag loop is `static inline unsigned Get(int k, unsigned n) { unsigned bits = 0; unsigned i; for (i = 0; i < n; i++, k++) bits |= (unsigned char)f_00276fc0(&D_0037f850, k) << i; return bits; }` called as `Get(k, 1) != 0`; `i < 1` folds to `i == 0`. The `for (i = 0; i == 0; ..)` spelling is right in structure but swaps `k` and `bits`. Worth trying in every open draft that has `f_00276fc0`.
     - A constructor that takes `const E&` and copies both shorts to locals first gave the registers that shorts passed by value did not.
     - A branch that lands on an unconditional `b` (instead of going straight to its target) means the block had a statement that was dropped later as unused, here `cur = t[i].me;` in front of `break`. The masked diff is empty in that case; compare the branch targets in `match.py -v`.
257. 002d6860 (395) from `002ce100`:
     - Two address loads for one local around an asm inline (`addiu a1,v0,0x90; addiu a0,sp,0xa0; addiu v1,sp,0xa0`): take the matrix pointer first, `const M* m = &n->m90; Xf(&d, m, &d);`. `Xf(&d, &n->m90, &d)` swaps the registers; one shared pointer gives a single load.
     - A global read just before the last call but in a higher register than the temps around it (`lw v1,D; .. mfc1 v0`): name it, `GG* g = D_0037fe78; f(g->m1514, ..)`, or pass it to an inline. Inside the call expression it gets `v0` and the temps get `v1`.
     - `srl v1,v0,16; andi v0,v0,0xffff; sw; andi v0,v1,0xff` = `unsigned hi = (unsigned)x >> 16; x = x & 0xffff; y = hi & 0xff;`.
258. 0040d810 (414) from `00401f90`:
     - A hoisted global whose pointer is stepped in place (`lw v1,D; nop; loop: lbu v0,0x836(v1)`), while the hit reloads the global: read it through `((G*)*(int*)&D_0037f9b4)->m834[i].fl` in a do/while with `!= 0`. The plain read adds `move a0,v1` and moves the counter one register. `f_003a0e50.cpp` has the same loop.
     - Two objects of one class in different blocks came out in each other's stack slots. Moving the first block (test, object, both results) into its own inline with reference outputs swapped them back; moving only the object did not.
     - `slt at,a0,zero; beqz at; move v0,a0; move v0,zero` = `if (0 <= n) return n; return 0;`; `if (n < 0) return 0;` gives `bltz`.
259. 002d4940 (244) from `002cf910`, 001b7780 (446) from `001b6990`:
     - `mfc1 s1; addiu s1,s1,180` = two statements, `v = (int)(..); v += 180;`. In one expression the cast lands in `v0` first.
     - Pointers fed to an asm block: declare them in descending register order (last declared = `v0`), assign them in the order of the `addiu`s. The two orders are independent, so declare first and assign afterwards.
     - `lw a0,A; lw v1,B; sw a0,C; sw v1,D` with volatile globals = read both into locals, then store both.
     - `match.py` compares jump-table contents by now: a table that differs makes the function LOOSE, not EXACT. `tools/py/jumptables.py FILE` compares the tables alone.
260. 002a62b0 (475) from `203cd580`, 002a6c30 (619) from `002a62b0`:
     - `addiu t0,a0,8; lwc1 (t0)` for a member of an array element: indexed accessor returning a reference, `const V& Pt(const V* v, int i) { return v[i]; }`, then `V E(Pt(pv, 0).f[0], Pt(pv, 0).f[2], z)` with a constructor taking `const float&`.
     - No dead `addiu v0,sp,T` before a temporary's copy: pass the temporary as `const V&` straight into the inline that holds the asm. `&(const V&)F(..)` gives one, a second inline level gives two.
     - Slot groups of returned vectors go down one per wrapper level: change the number of wrappers on the one call until its slot fits; the top-level copy temporaries stay put if the outermost call stays in the main function.
     - Vector argument evaluated before a scalar expression: compute the scalar inside the inline (`Up2(const V& v, n, q, float r) { return ScD1(v, (1.0f + r) - Dot(n, q)); }`).
     - One `andi 0xff` on a compare result, not three: write the compare in the main function (`unsigned char bt = x * y <= 0.0f;`) and store it to the member. A bool-returning inline, a local and a constructor parameter add one each.
     - Best-hit pair: `struct Best { unsigned char hit; float d; .. }` with `unsigned char operator<(const Best& o) const { unsigned char r; if (hit == o.hit) r = d < o.d; else r = hit; return r; }`. Returning `unsigned char` keeps `andi; sltu; xori` in the final `!(none < best)`; returning from both arms folded it.
261. 00201a70 (423) from `0020c770`, 001d2250 (475) from `00231690`:
     - A vector stored to memory and then once more to a stack slot nobody reads: the assignment is `V operator=(const V&)` returning by value. Slots for these copies come after the named locals.
     - `lui v0; lui v1; addiu; addiu; lq (v0) .. lq (v1)`: take both global addresses into locals before the first use.
     - `if (a) return; if (b) return;` instead of `if (a || b) return;` when both tests branch straight to the end.
     - In-place `+=` whose result lands in two unread slots: `operator+=` ends with `V4 r(*this); return r;`.
     - `m4[n - 2].w` and `m4[n - 1].w` folded into one base with offsets `-0x54`/`-0x24` where retail computes both addresses: go through `const K& Rt(S* s, int i) { return s->m4[i]; }` and name the two floats in the order of the subtraction's second, then first operand.
     - A `nop` on the wrong side of `bltz`: write the null/default choice as `i >= 0 ? &a[i] : &dflt`.
262. 0039feb0 (471) from `003a1c30`:
     - `lui v1; addiu; lwc1 f2,(v1); lwc1 f1,4(v1); lwc1 f0,8(v1)` then three `swc1`: a plain copy of `struct { float v[3]; }`. With `float x, y, z` each member is copied on its own.
     - Nested lookup helpers that stay as calls (`jal` to an unresolved target): `#pragma always_inline on`.
     - A loop index stepped by 4 where retail shifts it on each pass: the accessor takes `int` and tests `(unsigned)i < 5`.
     - Loop index and fetched id in swapped registers, everything else exact: keep the index in a one-member iterator struct (`struct Cur { unsigned i; }`) declared after the id.
     - `daddiu t0,zero,1` tested through `andi 0xff`: copy the `bool` to an `unsigned char` after the loop and test that.
263. 002cfce0 (466) from `00297820` (find-or-create record, then one node per set bit of a mask):
     - `sltiu; bnez; nop; li -1` before `bgez`: put the range check in its own `Cl(unsigned)` inline (`if ((i < N) == 0) r = -1; else r = i;`) and call it from the index inline.
     - A `do { .. } while` in the source fixed three misplaced `nop`s and the target of the `default` branch of the switch inside the loop.
     - `lw a0,D` and `move s4,v0` in the wrong order in front of a call, nothing else: the callee's prototype. Its two id parameters are `unsigned`, not `int`, matching the locals passed.
     - 0-to-31 bit loop: `if (m & (1 << i)) switch (i)`.
264. 0039db10 (558) from `00401f90` (fills the widgets of a character page; lists of widget numbers ending in -1):
     - List copied to the stack, its first entry tested straight from `sp`, with that guard block at the end of the function: index the local array (`int i = 0; while (l.v[i] != -1) { ..; i++; }`), not a pointer. A list whose guard stays in place is `if (m.v[0] != -1) { int* q = m.v; do { .. } while (*q != -1); }`.
     - A tested value in `a1` instead of `v0`, everything else exact: the next call takes it as its second argument, on a path where the register is still live. The listing shows no `move`, so check virtual calls just after such a test for a missing argument.
     - A load in the delay slot of the branch that guards its use (`bnez v0; lw a0,0xc4(s5)`): read the pointer into a local before the `if`.
265. 002ef9c0 (190) from `00282940`:
     - Again a value in `a1` where ours is in `a0` (`sltu a1,zero,v0` for a bitfield store, then `jal`): the call after it takes that value as its second argument. Same cause as note 264. Before permuting registers, grep how matched files declare the callee.
     - `bnez v0; move s5,v0` with the pointer allocated between compiler temps: two variables, `X* d; X* o; if ((d = o = f()) == 0)`.
     - Callee-saved order wrong in a loop: declare `int k = 0; X* c;` outside and the fetched pointer inside the loop body.
266. 003ff900 (362), lookup and flag scan as in `003fcc20`:
     - Null-checked byte clear of stack arrays: `unsigned c[3] = {0};` works for `int` arrays too, not just `char` (notes 188 and the `kb[4]` one). A hand-written loop leaves two extra `nop`s per array.
     - `sltiu at,v0,2; bnez at`: write the test as `v > 1`; `v >= 2` gives `sltiu v0`.
     - One-pass bit loop that must survive: inline with an `unsigned n` parameter, `do .. while (h < n)`, and either an `int` counter or `opt_removeemptyloops off`; returning `int` as `m != 0` gives the `sltu v0,zero,s3`.
     - Callee-saved order in a table loop: walk the table with its own pointer (`int* cp = col;`) declared before the widget number.
     - `n = f(p) + g(p);` in place, not through an inline, when the sum gets a register of its own.
267. Batch 41 (48 of 50 exact; 203b04a0 and 203baaf0 followed later). A compare constant or tested value in an argument register is the argument of a call further on (203b1d00; same as notes 264 and 265):
     - 0030f1a0: matrix filled from floats, transposed, returned by value. Inner element loop wants all three of `int j; float* d; const float* p;` declared (counter first) with `p = ..; d = ..;` assigned the other way round, and the store written `float* x = &d[j]; *x = p[j];` so the destination address is formed first. Transpose with `sq s0..s3` in the prologue = GCC asm that uses $12-$19 by number and lists $16-$19 as clobbers.
     - 003fd4d0: `addu a2,index,base` for a named byte pointer into a member array = `(unsigned char*)(o->n + (int)o) + 0xf1`. Inline getter with a `unsigned` index parameter gives `sltiu`, returns int and is tested `(r & 0xff) == 0`.
     - 0026e270, 0026e8d0, 0026fd40, 0026ef10, 0026f5d0: one family (tween start), same source with the target object changed. 4-byte id struct passed by value `{uchar kind; bits 2,3,1,1,1; ..}`, `new` body from 0026ded0, `Ini()` inline returning -1/0, `delete` as a null-checked v00(1).
     - 0026e8d0: `addiu v0,zero,-0x201; and` on an unsigned short = `x = x & ~0x200;`. `x &= ~0x200` gives `andi 0xfdff`.
     - 0026ef10: three compares that all branch to one label = `&&` written out in the `if`; a bool inline adds a join block per term.
     - 003a0e50: "loop walks the global's pointer in v1, then the found branch loads the global again" = `((G*)*(int*)&D_0037f9b4)->m[i].f & 1` for the test and plain `D_0037f9b4->m[i].id` for the return (from 203fa800; note 226's two-spellings rule). With one spelling the found test also turns into `sltu; xori; bnez`. A `bne a1,v1` / `bne v1,a1` swap: compare the other way round.
     - 203ef350: `sltiu at,v,2; bnez at; daddiu v1,1; move v1,zero` = `bool r = true; if ((unsigned)(m - 1) > 1) r = false; return r;` (or `if (!(m == 1 || m == 2))`); `>= 2` puts the compare in v0. A by-value vector stored to two slots, first one dead: `v = u = f();` with `opt_dead_assignments off`. Here the `&&` chain of range checks IS a bool inline (a `beqz v0` join after each term).
     - 203cb520: list/range query (pieces from 203aaaf0, 2038f8f0). `add.s f4,f5,f4` with the constant in the higher register = `float t = 10.0f; float lim = rad + r->m104; lim = Ad(t, lim);` (`Ad` = plain two-operand inline; written in place the operands swap). f_00282f30's second parameter is unsigned.
     - 002c8070: `beqz a0,L; ..; b end; L: b end; nop` = `if (m) res = f(..); else res = 0;` where res is already 0: the assignment is dropped, its block stays. s-register order again from one declaration list (`Ev* e; X* o; int res;`) with the void* parameter copied into `e`.
     - 203ec920: after `opt_rotateloops on`, the loop walker and a short-lived object pointer were swapped: every local at function level, one `p` reused by all three calls. An inline setter made it worse.
     - 2039e030: `sltu v0,zero,p; beqz; ..; xori v0,v0,k; sltiu v0,v0,1; andi v0,0xff; bnez` = `(Is(p, k) & 0xff) == 0` with `static inline bool Is(P* p, int k) { return p != 0 && p->v01() == k; }`. An argument loaded before a call although only used after it = the pair is an inline with that value as parameter and the call's result in a local (`R4* q = f(..); return g(q->m20, id);`).
     - 003f93d0: declare all locals first and hill climb over the order (exact in the first batch of 24).
     - 002cd970: table clear loop needs its own walker (`E* q = o->tab; for (..; i++, q++)`), the "find free slot" inline does not.
     - 002cdd50: object with an array of 8 elements with constructor and destructor: write a real class (`struct E_00155990 { char p[8]; E_00155990(); virtual ~E_00155990(); };`, member `e[8]`) and the lines `//@ __ct__10E_00155990Fv at 0029c550`, `//@ __dt__10E_00155990Fv at 00285640`, `//@ __construct_array at 00141c30`, `//@ __destroy_arr at 00141bc0`. Calling the two helpers by hand shares the array address in an s-register, the compiler's own calls form it each time. The empty loop in front is the member `V m60[2]` with an empty V constructor.
     - 203bf090: GENERAL: delay slots left as `nop` although the next instruction could be moved up (`beqz at,..; nop; lui` in front of a jump table, `bnez ..; nop` at a loop foot, for the whole function) mean that somewhere in the function there is a `switch` that compiles to a compare tree with a separate branch to the default: a range case (`case 10 ... 18:`) or a two-way `switch (x & mask) { case 0: break; default: t = 1; break; }`. An `if` in its place fills the slots. (Not the only cause: the final sources of 203be210 and 203b00b0 hold no `switch`.) Seen in 203862d0, 004043d0, 203be210, 20395ff0, 20395520, 002d9c60 and 203b00b0.
     - 203bf090: `return a == true || b == true;` in a function that returns bool gives `xori; sltiu 1; bnez v0,<end>; .. xori; sltiu; b <end>` without `andi`; as int there is an extra `andi v0,0xff`.
     - 003182c0: `f_002a92a0(void*, int, int)`: with short parameters the loads come in another order.
     - 203e8750: `if (p != 0 && (Ne(p->f) & 0xff) == 0)` with a bool inline and the constant FLT_MAX on the left gives `li v1,1; c.eq; bc1f; move v1,zero; andi 0xff`.
     - 002cd630: `addiu a2,s4,0x14` in a delay slot and `move a2,zero` after it = `b == 0 ? 0 : &o->m14`. `dsll32 8; dsrl32 8; srl 16` = `(w & 0xffffff) >> 16`.
     - 002cf910: `bnez v0,X; nop; b end; nop; X: b end; li s2,1` in a case, and `b end; nop` where end is the next label = assignments of the value the variable already has: `v = 0` before the switch, `if ((x & 0x41) == 0) v = 0; else v = 1;` and `if (p) { v = ..; break; } else v = 0; break;`. The assignments go, their blocks stay.
     - 002cf910 and 00410680: `sq` of a quadword result into two stack slots = f_001ea360 returns the 16-byte class by value (`extern "C" V f_001ea360(V*);`, V with copy constructor and `V operator=(const V&)` returning *this) with `#pragma opt_dead_assignments off`. The order of the slots: temporaries of an inline that is expanded later lie lower, so put the statement in its own inline.
     - 00410680: `sll v1,v1,2` straight after `li v1,-1` without an alignment nop = index inline with ternary or early return (`if (i >= 0xc4) return -1; return i;`), not `r = i; if (..) r = -1;`.
     - 003a1230: flag from an inlined search used in two places as `(f & 0xff) == 0` (common subexpression, coloured after the strength reduction temporaries); `unsigned char in = f` gives another register order.
     - 0040ffb0: `andi v1,s1,0xff; beqz` = `(done & 0xff) != 0`.
     - 00295e20: a VOLATILE inline-asm float instruction anywhere in the function (`max.s` here, `__asm__ volatile`) stops common subexpressions being carried over calls: `sll v0,i,2; addu v0,v0,g` recomputed after each call. Plain `__asm__` kept `&g->m20[i]` in an s-register (15 structural lines off to 2). Loads for the two asm operands in the right order: name them first, `float a = w->x; float b = w->z; Max(a, b)`.
     - 00295e20: empty constructor loop over a member array (`addiu v1,v1,0x30; nop x4; bne`) needs `struct AE { E e[4]; AE() {} }` or a plain member with `#pragma opt_removeemptyloops off`; without the pragma this build removes it. Constructors are matched with `//@ __ct__1SFP1Xi = f_00295e20`.
     - 004033e0: `bnez s7,L; nop; b L; move s7,zero` = `r = t->m18[k]; if (r == 0) return 0; return r;` in an inline.
     - 00417a00: `sw v1,0x24(s0)` storing the register that was just compared = `int st = p->me4; if (st == 1) { a0->m24 = st; .. }`.
     - 00282940: loop `for (k = 0; (c = f(a1, k)) != 0; k++)` with the call at both ends; registers fell out of declaring `X* c; X* d; int k;` in front of it.
     - 203b1d00: the switch constant 1 sits in a2 because it is also the second argument of the first call of case 0: `v05(0xfaa, 1)`, not `v05(0xfaa)`. A compare constant in an argument register = look for a call that takes it (same in 203b4c20). It was the answer at 203c5490 too (note 268).
     - 203b1d00: pointer in a0 and flag in a1 (ours swapped), plus an alignment nop 20 instructions later, = `bool r; Id* p; r = false; p = a->m8->ma4;` in the inline: the flag is set before the pointer is loaded.
     - 203b1d00: `addiu s0,sp,..` before `lui v0,0x3f80` and each float loaded and stored in turn = inline `SetP(const PM& o) { x = o.x; .. w = 1.0f; }` taking the matrix column by reference.
     - 203d1650: `lw s3,0x394(sp)` for the list count although `&count` is already in s0 = the read goes through the raw offset, `Max(FIELD(int, &list, 0x314), 0)` (also 203f9c30). `opt_strength_reduction off` with explicit pointer loop `p = (C30*)((char*)p + 4)` for the one loop that walks a pointer, and `opt_dead_assignments off`.
     - 203d1650: registers of the second loop came right only when the loop was moved into its own inline and ITS declarations were climbed (`int bits; int j; L1* q; int c;`): a permutation of declarations in the outer function cannot move them past the variables of the first loop.
     - 203b04a0: `addiu s1,o,4; move a0,s1` for member nodes = named pointers `n1 = &o->a; f(n1); n1->vt = ..` declared in front of `o` in the outer function (the pointers then get the lower s-registers).
     - 203d2190: a global pointer that is read again although a copy of it is alive = make one of the two reads volatile: `Dm* p = *(Dm* volatile*)&D_0037f9b4; do { .. return D_0037f9b4->m834[i].id; .. } while`. The volatile belongs on the read whose value is walked (on the other read the addu operands swap). Second `lbu` of a bitfield byte before a bitfield store: test through `*(volatile unsigned char*)`.
     - 203d2190: `bne; addiu a0,s0,0x44` with the same addiu again at the target needs the bit-test inline to be expanded from the function body; one inline level deeper the argument is computed first.
     - 002d6f10: `sqrt.s` result in the register of the sum and the numerator loaded last = three locals: `float q = Sq(..); float n = *p; float k = n / q;`. `ang += Ang(v); ang = fmod(ang, K); if (ang < 0) ang += K;` written out, not through `Wrap(x)`.
     - 00386b60: index-of-object helper without an alignment nop: `static inline int Idx(X* p) { unsigned i = ((unsigned)p - (unsigned)D->m14) >> 7; if (i >= 0xc4) return -1; return i; }` (a separate `r` variable or `? :` adds a nop). Two moving pointers with the same start for one array: index one as `&pts[j * 2]` and the other as `&((Seg*)pts)[j].b`. A callee's struct result that must sit above the later inline temporaries: write `float ry = f_0028a3e0(a1, 0).y;` in the caller, not in an inline. `andi v0,rX,0xff; beqz` on a bool local = `if ((r & 0xff) != 0)`.
     - 003fcc20: loop with a saved copy of the outer index + constant: declare `int j; int* c; int id;` and set all three in the for header in that order; the pointer to the colour table is explicit.
     - 0012e3e0: reuse of f_001ef230's matrix refresh, with "t3" in the transpose clobber list, and `d = o->m150; sr = o->m90` taken from a `char*` base to get t8/a3.
     - 203b3a10: a vector constant copied into a light object field by field through its address = `static inline void Set(Lt* l, const V* v)` with `const volatile float* q` or `const F3&`, called as `Set(p, &V(0.0f, 0.0f, -10.0f))`.
     - 203b00b0 (exact): `xori; sltiu; movn x,zero,v0` is `return (k == 15) == false ? k : 0;` (true arm = the variable, false arm = 0, flag kept as a bool). `? 0 : k` and every `if` form give a branch. Second lesson: a pointer that must take the LOWER register is the optimiser's own temp, so do not name it: write `((Kv*)a0->m8c)->m60->Add(a0->m8c->m60->Lim())`. One of the two views has a `volatile` m60 (keeps the reload), the other a plain one; both volatile turns `m8c + 0x60` into a temp (`addiu`).
     - 0039ae00 (exact): `i + 12` used by two calls became one saved temp only with a different type from the loop counter: `unsigned j = i + 12;` (or `(unsigned)i + 12`, or `const int j`). `int j` and the bare expression are recomputed.
     - 203f9c30 (exact): list pointer / count swapped (a0/a2). Fetch the pointer through an inline getter (`Q0* q = Gq();`: the return value is numbered late, lower register) and declare the count first in the caller, passed as a parameter to the search inline.
     - 203c1a20 (exact): dead 16-byte copies stay without a pragma when the destination is a class with a user `operator=` on `__int128`; copy from the just-filled vector (`q.q = t.q; w = q;`), not from the temp, to keep one register. `andi s0,v0,0xff` then `andi s0,s0,0xff`: inline returning `unsigned char` with an `unsigned char` local set from an int 1. Float argument before the pointer in the prototype gives `mov.s f12; jal; addiu a0`.
     - 00410ad0 (exact): `move v0,zero; sw v0` next to `sw zero` is `a = Id(b = 0)` through an identity inline; the plain chained store folds to `sw zero`. New object: `void* t = new; Y* o = (Y*)t; if (t)` gives `beqz v0; move s,v0`. Constructor value taken as `const int&` is loaded after the base constructor call.
     - 002c3080 (exact): one-pass bit loop is a do-while with `while (i == 0)`, locals declared idx, mask, i. A test with xori/sltiu/beqz is `int f = g() == 4; if (f)`.
     - 001fed00 (exact): vector subtraction where the elements are read again each time: scalar inline with `const float&` parameters (`d = SF(a.f[0], t.f[0])`). mula/madd: `0.0001f * v + w`, with `w = 0.01f * x` in its own local.
     - 00272880 (exact): angle difference inline takes a and b by value and wraps them in place (copies to f12/f22 before the first fmod). `flags &= 0xff;` on the parameter plus an `unsigned` inline parameter removes the extra `andi`; test an `int r` with `(r & 0xff)`.
     - 203a2560 (exact): `float k = 1.0784219f; k *= len;` picks the destination register. 203d2de0 (exact): `0 <= a ? a : 0` gives movn.
     - 00297c30 (exact): two zeroed vectors both built before the first call; a store through `volatile char*` stops sharing of the string address; flag word copied with plain union copies.
     - 203b04a0 (10 register lines off here; exact since with real classes: `o = new (0) N8(a0->mc)`, members with a mapped constructor and a DECLARED destructor, compare note 371; no order gave it): the new node `o` always takes s0 (retail s2). By docs/sregs.md it is deferred, one neighbour too many. Loading `a0->mc` before the allocation gives s2/s1/s0 but moves the load.
     - 203baaf0 (4 + 31 off here; exact since: the partition loop written in the function body, not in an inline, the comparison one inline deeper, `int i` declared first, `Sw(a[m], a[i])` with the higher address first): quicksort. Parameters copied into locals declared after `int m` fix the s-registers; the partition loop still keeps i in v0 instead of a0.
268. MISSING ARGUMENTS. Check this first when only registers differ. Six drafts parked for days as allocation puzzles (002ee1c0, 002d4770, 203c5490, 002ebc90, 203b5580, 0038a160) were each one argument short:
     - Signature: a constant, a tested value or a pointer sits in a0-a3/t0-t3 in retail, in another register in ours, and the register is not written again before the next `jal`/`jalr`. There is no `move`, because the value is already where the callee wants it.
     - `li a2,-1; beq a1,a2` before `f_0030ab90(D, id)`: third argument -1. `li t0,1` as a switch constant: the fifth integer argument of the call in `case 1` is 1. `li a0,1` in a switch: `case 1` calls `f_003cec20(1)`. A record pointer in t0 while a virtual call takes a0-a3: it is the fifth argument.
     - The reverse shows too: retail AVOIDS a register that holds a parameter (203b5580 keeps `a1` untouched because `f_00239020` takes it).
     - How to check: grep the matched files for the callee's declaration and compare the argument count, then `python build/_hand/me_argscan.py` over the open drafts.
     - 0038a160 ending `b end; nop` before the outer `else`: the inner `if` has `else return;`.
269. 0040abd0 (344) from `0040d810` (item-use test: iterator over live objects, two record lookups,
     two local tables), 0013e910 (81):
     - A block of `lq`/`sq` (and a last `ld`/`sd`) from `D_...` to the stack is a local array with an
       initialiser: `Pr pr[11] = { {1,10}, .. };`. Stores into the copy right after it are the run-time
       values of the same initialiser: `{ {0x2c,999,s0}, .. , {0x31,mc,m4}, {0,0,0} }`; their constant
       slots read 0 in the data.
     - match.py calls such a function LOOSE when only the table address is missing. Compare the compiled
       table with retail's bytes first, then give the address: `//@ @155 at 0041a860`. The number
       changes with any edit above it, so do this last.
     - Ranking helpers that parse the two columns must count LOOSE as 0 off, not as a failed compile.
     - Loops over a table by index, `for (i = 0; tb[i].a != 0; i++)`, with `opt_rotateloops on`.
     - A clamped value that needs its own place in the declaration order: assign it directly in the
       function (`if (v < 0) y = 0; else if (mc < v) y = mc; else y = v;`), not through an inline.
     - 0013e910: note 268 with constants: `f_0013e8b0(a0, 4, s->mc)` although the callee reads one.
270. 0021c200 (592, never exact: 7 lines, one register swap; proven equal later, `equivalent/f_0021c200.cpp`, notes 349 and 379) from `0021be00`
     (evaluates a compressed quaternion curve):
     - `lh; dsll32 16; dsra32 16; addiu -1` (one sign extension of a loaded short): an inline taking
       `const short& n`. A `short n` parameter gives two extensions, a direct member read none.
     - Two key addresses evaluated left to right: locals first, `K* a = ..; K* b = ..; Dq(a, b);`.
     - A dead `addiu v0,sp,N` before an `lq/sq` copy is the reference returned by an inline: make
       `operator=` return `V&`, not `V`.
     - `v * s` whose result has a stack slot below later temporaries and one dead address: a small class
       with a scaling constructor, `struct Vs : V { Vs(const V& a, float s) {..} };` and
       `Vs operator*(..) { return Vs(a, s); }`.
     - An inline returning a class keeps its return pointer on the stack (`sw v1,N(sp) .. addiu a0,sp,N;
       lw a1,N(sp); .. ; lw v1,(a0)`) only when it cannot be reduced to one expression. A local object
       with an empty destructor, or a condition on a constant parameter, does that and leaves no code.
     - A local copy of an argument (`K* k = s->m4; return Kf(k);`) moves its register behind the return
       pointer's.
271. 003fea00 (479) from `002f9b00` (menu buttons: equip, cancel, remove, pages), 00281d90 (186) from
     `00282940`:
     - A flag that keeps its own register and feeds a `movz`: `one = false; if (a != 1) goto no; if (!b)
       goto no; one = true; no: x = 0; n = one ? 1 : 2;`. With `&&` or nested ifs the flag becomes an
       expression; without a statement between flag and `?:` it is merged into branches.
     - Same address rebuilt twice from a kept `i << 4`: write one sum with `(int)a0` and the other with
       `(unsigned)a0`, so only the shift is shared. Write the shift inline: as a variable it gets a lower
       number than the compiler's own temporary and loses its register.
     - The type of a `?:` result moves its register: `unsigned n = one ? 1 : 2;` against `int n`.
     - `slti at,v,0; bnez`: `v > -1`. `sltiu v1,n,2; beqz v1`: an inline returning `int`.
     - `sltu v0,zero,v0; beqz; b exit`: `int h = p->m58 != 0; if (h) return -1;`.
272. 0021a2b0 (505, exact since; the last block, 63 lines off here, was the spelling of the getters, note 332). Same
     function as `0021be00` for packed 24-bit keys (decoders of note 210):
     - Return pointer kept on the stack: a guard object with an empty destructor takes a stack slot itself, a
       condition on a constant argument does not. Pick by the slot number retail uses.
     - Slot address created last and the pointer re-read early: explicit form `Key(Q* volatile out, K* k)`,
       stored through `static inline Q& Lh(Q* volatile& p) { return *p; }`, then `{ Q* volatile* p = &out; *p; }`.
     - Key address computed before the return pointer is stored: `Key(out, At(s, s->m1c))` with
       `At(S*, const short& n)`; computing it inside the helper changes every register.
     - A key's bytes must be members of the 12-byte key itself; a 3-byte sub-struct adds an `addiu` per component.
     - `sub.s f1,f0,f1` for `1 - dot`: `float d = dot; d = 1.0f - d;`. `sub.s f0,f0,f1`: one expression.
     - An unused `div.s` stays in the code: `float u = U(..);` at the top, assigned again before its use.
     - Did not move the last block in these trials: accessors, declaration order, volatile or plain sqrt, decoder spelling. The solution was a getter spelling all the same, but at two single places only (note 332): times of the dead first division through `int i = T(); return (float)i;`, the first component with its bytes or-ed in place.
273. 203ce180 (504) with the vector helpers of `002a62b0` (nearest collision edge to a point, builds a result object):
     - Stack slots of inlined helpers are grouped by the number of wrapper calls around them, then in program
       order. Read the slot list first and give each helper the wrapper count of its group; being an argument
       of another call does not count.
     - Every wrapper that returns the class adds one unused `addiu v1,sp,N`. A derived class whose constructor
       does the work, `struct Vy : V { Vy(const V& a, const float& y) { V r(a); r.f[1] = y; q = r.q; } };`
       behind one wrapper, gives the depth without that extra address.
     - `V r(n)` copied after the dot product: `float w = -Dot(n, p); V r(n); r.f[3] = w;`.
     - Two results compared later in order d1, d2 but with d2's operands in the higher registers: d2 is
       computed first.
     - `addiu a3,sp,N; lwc1 f0,(a3)` for a component of a local: helper takes the whole vector by reference and
       reads through `const float* y = &p.f[1];`.
     - A lone `sb zero` to a slot at the top of the frame: volatile byte in a 4-byte struct local of an inline.
     - Put compile failures apart when ranking variants (me_75n.py `show`): an empty diff looks like a match.
274. 203c4240 (559) and 00385f60 (625), both written in one go from the helpers of matched neighbours
     (`203a2560`, `00386b60`, `0028ae60`):
     - Parameters in the lowest s registers (`x` s0, `s` s1): take them as `void*` and cast-copy them into locals
       declared last: `s = (char*)a0; x = (X*)a1;`.
     - `beqz v0,..; move s0,v0` after an allocation (test before the copy): `if ((w = (W*)alloc()) != 0)`.
     - An extra `andi` when a byte variable is passed to an int parameter right after being loaded: pass the
       memory expression again (`k = h[3]; Trace(.., h[3])`), the optimiser reuses the register without it.
     - `sq` of the same value to two slots after a call filling a third: `*(q*)&u = *(q*)r = *(q*)&t` in an inline.
     - A struct whose first word is read bytewise but copied with `lw/sw`: declare it `int`, read `((u8*)&h)[n]`.
     - An unused `V` local is dropped, `V o[2]` with only the first used keeps its 32 bytes.
     - A result variable reused for a second angle (`w = K - w`) shows as `sub.s f20,f0,f20`.
275. 00135560 (840, the disc streaming thread) from its matched sibling `00134f60` (same object, same wait/signal
     helpers); first draft 65 lines off:
     - `if (f())` at the head of a loop with several back-edges comes out as `sltu v0,zero,v0; xori 1; bnez` with
       the arms swapped; `if (f() != 0)` there stays `beqz`. Pragmas and the way the loop is written (for, goto,
       continue) make no difference. Here the signal helper has `!= 0`, the poll helper does not.
     - `slt; xori 1` on both arms joined without `andi` and with the arms padded:
       `bool Ge(int r) { return r >= 0; }` and `int Poll(int* p) { if (f()) return Ge(a(*p)); else return Ge(b(*p)); }`.
     - A field tested and then loaded again for the call (`lw v0; bltz v0; lw a0`): the field is volatile; the
       value just stored is tested through a local.
     - Two loads for the last call arguments in swapped order: read one through the other signedness
       (`*(int*)&d->md9a0`).
     - Load order `cb`, `arg` in the source gives retail's order when the declarations are in the same order.
276. **Screen shape packets** (001da350 433, 001daa20 458, 001db150 638 solved; 001d97f0 463 two lines off here, exact since, note 367): start from
     `src/ovl_1a2380/f_001da350.cpp`, the helpers `XY`, `Mul` and the tag struct `G` fit all of them (001daa20
     matched on the first try with them). `opt_rotateloops on`.
     - Coordinates that are both summed before either is converted (`add f3; add f1; mul f0,f2,f3; cvt; mfc1; mul..`):
       one pair of variables assigned twice in the loop, `u = ..; w = ..; p[1] = XY(u, w); u = ..; w = ..;`. The
       first use keeps the variables, the second is folded into the plain form. Two loops need two pairs.
     - Two packet steps that retail does not merge into one `addiu`: `p = (u64*)((int)p + 0x10);` for the first.
     - A later loop over the same range takes its own counter (`int j`).
     - Inner loop with the guard as `slt at,zero,n; beqz at` and the counter cleared well before it:
       `int j = 0;` early, then `if (0 < n) { do { .. j++; } while (j < n); }`.
     - Spilled 64-bit values get their slots in order of first use; an inline call for the second one can turn the
       order round, writing its body out (`long e = ..; long f = ..;`) turns it back.
     - 001d97f0 (exact since, note 367: `f_001e8d30` takes the float FIRST, `(float, V*)`): `mov.s f12,f22` should come before `addiu a0,sp,0x130` ahead of the second f_001e8d30 call.
       Without effect: temporaries for the angle, every place for the pointer step, pragmas. The trial of the parameter order by cast recorded here missed the solution: change the prototype itself.
       Draft: build/_hand/me_001d97f0.cpp.

- **277. 001dbbe0 (723, lens flare, exact in five rounds from a whole-function draft 186 lines off).**
     - A 64-bit constant with two halves (`0x32000000 | (1UL << 32)`): stored directly, it takes an early low register; put in a local first (`u64 h = ..; *p++ = h;`, or an inline returning a local) it is built in v0/v1 and lands in the last free t register.
     - `lwc1 f12; lwc1 f13; lw a2`: the floats come before the integer argument in the prototype (`f(u64*, float, float, unsigned, ..)`). The registers are the same either way, only the load order tells.
     - `addiu a1,s0,0x90` ahead of `addiu a0,sp,..` for a by-value return: the argument is a local pointer set just before the call (`M* cm = &c->m90; inv = f(cm);`).
     - A list loop with the end test at the top and a `b` at the bottom: `for (;;) { if (End(s, e)) break; .. e = e->m8; }` with `End` returning true/false from an `if`.
     - Work done in front of an early `return` by the listing belongs in front of it in the source (`al = cs * (k * cs); if (cs < 0.0f) return;`).

- **278. 001e4b40 (665) and 001e55b0 (896), light pickers, both exact.** One was drafted from the other's finished source; types and helpers carried over.
     - VU maths that the compiler has scheduled other instructions into (`addiu v1,sp,..`, `mul.s`, `lbu` between the `v...` lines) is an `asm { }` block; `__asm__ volatile` text stays in one piece. Split it into a load step and a work step when an `addiu` for the result sits between them: `asm { lqc2 .. } V* p = &t; asm { vsub .. }`. 001e55b0: 478 lines off as text, 312 as blocks.
     - `if (l->m280 < g)` with the f registers rotated: name the range, the limit and the result in that order (`float r = l->m268, t, g; g = P0(r, ..); t = l->m280; if (!(t < g)) continue;`). The last one declared gets the lowest register, for floats too.
     - A parameter and a counter share an s register one below the count: copy the parameter into a local declared last (`unsigned mask = mask_;`) and declare the count before it.
     - `addiu a2,s0,0x90; addiu a1,a2,0x10; lwc1 4(a1)` (row addresses built on the matrix pointer) = the helper takes the matrix by reference. By pointer the address folds to `s0+0xa0`.
     - Loop ends with `slt v1,n,max; bnez top; nop; b out` = `if (!(n < max)) break; continue;`. `if (n < max) continue; break;` turns the test round.
     - `sq t5,(obj); sq t5,(sp)` without a `paddub`: assign from a pointer to the source (`V* q = &l->m240; s->m210[i] = *q;`).

- **279. 0031eca0 (652, menu cursor update, exact on the second compile: 176, then 0).**
     - Button masks read from `unsigned short` globals and then edited (`andi v1,s1,0xff0f; move s1,v1`) live in `int` locals; `unsigned short` locals add an `andi ..,0xffff` after every edit.
     - s registers follow one declaration list at the top: `Node* k; int b; int t; Node* cur;` with the parameter first, `cur` lowest.
     - `sltu v1,zero,v1` after a one-bit field, then a branch = `static inline bool Wide() { if (p->wide) return true; return false; }`.
     - `lw s4,X(s3)` in a call's delay slot and `sw s4,X(s3)` after it = the field is saved round the call: `k = s->m458; call(); s->m458 = k;`.

- **280. 0020ec20 (378, model packet buffers, exact on the second round: 68, then 0).**
     - `slti at,k,3; bnez at` at the bottom of a loop from 1 to 2 = `k <= 2`; `k < 3` puts the test in a t register.
     - `addu v0,s2,v0` (object first, then the scaled index) with the field offset in the store: index the object, not the array: `*(u64*)((char*)s + i * 16 + 0x650)`. `s->m650[i]` adds the other way round.
     - A pointer worked out in the delay slot of the test that guards it (`beqz v0; addu v1,s1,v0`) is set before the `if`.
     - Eight `sb zero` per turn of a 32-step loop is the compiler unrolling a plain byte loop under `opt_rotateloops on`.

- **281. 001ed570 (756, draw chains of a skinned model, exact after seven rounds: 359, 274, 140, 33, 8, 0).** Most values are spilled, so stack slots were the main clue.
     - Spill slots follow the order variables are numbered: locals in declaration order first, then values the optimiser makes (tests hoisted out of the loop, pointers from indexed arrays). A slot below the hoisted tests is therefore an index in the source (`ptrs[c]`, `lens[c]`, `c++`), not a pointer variable. Two values that look like a struct (`0x138`, `0x13c`) were two plain locals; a real struct was split up and numbered after everything else.
     - One loop under `opt_rotateloops on` that still starts with `b test` = its end test is an inline of the form `if (s == l) return true; return false;`. A plain comparison is turned round like the others.
     - Loops that send several blocks were straight code, not a helper: values such as `(nv + 3) / 4` are worked out after the first store, so write the expression where it is used and let the compiler share it.
     - Statement order decides `lui`/`lbu` placement: the packet pointer is set right after `s->m84 = -1`, `s->m84++` comes before the new address, and `used = 0` after the batch fields.

- **282. 002bf790 (385, nearest point on a set of camera paths, exact: 289, 204, 136, 108, 61, 11, 3, 0).** Before sweeping optimiser switches, try VU helpers as one GCC `__asm__ volatile`.
     - One such block in the function gives all of these at once, and no pragma is needed: `sll rX, zero, 5` and `daddiu 0x20; addu sp` as pointer starts, an empty constructor loop with nops, counters that are only incremented kept in stack slots, `9.0f` reloaded on each pass, `k << 5` worked out again after a join, an `&&`/`||` result built as a 0/1 value. With `asm { }` blocks the same signs look like six switches turned off (propagation, loop invariants, strength reduction, empty loops, dead assignments, lifetimes); that only reached 136.
     - A counter that is only incremented and sits in a spill slot is a plain local; it loses its register because it has the fewest uses.
     - Scratch slot order separates call depth: two distance calls lower than the third = those two go through one more inline (`Far(node, pos)`).
     - `sltu v1, zero, j; xori v1, 1` with no `andi 0xff` = an `int` inline returning `(j != 0) ^ 1`; `!j` and `j == 0` give `xor; sltiu` or add the mask. The path-end test is a method on the path (`Closed(j, last)`).
     - A field compared and then loaded again straight into its register (`lh a0; ...; lh s7`) = a `volatile` member.

- **283. 002982d0 (729, follower with eased rates and turn limits, exact: 574, 264, 46, 24, 20, 15, 11, 9, 8, 0) and 00292cd0 (374, exact: 86, 0).**
     - A bit read out of a float field (`lwc1; swc1 (v0); lbu 2(v0)`) = copy the whole union, `FB fb = *(FB*)&b->m8;` returned from a small inline, then `.s.hit`. Storing the float into a union or through a cast gives the same instructions with the object and the pointer in each other's registers. Look at how a matched neighbour reads the same field before varying it.
     - An assignment operator that returns `V` by value costs a stack slot at each use; when the frame is 0x10 too big and the only assignments are plain ones, return `void`.
     - `abs.s f12, f2` = the result goes into a scratch float that is also the first argument of the angle calls: one `t` declared in the outer function and passed by reference to the inlines. No other matched function has it.
     - `x = dx*dx + dz*dz` built in the parameter of a length inline (`Hyp(x, z) { x = ..; return Sqrt(x); }`) puts the sum and `dx` in f13.
     - The order of the inputs in a VU block sets the order of the `addiu` lines before it.
     - The rate `D * s->m144` with the field in the higher register: put the field in a local first.
     - 00292cd0: an unsigned trip count in an unrolled pointer loop (`srl`, `sltiu`) = `(unsigned)p < (unsigned)&list[max - 1]`; a bound written in the condition gives the repeated start call; `slti at, x, 100; bnez` = `x > 99`; `cnt >= 0 ? cnt : -cnt` for `bgez`; `bool few = f(..); if (few)` for `sltu; beqz`; needs `opt_rotateloops on`.

- **284. 002f4a70 (566, two-layer fading effect, exact: 364, 88, 76, 0).** Alpha values shifted to the top byte and joined with a 64-bit colour (`dsll32 8; dsrl32 8; or a2, s2, v0` with nothing between): make the local a `u64` holding `(int)((unsigned)f << 24)`, and pass it as `u64`. An `int` local gives an extra `dsll32; dsra32`, and the compiler then works out the second value first. A quad's colour word is `m18 & 0xffffff | a` with `a` unsigned. Declare `int i;` before `int n` when the counter should sit one register above the limit.

- **285. Batch 42 (41 of 50 exact, 11,060 instructions; of the nine open then, 002c7550, 002d8450, 002ec180, 00310fc0, 003f6290, 2039fa20 and 203c3830 are exact since, 0029f270 and 002b0ea0 proven equal).** A float's place in a callee's prototype shows only in the order the arguments are set up; check that first when just that order or f12 is off.
     - 203cafd0: volatile and plain `sqrt.s` can coexist in one function. `if (dist <= 0.8f * o->m8)` where retail loads m8 and multiplies BEFORE the subtractions, although the product is the right operand: the second distance uses non-volatile `__asm__ ("sqrt.s %0, %1" ..)`, so the scheduler may lift the later load over it. The first distance in the same function needs the volatile one (a volatile asm somewhere keeps `sp` offsets from being hoisted into registers). Naming the product or passing it first gives the right place but the wrong f-registers.
     - 203cafd0: `c.olt; bc1t` against `c.ole; bc1f` with everything else equal: `K >= d` is compiled as `!(K < d)`; write `d <= K`.
     - 203c2f20: loop pointer in s4 and the first of two compared call results in s1 (ours swapped): do not name the first result, write `if ((unsigned)o->v28() < (unsigned)o->v29())`.
     - 203bc9f0: list helper `E* e[2]; e[0] = Find();` + rectangle and projected points as float structs aligned 16; min/max as volatile asm taking `const float&` and reading both into locals first gives one pair of loads per min/max.
     - 0038bff0 (exact): a value read back through a bit-field union with `addiu v1,sp,N; swc1 f0,(v1)` and one alignment nop is a union RETURNED BY VALUE from an inline (`static inline Lv Gv(E* e) { return *(Lv*)&e->f; }  Gv(e).t.lv`). A null check of a local's address that retail keeps (`addiu a0,sp,N; beqz a0`) needs the out-pointer inline to start with an early return: `if (i >= 0x30) return; if (a != 0) *a = ..; if (b != 0) *b = ..;`; `if (i < 0x30) { .. }` folds it. One-pass loop with `unsigned i; i <= 0`.
     - 203f97b0 (exact): only the frame was 0x20 too large, with six unused words between the stack home of a spilled parameter and an address-taken local. Cause: parameter declared `unsigned id` but passed to `int` callees (hidden conversion temporaries). `int id` closed it.
     - 203be210 (exact): `e = First(); if (!e) break; continue;` inside `if (e) for (;;) { .. }` gives retail's `bnez e,<top>; nop; b <end>`; a `while (e)` with if/else arms merges the test at the bottom.
     - 203bcc40 (exact): list walk needs `Eq(l, n) == 0` with an int-returning inline for one test and `!Eq(a0->mc, n)` (field re-read) for the second; `int x = a0->m20; if (x) { unsigned char c = x - 1; ..` drops the extra andi.
     - 20395030 (exact): `lw v0,n; sltu; .. lw a1,n` (count loaded twice, no CSE): the accessor reads it through a volatile view (`*(volatile int*)&idx`) in one of the two inlines. `r > 3u` gives `sltiu at,r,4`.
     - 002ba200 (exact): register order in nested loops came from a declaration-order climb with ONE shared `I* id; int i; int j; int k;` at the top and k computed inside the if, in the exact source as two statements `k = i * 2; k += j;` (`k = i * 2 + j` swaps the addu operands).
     - 00409be0 (exact): three copies of a counting loop with the walking pointer below the counter: `for (unsigned i = 0; ..)` declared in each loop, not one shared i.
     - 002d63e0 (exact): `cvt` straight into f12 = named `float a; float b; p++; a /= 100.0f; f(o, a, b);`.
     - 203cc050 (exact): helper body moved to an inline `Up(S*)`; `t -= r * K` there keeps the product in its own register.
     - 00283500: loop with an extra offset walker: `m = 0; if (m < n) { o = 0; do { ..; m++; o += 4; } while (m < n); }` puts the second `move s,zero` after the entry test.
     - 203bd230/2039e640: `FIELD(E*, &q, 0x310) = e` and `FIELD(int, &q, 0x314)` on the list object avoid an address register that `q.n = e` creates (203bd230 needs both; 2039e640 only the count, it does have `q.n = a0->m0`).
     - 002901d0: ascending `beq 1; beq 2; bne 3` = `if (w==1) goto y; if (w==2) goto y; if (w==3) { y: ..}` (an `||` chain is merged into a range test).
     - 0031dfc0: `#pragma opt_propagation off`, with the later-loaded float declared before the others.
     - 002c55e0: an argument loaded early: read it as `*(int*)&e->m4` / declare the callee's parameter unsigned short.
     - 203e4c20: a 12-byte vector went to the top of the frame; 16 bytes with `w` never written puts it below the 0x20/0x14 tables. `x &= 0x7fffffffUL` gives `lw; dsll32 1; dsrl32 1; sw`.
     - 203e0380: declare `float w` together with the distance chain instead of using a distance inline.
     - 203a0150: right code but wrong stack slots and frame 0x10 short: wrap the whole call in one more inline that takes the iterator (`static inline V Cb(It* i) { return Mul(f(i), Arg(i->e)); }`), with the vector operators returning copies. Branching clamp `slt at,v,zero; bnez` = `if (!(0 > i)) return i; return 0;`.
     - 203c0320: argument setup order shows the prototype: `f12` set before `addiu a1` = `(float, V*, int, int)`. `mov.s f1,f1` = a store followed at once by a reload of the same slot. `addiu v0,sp,K; swc1 0(v0); lbu 2(v0)` = `static inline A8* Set2(A8* d, const A8& f) { *d = f; return d; }` with `Set2(&w, m)->b`. `float o = u; u = o - D; v(o);` puts the subtraction in the jalr delay slot.
     - 0027edb0: packet writer with `p += 2`: `opt_propagation off` gives `addiu v0,v0,0x10; move a1,v0`; the size loop is `if (w > 2) do { k <<= 1; tw++; } while (k < w);`.
     - 002d0760: the float's place in each prototype differs between callee pairs of one function; check each call separately. Compute the flag word (`int g = (fl | bit) | 0xe;`) before the `if`.
     - 002d4090: assigning to a local that already exists (`old = Nn(n); x = u & 0xff;`) fixes a swap of saved registers. `unsigned k = *p++; b = (k >> 8) & 0xff; k &= 0xff;`.
     - 0022ec80: row pointers `const Q4* a = &m[0]; b = &m[1]; c = &m[2];` give `addiu` of every row before `lwc1 0xc(row)`; the declaration order of the three picks the registers (001bb370 needs c, b, a). An inline that copies its parameters into locals keeps the separate `addiu` for VU operands.
     - 001d8ec0: bilinear height. Four separate named floats, `float b = dz - fz; float a = dx - fx;` and the denominator written directly, `(..) / (dx * dz)`, not in a named variable.
     - 001bb370: `move a0,sN` / `mov.s f12` order fixed by float-first prototype `V f(float, V*, V*)` with the pointer argument in a named local before the call. An in-place matrix transpose `Trp(&m, &m)` needs the output address in its own local declared before the row-pointer inline. Constant loaded in the middle of a VU block (`lui v1` between two vmaddz / vwaitq): split the asm there.
     - 001f5bd0: clip test, 386 instructions of mostly VU code, is C with volatile asm inlines (the scalar parts are plain `if (x > k) f |= 1; else if (x < -k) f |= 2;`). `addiu v0,a0,off` in front of a `cfc2` = the cfc2 is inside the asm that takes the pointer. Do not build asm strings with `#arg` macros: this compiler splits them wrongly ("undefined identifier 'vf'"); expand them first.
     - 00310fc0 (exact since: the coordinates are converted in place by `Uz(P*, int& a, int& b, int f)` as in 0030d1f0, and the flag is `unsigned fl = Fl(a3) != 0`; before that registers only, flag in t3 where retail has t4): loads of all arguments in source order need locals; an inline called with several loads as arguments evaluates them last to first. `t->m3c` loaded after a global in `global - t->m3c` = `static inline int Zs(T* t, int d) { return d - t->m3c; }` with `Zs(a2, G)`. `opt_dead_assignments off` keeps the order of the four `lhu` loads.
     - 003f6290 (exact since, note 371: `#pragma exceptions on` with real classes that have declared destructors; the unwinder needs the copy of `this`): same dead move as note 230; the rest is right in `build/_hand/u42_003f6290_best.cpp`. 56 loop and `this` forms with 10 pragmas, 12 more constructor forms with 6 pragmas, and every single pragma never produced the dead move, because `exceptions on` does nothing without such classes.
     - 002d8450 (exact since, note 376): the zero-extension around `mc |= v` is the trace of a general bit setter called with the mask 0xffffffff, `mc &= ~m; mc |= v & m;`. The final source has `opt_dead_assignments off`, not `opt_propagation off`, which looked best here (4+1).

- **286. 001b2240 (762, movie frame packets, never exact: 670 to 7 lines; proven equal later in another reading, `equivalent/f_001b2240.cpp`, note 381).** Packet macros instead of inlines (608 to 380); `opt_lifetimes off` with `opt_rotateloops on`; the cursor stepped through an int cast (`p = (u64*)((int)p + 16)`), which stops the compiler merging steps. Changing a loop constant from `long` to `u64` removed 127 of 149 lines. Reusing one `int x` for the corner and the joined xy word fixed the register rotation and left one extra `dsll32; dsra32` (draft `me_001b2240_n.cpp`), but it is WRONG code, a register trick: retail joins x and y in 64 bits (note 381).
- **287. Three functions exact in two to seven rounds each: 001291a0 (520), 003fdbf0 (656), 20387fe0 (678).**
    - Bit-field at an offset: a real struct member (`a0->m160.fb.fbp = ...`), not a cast pointer. The cast makes the compiler keep the field's address in a saved register. Index arrays in place (`a0->b[i].x`) when retail uses the full offset from a stepped base.
    - `move a2,s3` for a halfword value means both the caller's variable and the callee's parameter are `short`.
    - A spilled variable gets a 16-byte slot (0xb0, 0xc0) while a spilled byte parameter sits at the end of the frame (0xdf). Do not turn the first kind into an array or struct.
    - A constant hoisted out of a loop that retail reloads at each use: mask it first in the inline (`v &= 0x80000000; e->mc |= v;`). Indices used by several calls are named locals (`int A = i + 8;`), a separate set per loop, last declared = lowest register.
    - A local computed in two switch cases belongs inside each case's block. Declared at the top it took s2 and pushed the parameters up (114 lines).
    - `max.s` must be `__asm__ volatile` with a separate result (`"=f"(r) : "f"(x), "f"(y)`). Without volatile, values were carried over calls.
    - `f *= k; { float p = atk->m14; f *= p; }`: naming the second factor after the first multiply gives it the higher float register.

288. **0040b420** (566, menu objects, five rounds: 130, 124, 36, 0). A middle-class constructor inlined into three derived ones.
     - `move s0,s2` with the fields written through s0 and the derived fields through s2: the constructor inline changes its own pointer. Write it as `Mid* t = t0; f(t0); ...` and step `t` in the clearing loop.
     - Five stores per pass with `addiu i,i,5; addiu p,p,0x14` and no remainder code = the source clears five words per pass by hand. `for (i < 10) m[i] = 0` unrolls the same way but keeps a second pointer.
289. **002c3700** (751, second half of `002c3080`, four rounds: 100, 79, 79, 0). Take types and inlines from the matched sibling first.
     - All loads and conversions before all stores = a setter taking `float` parameters (`Set(v.x, v.y, v.z)`), casts inside.
     - A looked-up pointer in the wrong saved register, unmoved by declaration order: put a second inline around the lookup (`X* Fnd(int i) { return D->At(i); }`). The outer variable then gets its own number.
290. **002d9c60** (594, command handler, three rounds: 31, 1, 0). Nine list objects on the stack, each in `static inline Ob* Find(X* x) { Q q; return f(&q, x); }`.
     - Bit-field word copied through a float register: `U G() { return mc; }`, set the bit, `St(U u) { mc.w = u.w; }`, with `union U { Bi b; float f; int w; }`.
     - Count read straight from the stack while the element test reads through a pointer: `FIELD(int, this, 0x314)` in the count, the member in `At`.
     - `opt_strength_reduction off` for the `sll; addu sp` index form.
291. **002f36f0** (680, condition checker, nine rounds: 133, 92, 42, 30, 20, 9, 2, 0).
     - `daddiu v0,1 .. andi 0xff; bnez`: a `bool` inline tested as `(Any() & 0xff) != 0`. An unsigned char cast loses the mask.
     - `sltu v0,zero,x; beqz`: `int b = p->Busy(); if (b)`.
     - `slti at,v,3`: write `v > 2`, not `v >= 3` or `3 <= v`.
     - Empty-list test `lw v1,0x280(p); addiu p,p,0x280; xor`: member functions of the owner (`m280.n == &m280`), not of the list head.
     - The same byte read twice with no store between: read it once as `*(unsigned char*)p`.
     - One `nop` that looks like padding may be an unfilled delay slot: retail read the second operand before the first test (`int w = y->mc8; if (y->t != 0 && w != -1)`).
     - Counter and pointer registers swapped: declare the counter outside and pass it to the inline as `int&`.

292. **002add90** (482, level-up, four rounds: 193, 8, 8, 0). `opt_rotateloops on`.
     - `lbu a0; andi t0,a0,0xff`: a getter returning `int`, assigned to an `unsigned char`.
     - Two loads of a sum in the wrong order, unmoved by the way the sum is written: move the whole statement. Here the sum had to come before the copy of the level.
293. **00310160** (515, rotated sprite, never exact: 222 lines, 25 structural, after twelve rounds; proven equal later, `equivalent/f_00310160.cpp`).
     - Settled: `f >= 0 ? f : -f` as a template inline gives `c.olt.s; bc1t` with the negate out of line; `w *= Ab(sx)` (int times float in place) instead of written-out casts; the rotation as `Rot(c, s, x, y, int&, int&)`.
     - Not settled: `a` in s0 below `z` in s1, the global loaded before `a->m10`, `sy` below the temporary. Declaration order, scopes, a member function, 19 single pragmas and the `Zs(S*, int d)` form did not move them.
294. **0020b3d0** (493, sorted draw list, four rounds: 90, 24, 10, 0). Allocation macro and structs came from `0020cc20`.
     - `v?38` in a listing is `vcallms`: address = bits 6 to 20 times 8.
     - Inputs of an inline asm take registers in list order. With only two registers swapped, permute the list (`"r"(d), "r"(a), "r"(b)`) before anything else.
     - `cfc2.i` in its own statement when retail puts an address load after it.
     - Zero masked differences but not exact = a branch target. Here the null check stood outside the `if`.
295. **0021cd90** (511, keyframed rotation, seven rounds: 55, 35, 6, 4, 2, 2, 0). Curve code from the simpler sibling `0021cb40`.
     - The result variable of a curve is the parameter itself: `u = h + g * a->m8 + k * b->m4; f(.., u)` keeps f12 throughout.
     - Named key times (`float ta = a->t, tb = b->t;`) fix the load order of a slope.
     - A float in the next register up although the lower one looks free: at that point in the source the lower one was still in use. `m = u - 1.0f` had to be written before the last use of the constant 1.0.

296. **203d6320** (484, enemy trigger check, five rounds: 90, 32, 19, 6, 0). List class, angle wrap and distance helper came from `203a0150`, `203dd5c0` and `20394840`.
     - Another missing argument: the mode constant sat in a1 before `f_00387c10(q)`, because the call is `f_00387c10(q, mode)`. `203b00b0` already called it with two.
     - Two switch cases that differ only in one constant are one inline taking that constant.
     - `c.olt.s f0,f1; bc1t` out of an early exit: write `if (0.0f < x) break;`, not `x > 0.0f`.
297. **002ceee0** (632, effect command, six rounds: 213, 235, 223, 216, 21, 0).
     - `if (t)` on an `unsigned short` tests the variable; `if (t != 0)` tests a masked copy, which a loop hoists into a register of its own. Retail had both the raw and the masked value in saved registers. This one change removed 183 lines, including saved registers all over the function that no declaration order had moved.
     - List iterators that cast to a second base (`c ? c + 0x840 : 0` before the call, `- 0x840` after): `static_cast` on a class with two bases. As a macro the loop variable is updated in place; as an inline it goes through a copy.
     - `do { } while (i < 2)` for a loop without the jump to its test while every other loop in the file has one.

298. **00302840** (531, builds an image packet: header, palette upload, pixel upload; six rounds: 125, 155, 122, 119, 12, 0).
     - The size being added up and the pointer that later writes the block share one saved register but are two variables (`off` before the allocation, `p` after). Merged into one variable the registers never came right.
     - Two loops with the same body and swapped registers: one is an inline call, the other has its own counter in the function.
     - A value built in steps on itself (`h = (n >> 4) + 1; h &= ~1;`, `n = n * 4;`) keeps its register; as one expression it goes through a temporary.
299. **002fa840** (644, fills a shop list; eight rounds: 103, 68, 55, 48, 29, 17, 4, 0).
     - In a file with `opt_rotateloops on`, a list search that is NOT rotated (`b` to the test at the bottom) compares through an inline with two returns: `bool Eq(L* a, L* b) { if (a == b) return true; return false; }` and `Eq(p, &head) == false`. The code of the compare is the same (`xor; sltiu 1; beqz`).
     - Search arguments one register off: the wrapper takes `(list, id, key)` and the caller loads them, instead of the wrapper taking the record.
     - `n = b(p) + c(p)` as an inline `Tot(p)` frees the register of the partial sum for the total.
     - Flag test with an extra `andi 0xff`: copy `Bits`/`Flag` of `0040b130`, both `int`, and cast at the test: `if ((unsigned char)Flag(n))`. With `bool` the mask is dropped.
     - Tried on 88 parked drafts and of no use: switching `if (x)` and `if (x != 0)` one place at a time (note 297's finding does not carry over).

300. **00200f70** (667, particle emitter update, from its sibling `00201a70`; five rounds: 154, 52, 3, 3, 0).
     - Matrix transpose helper `Tr(M* dst, const M* src)`: asm inputs destination first. The data pointer is `h + 1` (header struct of 0x20 bytes), not `buf + 0x20`.
     - `if (per > 1)` gives `slti at,x,2; bnez at`. A `while` that keeps its shape is `for (;;) { if (v > d) break; .. }`. A flag passed on without `andi` = the virtual slot's parameter is `bool`.
     - Last 3 lines: the loop branched back to the instruction AFTER `skip = 0`, so that assignment stands before the loop. Read the branch target first.
301. **2038b0e0** (738, closest point on spheres and boxes, about 40 vector temporaries; sixteen rounds, 406 lines down to 0).
     - Print a slot map (retail slot against ours, for every line of the diff) after the first compile. Each inline wrapper level and each nested argument moves a temporary down one group, so the map tells the nesting of every expression.
     - Dead `addiu v0,sp,N`: a temporary bound to a `const V&` or passed by value gives two, `const V* p = &(const V&)Sub(&a, &b);` in the same inline gives one, a by-value parameter used through its own pointer gives none (two more = two `Nop(&v)`).
     - Two address loads of a VU helper in the wrong order in a loop's pre-header = order of the pointer copies inside the helper: `po = &r; pv = v;` instead of `pv = v; po = &r;`. Declaration order of the two is a separate switch.
     - `div.s` that waits until the vector operand is ready: the divisor goes into the helper (`Dv(v, w) { return ScaleP(&v, 1.0f / w); }`), and the product `w` is written in the call, not in a local.
     - A field read through its address (`addiu v1,sp,N+0xc; lwc1 f0,(v1)`) = accessor returning `const float&` passed on as `const float&`.
     - `*out = v` with an extra copy to a slot nobody reads = an assignment that returns `V` by value.
302. **Batch 43** (46 functions, 36 exact). Of the nine whose drafts were kept, 002b3430, 002f5570, 003009c0 and 203d5a80 are exact since; 001ec3e0, 001f0e30, 0021d590, 002fd370 and 00310b30 are proven equal. The findings that carry over (the full list, `build/_recipe43.md`, is not in the repository):
     - Script or packet cursor in a volatile global: one inline per read, `u8* p = D; x = *p; D = p + 1;`.
     - Saturating add with the added value converted before the field is loaded: both parameters of the inline are 64-bit.
     - Inline taking `const float& lo, const float& hi` makes `lo` load again after the call inside.
     - `for (..) if (match) m40[m++] = ..` keeps the pointer step inside the condition.
     - Two registers for one object in an inlined constructor: `z = (char*)w; z += 0;` stops the copy from being propagated.
     - Value picked in two nested if chains keeps its joins only when each inner chain is an inline of its own with `return`s.
     - `switch` with `default:` first puts the loop's pre-header before the case block.
     - 001ec3e0 is probably hand-written VU0 assembly (bare `lb` between VU moves); never exact, proven equal as C with small VU0 inlines (note 382).

303. **0020bb90** (756, builds the draw packets of a model, from its siblings `0020b3d0` and `00209a60`; four rounds: 99, 86, 17, 0).
     - An `lh a2` that looks dead, loaded on both paths, while the code after it never touches `a2`: it is the third argument of a virtual call 80 instructions later (note 268). Declare the variable `int`; as `short` it is extended again before the call.
     - A constant loaded into a saved register across a call (`lui s0,0x6000; jalr; sd s0,(v0)`) = `*f(..) = K;`. Retail loads it after the call: `u64* r = f(..); *r = K;`.
     - A packet step that must not merge with the next one only where a branch or a second step follows: `g = (u64*)((int)g + 32);` at that place alone. Used everywhere it breaks the other steps.
     - `h = q->m28 ? q->m28 : q + 0x40` with the two paths kept apart = an inline with two returns.
     - `c * 4` and `c << 18` from one load: `int d = c * 4; .. (d << 16)`.
304. **002b8d30 (800, text interpreter with a glyph cache): never exact, 5 lines here; proven equal later, `equivalent/f_002b8d30.cpp`, after a real error in the draft was found: it passed the whole byte instead of its low four bits, note 380** (`build/_hand/me_002b8d30.cpp`; the other reading, 7 lines, is `me_002b8d30_b.cpp`; scripts `me_116e`-`me_117u`). Lines off: 425, 330, 285, 134, 113, 85, 47, 16, 11, 9, 7, 5. What moved it:
    - A mask made in assembly inside a hot loop changes the whole function. With `0xf0f0` built by the compiler, common subexpressions merged every flag test; with `ori`/`pcpyh` in the block, the tests re-mask one by one as in retail, with common subexpressions ON. A pragma that fixes one place and breaks another was the sign.
    - Such a block with its own FIXED register (`asm volatile { ori t0, zero, 0xf0f0; pcpyh t0, t0; move m, t0 }`) keeps the two instructions together. With C operands (`"+r"(v)`) the compiler splits the text up and schedules `pcpyh` last, and "volatile", "memory", empty asm and `do {} while (0)` do not stop it.
    - One register holding unrelated values across a function = ONE variable reused. Here t2 = page bits, search index, remainder, texture pointer, row counter (`kk`); a2 = option nibble and page number (`pg`); v1 = the sprite pointer of both blocks (one function-level `o`); a0 = the case-2 value and the page mask (`v2`). Sharing also decides which value is coloured before the temporaries.
    - Declaration-order climbing works once the structure is right (360 to 134 in a minute), and stops dead when it is not: two seeds ending on the same number means look at the structure, not at the order.
    - Case-local variables may have to be function-level: test every case local that sits in the wanted register.
    - Never solved, and no scheduling question as assumed here (cause in note 346): the header block `lbu a1; srl v1,a1,4; sw v1; lw a0,0x30(s4); beqz a0; andi a2,a1,0xf`. `h = e->m30; n = bb >> 4; pg = bb & 0xf; if (h)` has every register right but shifts after the load; `n` first makes the compiler re-read `e->m30` at the test and bb takes a0. A real test between the nibble and the call also gives the right slot, with the test left over. Untried: the random permuter (no agent may be running).
305. **00229b90** (983, plays the tracks of an animation; four rounds: 1034, 82, 30, 0). A jump-table function drafted from the listing in one go.
    - A switch retail compiles to a jump table but ours to compares: the empty numbers need labels too. List every value the table sends to the default as `case N: ... break;` and check the grouping against the table by script (today `python tools/py/jumptables.py FILE`, note 315).
    - `div.s` repeated in the vector branch but shared in the scalar branch: the second quotient goes through a small inline, `static inline float Third(const float& f) { return f / 3.0f; }`. Common subexpressions are not found through it. One shared value too many also shifted every saved float register (f20/f21/f22), which looked like 60 separate differences.
    - `addu v0,v0,s4` (index first) for `key->m20[i]`: the member is a class with `operator[]`, not a plain array. `i[p]` and integer arithmetic made no difference.
    - Vector members written through `operator[]` in the constructor and in `operator*=` give `addiu v0,sp,N+4; swc1 0(v0)` (as in 00203020); `operator*=` returning V by value gives the unread `sq`.
    - Guarded bottom-tested loops: `opt_rotateloops on` for the file.
306. **0028cbb0** (748, advances an object's motion: time step, root rotation and translation, events, next motion; five rounds: 154, 33, 6, 0). The class has its vtable pointer at 0x32c, so the two calls through `0x32c(s3)` are plain virtual calls on the object itself.
    - Declaration order fixed `f22`-`f24` and `s1`/`s2` at once: last declared = lowest register. The later `m308` step reuses the variable `cur` (`f23`).
    - A float comparison retail keeps with nothing behind it (`c.olt.s; bc1f X; nop; b X; nop`): the branch held an assignment to a variable that is not read again. An empty `{ }` drops the whole test, an empty inline or `goto` turns it round. Which variable it was cannot be told from the code; five candidates give the same bytes.
    - Hidden result pointer set up AFTER the argument (`addiu a1,s3,0x170; addiu a0,sp,N; jal f_001ea360`): the argument is a pointer returned by a getter, or a pointer local; `&s->m170` written in the call gives the other order. A wrapper function did not help.
    - `li` against `daddiu ,zero,1`: the flag is an `int`, not a `bool`.
    - `f_00220290`, `f_00220100` and `f_0021ff70` called as `(X*, .., float, int)`: with the float before the int the `mov.s f12` lands where retail has it. Slot 19 of the curve class likewise `(float, V*)`.
    - `V t(pos += v);` in the block with the Euler vector pairs the slots (0x130/0x120, 0x110/0x100, 0xe0/0xd0); without the name all returned temporaries go below.
307. **0038b2d0** (838, state machine of an interactive object with a level pair, run for each object by 0038bff0; nine rounds: 90, 51, 51, 51, 23, 12, 8, 0 plus a switch sweep that changed nothing).
    - Higher of two 2-bit levels (`andi a0,a0,0xff; slt at,a0,v1; movz v1,a0,at`): `static inline int Max(u8 a, u8 b) { return (b < a) ? (int)a : (int)b; }` from 00387160 / 00389d90. The casts to `int` in the arms and the order `Max(lo, mid)` both matter. Look in the matched siblings of the same struct first: four rounds went into inventing it again.
    - A load that retail puts in the delay slot of the branch before its use (`bnez v1,X; lh a0,0x20(v0)`): it is read into a local BEFORE the test.
    - Pointer chain in the highest of three registers (`lw a1,4(s1); lw a1,0x5c(a1)` below two address temporaries): the pointer is an inline's PARAMETER that is reassigned, `void GetPos(T* t, V& a) { t = (T*)t->m5c; .. }`. A local in the inline or in the function is copied away and numbered last. (`int u = (int)s->m4; u = *(int*)(u + 0x5c);` with `opt_lifetimes off` gives the same.)
    - `m35c` values, 48.0f, 0x26ac object: see the source. `f_002bb700` takes `(Ob*, u8, float, u8)`; `sltu v1,zero,v1; beqz` = `int b = p->m58 != 0; if (b)`.
308. **00275630** (717, loads the numbered parts of a character pack: textures, model, animation, face, motion tables; three rounds: 247, 5, 0). Written from matched siblings: `Load(id, extra)` from 002ac110, the model constructor from 0028b800, `Swap` from 0028c880, the pack-handle test from 002c6010.
    - `li v1,-1; beq v0,v1,X; move s2,v0`: the call result is assigned inside the condition, `if ((id = f(h, 1)) != (Fi*)-1)`; as a separate statement the copy comes first. Same for `bnez v0; move s1,v0` = `if ((b = Load(id, 0)) == 0) return -1;`.
    - This loader family uses `#pragma opt_propagation off` (0028b800 too): try it first when a load step copies its result once more.
    - One variable for the file handle, one for the buffer, and one inline per constructor (`NewM`, `NewA`, `NewT`): their locals share `s2` with the handle.
    - Relocating a header offset (`dsll32/dsrl32` on both, `daddu`, back to 32 bits): `(int)((u64)(unsigned)p + (u64)(unsigned)p->mc)` with `p` in a local.
    - Under `opt_propagation off` a walked array starts with `sll/addu` even from index 0. `move s1,s3` with `sw v0,0x18(s1)` needed a pointer variable stepped by hand, `w = (T*)((int*)w + 1)`: the bytes agree, the original spelling is unknown.
309. **00387e90** (883, the player's per-frame control: pad to heading and speed, talk, attack, menus; six rounds: 146, 57, 18, 20, 10, 0). `Find`/`Call` from 00392070, `Bits` from 00385e90, `At`/`Find` from 00387680, `StX`/`StY` from 0029ea00.
    - A pointer/index register swap (`v1`/`a0`) that resisted 20 forms with locals: use the global directly every time (`D_0037fe88->m30`, `D_0037fe88->Idx(x)`), no local for it or for its member. Try the no-locals form EARLY when an access chain looks shared.
    - `T* o = i >= 0 ? t->m[i] : 0;` leaves the join unaligned; `T* o = 0; if (i >= 0) o = ...` adds a `nop` before it.
    - Same helper, two spellings: `StY(p)` inline for one stick axis, a plain `if (..) ang = 0.0f; else ang = ..;` for the other. An inline's return copy puts the next block's load first; with the plain form the constant comes first.
    - `for (i = 0; i <= 0; ...)` helpers without `opt_rotateloops`: write `do { } while (i <= 0)`; the file's `while` list walk then keeps its `b` to the bottom test.
    - `move v0,v0` after `lbu` = an `u8` local compared with `== 0` / `!= 0`; `!x` drops it. `not; sltu v0,zero,v0` = `int t = ~b; int r = t != 0; return r;`.
    - `lw v1,0(e); srl 16; andi 0xff` = `(m0 >> 16) & 0xff` on an unsigned word; a bitfield gives `lbu`.
    - `id`, list head, `sub` loaded in that order = the finder takes the object, `Find(h, x)`, and reads its members itself.
    - Compare chain of a `switch`: constants come out in the reverse of the case order (0x10 first in the source, 0x90 tested first).
310. **002db810** (964, script command that fills a resizable list: battle targets, random or nearest map points, parts; jump table of 6 checked by script; eight rounds: 179, 6, 3 ... 0). Only assembly = the VU0 distance helper of 002982d0. One class `Li { int m0[5]; int* m14; unsigned m18; Resize, Set, Get }` explains seven copies of the same code.
    - `lbu a1,4(v0)` loaded BEFORE `lw a0,0(v0)`, right registers: the low byte of a whole word read into an `int` local first, `int s = c->m4; Set(i, K(c->m0, s));` with the cast inside `K(int a, int b) { return a | ((u8)b << 16); }`. Reading the byte directly (`*(u8*)&c->m4`, an `u8` local, a bitfield) gave swapped registers or a late load in about 60 variants. Same at the other site, where the word is copied to the stack.
    - `li v1,4; bne; b; daddiu v0,1; move v0,zero; andi v0,0xff` = `{ if (f() == 4) return true; return false; }`; `return f() == 4` gives `xori; sltiu`.
    - `Resize(0)` with `n = 0` in ONE register pair (`move s1,zero` + `move s2,zero`): `n = 0; r->Resize(0);`, not `Resize(n)`.
    - `slt at,x,zero; bnez at` = `if (0 <= c) return c; return 0;`; `!(c < 0)` gives `bltz`.
    - Constructor with an owner: clear the fields first, assign the owner last (`idx = -1; f = 0; n = e;`).
    - Counters of separate `for` loops declared in each `for` (`for (int j = ...)`), not one shared `j`.

311. **0022aaf0** (933, animation setup: finds the 'SAFH' header, allocates track records, makes one curve object per track, binds targets; jump table of 337 checked by script; 238, 65, 59, 46, 37, 34, 31, 6, 0). No assembly.
     - `opt_dead_assignments off` WITH `opt_pulloutconstants off` (and `opt_rotateloops on`). The first keeps two pointer steps apart (`addiu s1,s1,8` twice, `addiu s1,s1,0x14; lw (s1)`); alone it also leaves a `nop` in a delay slot before a hoisted `lui/ori` constant. The second removes that `nop`. Two switches that each look wrong alone can be right together: when a switch fixes the hard spots and adds one new small one, sweep the others on top of it.
     - Loops NOT rotated in a file with `opt_rotateloops on` (`b` to the test, `bne z,q,loop; nop; b exit`): the compare is an inline with two returns, `bool Differs(L* a, L* b) { if (a != b) return true; return false; }` (same finding as note 299, here with pointers and `!=`). As `bool` it leaves a plain `bne`; as `int` it leaves `xor; sltu`. Hand-written `goto` loops only came close (`beq exit; b loop`).
     - The end pointer and the cursor of such a loop take registers in declaration order; the first of three equal loops had them the other way round.
     - Spill slots in the wrong order (31 lines): the values read in several `case` blocks are ONE pair of variables declared last in the function, not one pair per block.

312. **2039fa20** (221, was 2+13 after batch 42). `opt_pulloutconstants off` on top of `opt_dead_assignments off` closed the structure (the final source also has `opt_strength_reduction off`); the rest was three member addresses kept in saved registers in the wrong order. Order set by naming the address in the constructor and destructor: `Q() { int* i = &idx; vt = D; ... *i = -1; ... }` and `~Q() { void** v = &vt; *v = D; }`. Use for "same code, member address registers swapped" on local objects.
     - The switch pair was tried on all 119 parked drafts: no other hit (002ed000 67 to 62; exact since by other means, notes 371 and 374).
     - A masked score of 0 structural is not a match: `me_inst.sh` re-checks with `match.py` and refused the first version.

313. **001e6ed0** (555, squared distance between two line segments; rounds: 87, 16, 12, 0). This is the segment/segment routine of the Magic Software / Wild Magic geometry library (David Eberly), region by region; only the setup was replaced by VU0 code. RECOGNISE LIBRARY CODE FIRST: the whole C part (nine regions, two parallel cases) was exact on the first draft. Its neighbours (001e6cf0, 001e7780, 001e9e10) may come from the same library.
     - VU0 setup = `asm volatile { }` blocks written in retail's order (a plain `asm { }` block is rescheduled). C lines may stand between two blocks (`V* dp = &diff;` right before the `sqc2`).
     - Each result: `int i; ... qmfc2 i, vf12` then `mtc1 i, a00` inside the block. The last one has an `int` of its own in an inner scope; that fixed two registers.
     - C names inside `asm` that are also register names (`s0`, `s1`, `d0`, `a0`) are read as REGISTERS, silently for `s0`/`s1`. Rename parameters.

314. **001e7780** (978, view frustum against oriented box, eleven separating axes; rounds: 439, 32, 5, 0). Again Magic Software library code with VU0 vector maths. The largest function with VU0 code so far, and one of the quickest.
     - Generate the `asm volatile { }` text from the listing by script (`me_126a.vu(from, to, {register: C name})`, in `build/`, not in the repository): it renames the base registers to C pointers and turns the listing's `vsp1d.xyz ftA fsB` back into `vabs.xyz vfA, vfB`. The vector code was right on the first run.
     - Cut the blocks where an `addiu` for an address stands, and give each pointer its own scope (`{ V* p = t; asm volatile { ... } }`).
     - Loads standing between that `addiu` and the `sqc2` are C statements between the two: `V* p = t; lo = t[1].x; hi = t[2].x; asm volatile { sqc2 vf29, 48(p) }`.
     - The repeated range test shares four function-level floats (`c, r, lo, hi`); the first five short tests use others (`a, b, lim`). Load after the subtraction (`a - b > dmax`): read the field through an accessor.

315. **Batch 44** (45 functions, 39 exact, 17,378 instructions; near misses then: 001c7400 at 0+113, proven equal since, and 00281810 at 1+1, exact since, note 372; 00133800, 00133928, 0012f240, 0012f728 are fragments). Checked again after the agent: every file "1/1 exact", assembly only for hardware (VU0, single float operations, COP0 status in 001f48e0, MMI transpose).
     - NEW CHECK: `python tools/py/jumptables.py file.cpp ...` (or `-` for a list on stdin) compares every jump table entry with retail; `match.py` does not look at tables. All 84 tables of the hand-matched files with a `switch` agree (12-23). Run it on every new file with a `switch`.
     - Findings of the agent, by function:
       - 002bd340 (exact): byte fields of a pointer that is a stack variable (`&a1` passed on): `*(u8*)((int)a1 + 1)` numbers the reloaded pointer before the `a1 + 1` address (a2 / a1); `a1[1]`, members and accessors all give a1 / a2.
       - 00281810 (exact since, note 372: `exceptions on` with nested virtual classes and `new (0) Ob(x)`; the slot written `t->e[i]` each time): object with three inlined constructors. Pointer index `sll v1; addu v1,v1,base` = `int q = Ind(x) * 4; q = q + (int)t; p = (void**)(q + 0x20)` (every one-expression form gave base first in this draft; the exact source has plain `t->e[i]`). A retail s4 (`addiu s4,s2,0x1f8; move a0,s4`) stays live over the constructor's call although nothing reads it later (the unwinder does, note 371); reading it (`n->m38 = 0`) gives the right registers and alignment but the wrong store base.
       - 00273000 (exact): looked-up object pointer in s1 and loop limit in s0 (ours s5, s4, every declaration order): assign the pointer with a plain `if (..) o = 0; else o = a0->m18;` in the function; through an inline getter it is numbered too late to be moved. Then one declaration-order climb. `r - (28.0f + y)` written in the loop gives the `add.s` after the loop guard.
       - 00306080 (exact): `addiu v0,1; c.eq; bc1f; move v0,zero; andi s1,v0,0xff` without an alignment nop = `static inline u8 Al(S* s) { return 1.0f != s->m268; }`; ternary, `if` and early-return forms add a nop. A mask constant loaded before a float conversion: `unsigned c = 0x808080; c |= (unsigned)f << 24;`. Two max.s operands loaded in order: name both first.
       - 002a3250 (exact): nested loop with four loop registers: `P* a; P* e; int j;` (after `int i`) with `a = &q0[i]; e = &q0[(i + 1) & 3];` set in the outer body, inner pointers left as `&q1[j]`. `f12` set before the last pointer argument = float FIRST or anywhere before the last int in the callee prototype (position made no difference here, only "not last").
       - 002f1800 (exact): text control-code parser. A `u16` value built in three steps (`c = a; c += b; c |= h;`) keeps one register to the end; `c = a + b; c |= h;` splits it. The same byte loaded again for the switch after a range test = `switch (*(volatile u8*)p)`. `addiu t4,sp,..` after the loop guard and still a declared variable: `int i = 0; if (0 < n) { u8* q = buf; do { .. } while (i < n); }`. `(x & 0xf)` on a byte whose high half is read as a bit field: read both halves as bit fields (`lo : 4`), else an extra `andi 0xff`.
       - 00216b50: `lb v0; lw v1; sb v0,(v1)` (value before the pointer, value in the lower register): store through a local set after the value, `int t = idx[k]; O* o = a->ch[k]; o->m = t;` or a one-line setter inline. A plain `a->ch[k]->m = idx[k]` swaps v0/v1. Early `return`s became one nested `if` (retail branches to a shared exit in front of the epilogue).
       - 002b4d40: a constant/id sitting in a1 across `f_00137290(D_0037f1e0)` was its second argument (`f_00137290(D_0037f1e0, id)`, see f_002c55e0.cpp). With the argument present the odd order of the later `lw m8` is right too.
       - 002f0d50: callee-saved registers rotated by one (loop's strength-reduced pointer in s4 instead of s0) came from the message-stream pointers: with `u16* s, *o` and `int z = h + 1; copy(o, p, z * 2); o += z;` (count in halfwords) instead of `u8*` and a byte count the whole colouring falls into place. `Op* p` used directly (no second `u8*` copy) fixes the a0-a3 temps. 6-byte op copied as `lwc1; lh / swc1; sh`: struct of three shorts without aligned(4) on it gives `lwl`-free word copy only when its first pair is an aligned(4) struct or the global is; vectorised loop not unrolled: `while (j < n)` with the index declared before it.
       - 001f48e0: `sw sp,..(fp)` + `move sp,fp` + a stray block `beq s0,v0; jal f_00124f90; jal f_0010e1d0(0,0,0)` = placement `new` with `#pragma exceptions on`; f_0010e1d0 is __throw and the block is the generated cleanup calling a class `operator delete(void*, <place>)` that compares the two pointers. `static void* operator new(size_t, int p) { return (void*)p; } static void operator delete(void* p, int q) { void* r = (void*)q; if (p != r) f_00124f90(p); }`, `new (0x70000000) G`. The DMA wait `nop*5; bc0f self` is one `__asm__ volatile ("1: nop\n\t..x5..\n\tbc0f 1b")` (the assembler adds the delay nop). In this lock class the vtable store comes before `on = 0`.
       - 0026a920: 64-bit packet words with registers handed out in one descending run (w t6, h t5, x t4, y t3, u t2, v t1, W t0, H a3) = all of them locals of one declaration line `long w, h, x0, y0, u, v, W, H;`; ints converted twice in different branches = `long w` used as `(int)w`. The remainder needs an `int` inline (`static inline int Md(int a, int b) { return a % b; }`) to be computed in its own register. Pack with macros, not with inline functions, when the sum operand is evaluated after the first `|`. `or d, new, acc` operand order: `static inline long Orr(long a, long b) { return a | b; }` with the new term first; written directly, the compiler sorts them. Bool written twice (`t5 = 1; ..; t5 = 0; beqz t5; t5 = 0 / 1`): `return (a == 0 || b == 0) ? false : true;` in an inline.
       - 0022f790: twin of 00216b50 (same shape: weights, release loop, sort, create, update) with an intrusive list; its list test is `bool End(O* n) { if ((O*)head == n) return true; return false; }`. Matched on the first draft once the twin was solved: after solving a function, look in the batch for one with the same callees/size.
       - 0027b150: jump-table state machine whose first case only sets the state and falls into the next (`case 0: a->st = 1; case 1: ...`): read the table before numbering the cases. `x / 0.0f` is really in the retail code (a time constant of 0).
       - 203d0340: four copies of the 0x310-byte list object on the stack: frame offsets go down in declaration order, inline-function locals below the function's own ones. A list lower than a later one = the block that uses it is an inline (`static inline E* Cur(S*)` here). `switch (mode) { case 1: default: ..; case 4: ..}` leaves a stray `addiu v0,zero,1; nop` for the merged case.
       - 2038ff10: an unused join block (`b L; nop; L: b M`) after an if/else on two floats: a no-op self assignment `f = f;` behind the if/else keeps it (with opt_dead_assignments off). `float f, g` set to constants early: a two-line inline with reference parameters (`St2(f, g)`) keeps `lui v1; mtc1; mtc1 zero` together. `vcallms 720; cfc2.i $t1,$vi0` = matrix inverse; vcallms and cfc2.i must be separate asm statements.
       - 203cf9b0 / 20395ff0: a list loop's element in a lower register than the object allocated in the loop = the allocation written out in the function (`p` a plain local), not a `Nw()` inline whose return variable is numbered later. List erase: `int c = idx; if ((unsigned)i < (unsigned)c) { int j = i; if (j <= c) { E** p = &buf[i]; do { p[0] = p[1]; j++; p++; } while (j <= c); } idx = c - 1; }`. `x == 0` on a bool-returning inline keeps an `andi 0xff` / `sltu` that `!x` drops. `switch (id - 13)` with shifted case numbers gives `addiu v1,v1,-0xd` where `switch (id)` gave `addi`: that was a fault of the unpatched compiler. With `3.0b38-switch`, the default now, write `switch (id)` with the real case values (note 369). Virtual slots above v99: a struct with VC100 plus hand-written `v100..`.
       - 002795c0: clamp that reuses its own register (`mov.s f1,f0` twice) with the target pointer loaded in the first delay slot = `St(a0->m10, x)`, an inline taking the pointer first. Two walking pointers with the same value in one loop = `k[i].b` together with `(float*)k + i * 2` as the argument (strength reduction keeps them apart).
       - 0028c120: a ring slot handler whose zero constant would sit in f20 = `#pragma opt_common_subs off` (the exact source also has `opt_propagation off`), then every reuse inside a statement group is a local you write yourself.
       - 00299f00: a flag bit in a float field, `swc1 (a0); mov.s f0,f0; swc1 (v1)`: `float* p = &r.f; *p = o->mc; float* q = &w.f; *q = *p;` in a nested block, and the write back copies the union once more inside the set inline. Ground height test `c.ole.s f0,f1` right after a virtual call compares the call's float result, not zero.
       - 001cd740: register table built with `or` of 64-bit constants: `static inline u64 T0(unsigned a, u64 c) { return (u64)(a >> 6) | c; }` called with `r + 0x10000` gives retail's order and registers; the same expression with a local for the sum is 21 lines off.
       - 00268bf0: a constant 1 kept in a1 before a compare and still there at the next `jal` is that call's second argument. One function-level `int i` is shared by all loops; the store-image body stands directly in the loop with `goto done`. `volatile` on D_00329210 fixes its store order. `(x & m) == 0` for `beqz`.
       - 20388b10: angle code (three Diff/Norm pairs): declare the second operand first, `float b; float a = ang; b = s->m4; Diff(a, b)`, so ang is loaded first yet gets the lower f-register. A second `andi v1,a1,0xff` before the test is `int ok = (unsigned char)f(); if ((unsigned char)ok)`. In-place `abs.s f2,f2` is an inline with `"+f"(x)`. A compare constant left in f13 before the next call was that call's float argument.
       - 00389430: 64-bit interpolation `a + p * (b - a) / 10000` written inline with native operators (aliases `//@ __muldi3 = f_0010b4c0`, `//@ __divdi3 = f_0010b538`); calling the helpers by name evaluates the divisor in the wrong order. `move s6,v0` scheduled after the next `lw a0` is a signedness change: `int t = ..; if (t == 0) t = f(); unsigned n = t;`. `x | 0x800` on a short without dsll32/dsra32 needs `int m = e->m34c; if (m) ..`. Index inline whose compare is `sltu at` + `bnez` : `if ((unsigned)m1e <= (unsigned)m20) return m18 + m1e; return 0;`. A field store of the value 2 with `daddiu a0,zero,2` and no `andi` is a plain `f = 1` on a bit-field starting at bit 1.
       - 0038a770: same record as 00389430. Table lookup with two `b` targets one nop apart (outer null case jumps past the nop, inner range failure to it): the inner lookup is its own inline, `Lk2(Tb* t, unsigned k) { f(&k); if ((k < 0x131) == 0) return 0; return &t->m20[k]; }`, called from `Look`. A field setter called with 1 after a test against 1 uses the register of that test (`andi v1,a2,3; sll 1`): keep it `S1(1)` through an `int` parameter. `sltu at` on unsigned: write the bound first, `lim <= now`. The scorer can print 0/0 while branch targets are still wrong; only `match.py -v` lines starting `>>` show them.
       - 00383b70: a state machine built entirely from inlines of 002c3700 (Flags, Del, Look/Get, Pos, S810/S820), 003845d0 (Set0, Set6, Busy) and 00383720 (Busy of D_0037fe40). `sltu v1,zero,v1` before the `bnez` on a bit-field: getter returns `int` (`int Busy() { return lo != 0; }`), a `bool` getter drops the sltu. `(x->m8 + a) % b` kept in one register: `unsigned t = x->m8; t += a; t %= b; x->m8 = t;`. A volatile global read once for two fields: copy it to a local pointer first.
       - 203c0d00: object pointer in s0 below the loop counter and flags: declare the parameter `int s_`, declare `int n; u8 done; int i;` at function level, and make `S* s = (S*)s_;` the last declaration (28 lines fixed at once). Length without a madd: `l = l*l + z*z` with z in an inner block. Q (0x320-byte list with vtable D_0015e2a8) belongs in an inline that returns the lookup result.
       - 00274430: when loop counter and bound sit in HIGHER s-registers than the strength-reduced pointers of the same loop and no declaration order moves them, they were fields of one local struct: `struct { int i, n; } it;`. The optimiser splits it into temps that are coloured after the pointers (first field touched gets the highest register, so an early `it.i = 0` before `it.n = ...`, repeated in the `for`, puts i above n). `int s_` parameter plus the typed copy as last declaration put the object in s0; that needs the counter `i` and `n` declared at function level.
       - 203c2490: a saved register that seems unused after the last call held the object of a virtual call whose argument contains another call: `m->m58->v110(-1, m->m70->v14())` with the object read first, `Vh* h = m->m58; h->v110(..)`. Declare the shared counters (`u8 c; E* o; short id;`) at function level before the last `S* s = (S*)s_;` to bring s into s0. `u8 c` set before the list object is constructed. Lookup result compared in a loop: name it (`E* w = q.At(j)->ma8; if (w == s->m[j])`), otherwise the hoisted count takes the wrong register.
       - 001bf8d0: mesh builder. Copy loops unrolled x8 with `slti at,n,9` and lq/sq = plain `for` over an array of 16-byte structs (operator= through __int128) with `opt_rotateloops on` and the count in a plain local. A count that lives in a stack slot from the start (`sw v0,0xf0(sp)`) = plain field of a local struct. Float registers in the loops follow the declaration order of one `float y0, y1, ky, b, a, kx;` line; `(n - 1.0f)` must stay an expression (named, it takes the register of kx). `mul.s f4,f4,f1` instead of `f1,f4`: read the array element into a local first (`float s = buf[i]; .. s * sg`). Statement order of the reciprocals: y0, y1, then 1/nx, 1/ny.
       - 002a8100: vector twin of 002a7f10 (auto tangents). The number of `sq` copies per operator gives the operator's shape: key read = accessor returning V by value; `a - b` and `a + b` = operator wrapping a second inline (`return Sub(a, b);`), assignment by value return, `+=` as `V r(*this); return r;`, `*=` as `return *this;`; plain stores into the key array have no copy, so they are raw 128-bit moves (`Cp(r)`), not operator=. Slot order of two `*=` results shows which was written first.
       - 001c69a0: exact on the first draft. GS registers passed by value: `union { u64 v; struct { u64 tbp:14, ... } f; }` parameters, each copied to a local (`T0 t = tx;`) before its fields are set; fields narrower than their byte give `lbu/and/or/sb` or `lhu`, fields that cross a word give the 64-bit masks. Position words = inline `static inline long Ps(int a) { return a * 16 - 8; }` joined as `Ps(x) | Ps(y) << 16`. `opt_rotateloops on`.
       - 001282f0: GS packet builder, 20 parameters. No `opt_lifetimes off` here. A float constant, two int-to-float conversions and the multiply all loaded before the integer divides (`mtc1 512; mtc1 w2; mtc1 w; cvt; cvt; mul`) = the float statement stands BEFORE the integer divide statements. Values written in an unusual rhythm (register number stored before a branch, its value after it) = a run of `*p++ = v;` with the other computations placed between them; `int Y = ((0x800 - (h2 >> 1)) << 4) + y / 2;` in one statement gives the fresh saved register. Hoisted constants of a loop take registers in the order of the expressions: write the values directly in the stores, no named temporaries. `int i` per loop. A short parameter used in both branches of an if (`psm << 20`) needs an int copy made at the top.
       - 002dd580: state machine. A case that sets the next state and has no `b end` falls through into the next case (`if (..) { ..; break; } s->state = 1; case 1:`). `addu v0,v0,s0` against `addu v0,s0,v0` for an array inside the object: member expression repeated in place (`s->sl[k].m10`, also as reference argument) gives index + base, an accessor inline returning `&sl[i]` gives base + index. `x->w &= 0xffff; x->w |= (u16)v << 16;` = `lhu; sw; lhu; sll; or; sw`. No join nop after an inlined `if` = the code was not an inline.
       - 002ca710: script command dispatcher that fills an event structure per case. Compare chains come out in reverse source order of the cases. `andi id` recomputed before a group of 2-3 calls = an inline with a `u16` parameter (`Sn3(u16 id, int op, void* e)`). A stream pointer whose every step appears as its own `addiu s3,s3,n`: `opt_lifetimes off` plus `p = (unsigned*)((int)p + n);`, including the very first step (`w = p[0]; p += 1;`, not `*p++`). Event constructors write the vtable first, destructors rewrite it; fields read later are addressed through registers without any help. The word read before the constructor stands before the declaration of the object.
       - (0021e820) quaternion key sampler, scalar twin of 0021cd90 (same S/K structs, same flow). Retail keeps every 16-byte copy: write class V with plain floats and copy through `*(__int128*)this = *(__int128*)&o` in the copy constructor and `V operator=` (a union member `q = o.q` lets the compiler forward the floats and drops the copies). Product is `y*z + (w*x + w*x) - z*y`. A bool call result that is masked with 0xff before the test = stored first: `bool r = f(..); if (r)`. `for (int i ..)` per loop, not one shared `i`. Index kept in a register and shifted (no folded `-0x20`) = named `int last = n - 1`.
       - (00216390) `abs.s` before the store of 1.0f to w: `float dx = d.x, dz = d.z; float ax = Fa(dx); g.w = 1.0f; float az = Fa(dz); if (ax < e && az < e)`; the statement order, not the asm constraint, was the block.
       - (001f3da0) cull pass, all VU work from known GCC-style helpers (`Pj` with vcallms 496, `Tr`, `MulM`, load of vf24-27). Address of a member computed before a flag test (`addiu a0,s2,0x20` in the delay slot, then `lwc1 f0,8(a0)`): pointer as int, `int v = (int)o + 0x20; if (!o->m68) o->m84 = *(float*)(v + 8);`, or one named pointer shared with the copy before it. Pointer registers one off in a `w->x = r[0].w ..` block: name the destination pointer for the next asm (`V* pp = &pos; L5(pp);`). A load whose result is never used (`lw v1,8(s2)`) = `*(O* volatile*)&o->m8;`. A matrix struct with constructors on its rows emits an empty loop: use plain floats for the rows.
       - (001c7400, never exact: 0 structural, 113 register lines here, 21 in note 321; proven equal) packet writer: `NX` (`p = (Gp*)((int)p + 0x10)`) BEFORE the float store through a saved `float* q = (float*)((int)p + 8)`; named `t0 = 0.0f; t1 = t0 + dv` gives the `mtc1 zero; add.s`; clamp `w - i > 64 ? 64 : w - i`; clamp of a short with `v > 0xff`, not `v >= 0x100`.

316. **001c7e50** (867, screen shrink packets, a relative of 001c69a0 and 001c7400; six rounds: 517, 515, 290, 12, 4, 0). No assembly.
     - The coordinate conversion must be a MACRO, `#define Ps(a) ((long)((a) * 16 - 8))`, not an inline: as an inline every operand counts as equally complex, so the left one is evaluated first; with the macro the heavier operand (`y + (h >> 1)`) is evaluated before the lighter one (`x + w`), as retail does (515 to 290).
     - A value kept in one register over two packet words is a named local (`int q = w * 4;`, 290 to 44); its twin branch, where retail recomputes it, has none.
     - `(x + 64) << 4` and `(x + 64) * 16` give different registers in `a | b`: the multiply is reassociated, the shift is not (44 to 12, and again for the last 4 lines).
     - One line off that is `bnez` against `beqz` right after a `slti`: the condition itself is reversed (a flag set when the value is small, not when it is big).

317. **001c3080** (859, shadow map setup, from its relative 001cd740; five rounds: 44, 7, 24, 1, 0). No assembly.
     - Whole-draft first pays off: `*p++ = value` throughout, plain `switch (s->m9d)` blocks and one local per value gave 44 lines on the first try.
     - `movn` against `movz` in `x ? a : b`: write the test the other way round (`s->m9d == 0 ? 10 : 9`). A select stored to a 64-bit word without `dsll32; dsra32` has long constants (`1L : 0x61L`).
     - Packet steps retail leaves unmerged (`addiu s2,s2,0x10; sd; addiu s2,s2,0x10`, or `addiu; move a1,s2` before a call): `p = (u64*)((int)p + 16);` at that step WITH `#pragma opt_lifetimes off`. Without the pragma the cast starts a new register (13 to 157 lines). The pragma changed nothing on the first draft, so test it again after the casts are in.
     - An unused half of a packet slot is `*p = v; p += 2;`.
     - `or t1,a0,v0` with the operands swapped: give the value from the call its own `int` local before the statement.
318. 0022d770 (1,254, shadow packet builder; matched from one full draft, 464 lines off at first). In the order the lines fell:
     - `(float)a * t + (float)b * (1.0f - t)` evaluates the `1 - t` side first. Retail does a, then b: `float x = (float)a * t; float y = (float)b; return x + y * (1.0f - t);` (-127).
     - `T | 0x02c00000 | hi`: MWCC merges the two constants. Keep them apart with `long tb = T | 0x02c00000; tb |= hi;` (-61). For the larger texture word: base in a local, then `F1* f1 = D_0037f1d8;`, then `ta |= ...` (-24).
     - Two label words for one address (0x6f0 loaded twice): a second symbol. `D_000006e0 + 0x10` gives the same bytes and stops the sharing.
     - A pointer and a member address with swapped registers: load the pointer into its own local first (`I* d8 = D_0037f158; X* x = &d8->m3c60;`).
     - Stack slots of values that live across the function follow declaration order, the first one highest.
     - Last 11 lines: a value needed the lowest register AND an early place. A named local got the place but the wrong register, a plain expression the register but too late. `int qwc = k << 2;` before the store and `(long)qwc | 0x30000000` in the word gave both: only part of the expression is named.
319. 001e2780 (1,264, glare builder) never exact, 302 lines here; proven equal later, `equivalent/f_001e2780.cpp` (note 383). Everything but one loop is close. Not solved here: the first vertex loop, unrolled by eight, where retail shares each division between neighbouring passes (11 div, 1 mult in the small test). About 18,000 spellings with `me_unroll*.py` gave (9..11,0), (17,8), (18,1) and (11,10), never (11,1). The right number of divisions came later from carrying the numerator from pass to pass (note 334).
320. 00207420 (1,504, screen glow packets) never exact, 5 lines at best, first draft 352; proven equal later, `equivalent/f_00207420.cpp`, after a real error was found in the draft: it wrote the last packet entry twice and stepped the pointer once too often (note 381). Two drafts, each right where the other is wrong: `build/_hand/me_00207420.cpp` (lifetimes on: only the last step before `f_001417d0` folds into `addiu a1,s3,16`) and `build/_hand/me_00207420_rl.cpp` (`opt_lifetimes off` and the int step: ending right, but the last loop's `n` is in t5, retail a0).
     - What fell: Tx fields in retail store order, both words of a register pair of steps computed before the first store (`u64 tx = ..;` then W, W), one `n` for the tail of the function, `int w = WD; int pp = psm << 20; w = w / 64;` for a shift that stands before the division, `(long)HT + 0xffffffffffffffff` for `pcpyld`, `* 16` then `<< 32` for two separate shifts.
     - `n` coloured before every reduced temporary means it is numbered above them. Not reached by declaration position, type, inline return, inline parameter or reuse of `tb`/`psm`/`me` (about 900 variants). `opt_propagation off` is wrong here (1,400+), and a 16-byte pair pointer merges neighbouring steps (392).
321. 001c7400 (657) from 115 to 21 lines, never exact; these are only registers and it is proven equal, `equivalent/f_001c7400.cpp`, note 379 (draft `_sep.cpp` = last loop with its own index, 59).
     - `opt_lifetimes off`: which loops SHARE an index or a width variable is a register lever of its own. A random search over "variable k of loop n" (`me_133c.py`, 560 variants, 45 s) took 115 to 59; hand sweeps with one choice at a time had found nothing.
     - A value needed twice, far apart, in a register numbered above all locals = local for the first use, expression written out again for the second: `u64 tcc = Tc(flag); .. tx | tcc .. tx2 | Tc(flag)`. Both from the local gives the local's number; both written out gives the right number but computes it too late.
     - Left: the last loop's index (retail a2, not shared with the loop before it). Not reached by position of `i = n - 1`, by sharing it with the width, or by an inlined helper for the loop.
322. 001cbcc0 (1,377, depth of field setup) in two scripts: first full draft 60 lines, then exact. Plain float and call code of this size is far cheaper than packet builders of half the size; pick those first.
     - Swapped callee-saved floats = declaration order (last declared = lowest). Two loops whose index and byte offset swap registers = one `int i` declared before both loops.
     - `d = a / b; d -= c * e;` (two statements) keeps the result in the register of the first operand; `d = a / b - c * e;` does not.
     - A constant stored through the register that the `switch` just compared is the case value (`m22 = 2` in `case 2`), not a reload of 1.
     - Retail tests `m6d0` twice (`if (!s->m6d0 || !s->m6d0)`), an original typo: the second allocation check never looks at `m6cc`.
323. 002329f0 (1,166, makes one of 15 effect objects from a record) in two scripts: 99, then exact; ten jump tables. Same family as 00232630.
     - Repeated `jal f_001f8af0(size,0) .. sw sp,N(fp) .. jal f_001f8a10; jal f_0010e1d0(0,0,0)` = `new (0) K` per class with `exceptions on`. Read base constructor, size and the vtables stored in order for each block, put them in a table and GENERATE the classes (`me_136a.py`).
     - Sizes rounded up to 16 (0xb8 against 0xc0) = the base class holds a 16-byte aligned member.
     - Two loops that build a vector in the same stack slot = one plain vector declared at the top and filled by an inline `set(a, b, c, d)`; a constructor call or a block local gives each loop its own slot.
     - The record pointer declared before the count (`E* e = ..; int n = ..;`) swaps their registers.
324. 20398590 (1,323, per-frame update of a battle character) in five scripts: 106, 38, 20, 8, exact. `opt_dead_assignments off`; listing read in one go, repeated blocks as macros or inlines.
     - Timer `lwc1 f1; sub.s f1,f1,f0; swc1 f1` = value in a local changed in two steps (`float t = r; if (0.0f < t) { t -= DT; r = t; }`); `x -= DT` on the member gives a second register.
     - `slt at,zero,v; beqz at` = `0 < x`, `blez v` = `x > 0`; the same for `slt at,v,zero` = `0 > x`.
     - A load of a float in the delay slot of the call before the test belongs before the call in the source.
     - `sltu v0,zero,v0; beqz v0` = inline returning `u8`, not `bool`. `bc1t; li v0,1; move v0,zero; andi 0xff; bnez` = inline `if (x < 0.0f) return true; return false;`.
     - `new (0) K` for a class whose vtable pointer is not first: `struct Kb { int m0; Kb(); virtual ~Kb(); }`, `struct K_<vtable> : Kb`, constructor tied with `//@ __ct__2KbFv at ..`. A hand-written operator new inline tests the copy (`beqz s0`) instead of v0.
     - A case whose last block ends in `sb; nop` without a branch falls into the next case.
325. Batch 45: 31 of 39 exact. Of the near misses 001acfc0, 00283ab0 and 002d24b0 are exact since, 001c0170 is proven equal. Findings, one per function:
     - 001c8f50, 001c8cd0 (exact): alpha picked from a limit (`al = 0; if (v > lim) al = 0x80;`) and then or-ed into a grey word: written as `if` every spelling of the `|` chain left the shifts in the wrong order and registers; `int al = v > lim ? 0x80 : 0;` with a plain `Rgba(r, g, b, a)` inline returning `a << 24 | b << 16 | g << 8 | r` is exact. Try the ternary before varying the expression behind it.
     - 00305340, 00304fc0 (exact): argument loads `a1, a0, a2(delay slot)` for `f(s->fd, r->off, r->whence)`: the middle argument is `int`, the last `unsigned` (or the member is unsigned).
     - 001c7130 (exact): loop index and derived count in one register (v1) = one variable (`n` counts the loop, then `n /= 2; n *= 2;` as two statements). `a + b` written out each time gives one `addu` per branch.
     - 20385f30 (exact): the two min.s/max.s as `__asm__ volatile` removed 60 lines (index address recomputed per use, no strength reduction, params used from their s-registers). `(float)` of an `unsigned short` directly gives the `bltz; srl` unsigned path without `andi`; `(float)(unsigned)x` adds `andi 0xffff`. `int r = q->v03(); f(&d->a[n++], &s->b[i], r);` orders the address computations source first.
     - 001ada30 (exact): `lbu; sltu v0,zero,v0; xori v0,v0,1; bnez` at the head of the endless loop = plain `if (o->flag) { .. }` in `for (;;)` with `opt_rotateloops on` (value tests with `!= 0`, bool inlines and `!` all give `beqz`/`bnez`). A clamp whose joins have no alignment nop is `n = n > K ? K : n;`, not `if (n > K) n = K;`.
     - 0020a680 (exact): two and four ints loaded together before they are stored = setter taking the ints (`Set(a, b, c, d)`), a struct copy interleaves. Pointer-or-null-or-aligned chosen by nested tests without a stray nop: inner choice in its own inline or one result variable set with if/else. `beq s3,v0` = `if (last != e->id)` (kept value first).
     - 0012ccf0 (exact): bytes 2..5 of a stack buffer read as `lbu 0xc2(sp)` while [1] goes through `addiu v1,sp`: an unrolled `for (j = 0; j < 4; j++) d[j] = c[2 + j];`. `if ((len = f(..)) < 0)` tests v0 before the copy.
     - 203bde30 (exact): run of `==` tests (0xcb, 0xcc, .., then two ranges) with unfilled delay slots elsewhere = one `switch ((unsigned)id)` with `case 0 ... 30: case 300 ... 330: case ..: break; default: return -1;` (order reversed, unsigned operand).
     - 203a1e20 (exact): factory switch: `if ((w = (W*)alloc(..)) != 0) { ctor(w); .. }` with the assignment inside the condition (in the exact source as one inline per class, `w = Nw3(); break;`; an inline does no harm) gives `beqz v0; move s0,v0` and `sw` before the join.
     - 00313cc0 (exact): two loops in one block with saved registers in an order no declaration list gives (counter s0 and index s1 below the strength-reduced pointer s2, limit s3, inner counter s4) = the SAME variables are used by the earlier loop too (`h`, `k` shared by both loops); a variable with separate live ranges is split into late temporaries, which then take the lowest registers. With the variables shared, almost any declaration order is exact. Vector pair zeroed lower slot first: `V q, p; p.Set(..); q.Set(..);`. Float first or second in the virtual slot's prototype moves `mov.s f12` two places up.
     - 203bb690 (exact): `beq 3; beq 2; beq 1; nop; nop; b L; move v,zero` = `switch (k) { default: return 0; case 1: ..; case 2: ..; case 3: ..; }` with `default` written first; it also leaves the delay slots of the whole function unfilled. MAX macro that evaluates the lookup twice.
     - 203938a0 (exact): `(f() & 0xff) == 0` on a bool result keeps `andi v1,v0,0xff`; `float t = m; t -= dt; if (0.0f < t)` keeps one register and `c.olt; bc1f`.
     - 203a4650 (exact): inline base-class constructors where every store goes through v0 while `move s0,v0` is scheduled in among them, and `move v0,s0` / `move s0,v0` follow the last call, = `#pragma opt_propagation off` (0+0 at once; 27+30 without it). Constructor written `N* C(N* t) { N* s = t; B0(t); ..t->..; f(t + K); s->x = 0; return s; }`, allocation `if (t) t = C(t); r = t;`.
     - 203e75a0 (exact): a loop body that keeps one walking pointer with offsets 0x3b0..0x3d9 from the owner = write every access as `a0->e[i].x`, never through `E* e = &a0->e[i]`. `andi v0,s7,0xff; beqz` on a flag that is a zero-initialised `u8` = `if (chg & 0xff)`. The register of a shared constant 1 follows statement order (`e.m24 |= 1` written before `chg = 1` and `five[i] = 1`).
     - 003144e0 (exact, 462): (1) an `int uv[4]` that stays in memory with direct `sw 0xf4(sp)` in one place and `addiu v0,sp,0xf4; lw (v0)` in another = the array is written through a struct view (`((Uv*)uv)->a1 = ..`) in the first and indexed (`uv[1]`) in the second; plain indexing alone is split into registers. (2) the inline that stores a vertex takes the uv as `const int&` (loaded after the vectors). (3) `lui/ori 0x4946..` test and Z record as in 001be740: `char* d = t->m10; Z* z = (Z*)((int)d + *(int*)&t->m1c)`. (4) temporaries numbered too early: one reused local, `int t = x / n; t &= 0xff; a = t << 24; t = y / n; ..`, or an inline `Cl(c, i, n)` returning the whole colour; both exact, separate named locals are 2+9.
     - 20395520 (exact, 494): `int ty = a1;` used everywhere gives the parameter a 16-byte stack slot (0xb0) instead of a 4-byte one (0xbc). `slt at,k,v0` on a counter that runs beside the loop counter (`addiu t0,1 .. addiu a3,1`) = `for (int b = 1, e = 1; b < 4; b++, e++)`. A 1-based table read at base-0x10 = `T* w = D[t] + k; w[-4].n`. Saved register of a loop local one too high (0+16, not moved by 100 declaration orders): read it through a one-line inline getter, `unsigned id = Cu(x)`; it then gets the register below x.
     - 20386770 (exact, 484): one loop with `sll; addu` on every pass while all others keep walking pointers = its element is read through an inline with an UNSIGNED index (`Wd(D* d, unsigned i)`), no pragma. Anonymous struct with bitfields inside a union does not compile ("undefined identifier"): name it. `lhu; sra 1; andi 0x3ff` = `(e->w >> 1) & 0x3ff` on the whole halfword, not a bitfield. Three `if (t == K) continue;` keep compares that `||` folds into a range. Loop bound register above the counter = `int n = l->m4;` declared before the `for (int i ..)`.
     - 001acfc0 (exact since with exactly that helper, `Lo(i, 0, i < 0)`, and no optimiser pragma; its last 85 register lines fell by the order of the locals, note 352): `n - 8 < 0 ? 0 : n - 8` on the ring counter is the `move v1,zero; slt v0,a0,zero; movn a0,v1,v0` clamp of notes 210/211 (asm helper `Lo(i, 0, i < 0)`). Not tried in batch 45, whose rules excluded asm for integer logic. Measured: the C spelling that does give the movn, `(i < 0) == 0 ? i : z`, switches off the filler that pulls fall-through instructions into conditional branch slots for the WHOLE function (a `nop` appears 30 instructions earlier), so no C form can match. The rest is typed. In that draft loads needed `opt_propagation off` + `opt_common_subs off` then; with the asm clamp the exact source has neither.
     - 20396c90 (exact, 541): `move v1,zero; li v0,1; movn v1,v0,a0` for a stored flag = the two values are enum constants: `enum { ZZ = 0, OO = 1 }; a0->m28 = c == 0 ? ZZ : OO;`. Plain 0/1, bool, u8, long all become `sltu` (60 spellings). Clamp to 100 whose variable takes a0 instead of v1: a second return, `Ck(int x) { if (100 < x) return 100; return x; }`, or `100 < h->m ? 100 : h->m` in the expression, not `if (100 < x) x = 100;`. Case labels in the order 1, 5, 2 give the tests 2, 5, 1: retail tests are the reverse of the source order. Player test used inside an expression one inline deeper takes its stack word after the others.
     - 203d70d0 (exact, 763): message-argument table at D_003f5310 = `struct Num { union { int i; float f; }; u8 t; char p[0x17]; void Si(int v) { i = v; t = 0; } void Sf(float v) { f = v; t = 1; } }` (stride 0x1c, five entries, pointer reloaded for each). `andi v1,zero,1; sll; or` when a flag is cleared = a one-line bitfield setter `void S1(int v) { b1 = v; }`. `bne v,10,L; li 9; beq v,9,M` where the second test can never be true = the original's `if (t != 10 || t != 9)`. A byte tested and then stored as an int without a second `andi` = `int z = a0->m68; if (z) ..Si(z)`.
     - 001ec910 (exact, 788): bit-set struct at +0x44/+0x30 (`int m0; int n; unsigned* p; int mc, m10`) with inline Clear/Or/Set. Retail's by-8 unrolling needs the count copied to a local (`int c = n; for (int i = 0; i < c; i++)`) plus `opt_rotateloops on`; with `i < n` on the member nothing is unrolled. `or t1,t1,t3` with the other set's word loaded first = `p[i] |= o->A(i)` through a one-line accessor. Hardware spin `andi; sltu; xori 1; bnez` = two inlines, `bool Rd(m) { return (REG & m) != 0; }` and `bool Bu(m) { return Rd(m) ^ true; }` (with `!` or `== false` a second sltu appears). Two parameters stored to and reloaded from the stack around the spin = volatile int locals. A constant loaded later than expected before a hardware write = the counter update is written after the register writes, not between them.
     - 00301440 (exact, 776, table 28 entries): object factory. Two shapes of "allocate and construct" are visible in one function. Shape A (`beqz v0; move s0,v0`, then everything through s0) = `{ void* r = alloc(n, 0); T* t = (T*)r; if (r) { ctor(t); .. } out = t; }`. Shape B (`beqz v0`, stores through v0, `move s0,v0` late, `addiu a0,v0,8` for the first call, `move v0,s0` at the end) = `{ void* r = alloc(n, 0); if (r) { K* p = (K*)r; ..stores through p..; f((char*)r + 8, ..); ..p.. ; void* q = p; r = q; } out = r; }`: the first call's address must be written from `r`, later uses from `p`, and the result goes through a third pointer. Real `new` with an inline constructor, or a constructor returning `this`, merges the copies and never gives shape B while exceptions are off. With `#pragma exceptions on` and a base class with a declared destructor, `new (0) N` DOES give shape B (00283ab0, note 371): try that first. In the sub-objects `m0 = 0` is stored before the vtable.
     - 00283ab0 (exact since; here near miss 11 structural + 8 register, 775; solved with real classes, `new (0) N` and exceptions on, note 371): same shape B 12 times and shape A once. All blocks match except the one at 0x284250 (derived class of the 0x155af0 class, vtables 0x1558a0/0x1558ac): only the scheduling order of its thirteen base-constructor stores differs. About 100 spellings of that block gave no change.
     - 002d24b0 (exact since, note 351; here near miss 3 structural + 0 register, 747, table 9 entries OK): script reader. The reading pointer must be a pointer to `union U4 { float f; unsigned u; }`: with `unsigned* p` and `((float*)p)[i]` the compiler folds `p += 2` into the next offsets (`lwc1 8(s2)`), with the union it keeps every `addiu s2,8`. A 4-byte struct read with `lwc1; swc1` through its address = `*(U4*)&k = *p`. A bitfield byte loaded again for the write after the compare = the compare reads it through a volatile reference. The percentage must be an inline of its own (`Pc(c)`) for the object/base registers to be right. Left: in the block at 0x2d2ca8 the increment before the last read of the pointer is still folded (about 60 spellings tried); solved by `p = (U4*)((char*)p + 8)` together with `opt_lifetimes off` (note 351).
     - 002d15e0 (exact, 829, table 16 entries; twin of 002d24b0): `union U4*` reader with `x = p->f; p++;` each time. Stack slots needed: all vectors of the function declared up front in slot order (including the ones of a single case), then the unnamed copies as explicit locals (`u = (d += b)` with `V operator+=` returning by value; `a = x; y = x;`), and the quaternion product in an inline of its own `V t; V k; t = Mul(e, &s->m80); k = t;`. The rotation of a vector by a quaternion is the `Rot` (vcallms 1824) asm of f_0029f0d0.cpp. `li 0.2; c.olt 0; b; nop` with nothing done in the branch = `Set(float t) { if (t < 0.0f) t = 0.2f; else if (!(t <= 1.0f)) t = 1.0f; m40 = t; }` called with 0.2f.
     - 00237f00 (exact, 796, table 49 entries): object factory, `switch (kind) { case n: return new (0) T; .. }`. Three allocation shapes in one function: external constructor = real `new (0) T` (class with `//@ __ct__..` mapping); inline constructor on v0 with no call = real `new` too; constructor with a base call (`beqz v0; move s0,v0; jal base; move a0,s0`) = `T* p; if ((p = (T*)alloc(sizeof(T), 0)) != 0) p->I(); return p;` with `I()` a member that calls the base's `I()` and then stores (a real `new` tests the copy: `move s0,v0; beqz s0`, +4 lines per case). Cases with `sw sp,..(fp)` = class operator new/delete with exceptions on. Vector member set from a temporary with a dead second copy on the stack: `V operator=(const V&)` returning by value, `m = V(0,0,0,0)` and `#pragma opt_dead_assignments off`.
     - 001cf6f0 (exact, 846): program start-up, about 40 `D_x = new (0) T(..)` in a row. Passing an object with a second base at 0x78 as `Base2*` gives `beqz a1; nop; addiu a1,0x78` for every global, also for the address of a static object: use real `struct E : A78, R3`. A base initialiser called through two nested member functions (`T::I()` calling `Ta::I()` that itself has a call) is not inlined; write its stores directly in the outer one. Two float constants stored in a row where the first store is not mixed with the next `lui` = the source has them in the OTHER order (`b = 1/60; a = 1;` prints a's store first).
     - 203db010 (exact, 904, table 30 entries): query switch over an actor. `lw a0,m; beqz; jal f; lw a0,m; beqz; lw t9` without a nop between = the second null test nested in the first (`if (p) { f(p); if (p) p->v00(1); }`). Object pointer kept in its own s-register across the call that computes an argument = named in a local first (`Vv* x = o->m58; x->v83((u8)e->m28->v22())`). List on the stack: `Q q; q.n = o;` after the default constructor, not a constructor with the owner; sum set to 0 before the count is read. `*out = flag inline with (Pr*, u8 k)` keeps the extra `andi` before the test of k.
     - 203dc710 (exact, 938, table 25 entries): list filter over a global list. Byte-clear loop with two nops before its branch and no alignment nop after = `u8 cnt[0xc4] = {0};`. Heading maths: `#pragma always_inline on` plus `Dg(a) = 180.0f * a / pi` as an inline puts the degree stores before the next load; with the angle-difference helper the result assigned to an existing local (`y = Ab(Dn(x, y)); float d = y;`, abs inline returning its own parameter) gives d in f0 and the constants in f1. `(float)a` and `(float)(b >> 1)` each named in a local before the multiply. A member chain read through a method (`list->Gk()` returning `n->ma4`) swapped the last v0/v1 pair. `if ((k < 0xc4) == 0) return -1; return k;` = `sltiu v1; bnez v1; nop; b next; li -1`.
     - 10381ce0 (exact, 918, no table: 27 compare branches): two list walks after one another. Second walk's list pointer in the LOWEST s-register while its counter keeps the first loop's register = one pointer variable used for both walks (its second live range is numbered as new) and a separate counter per loop. The other combination (shared counter, two pointers) gives the counter the low register. `sltu v1,zero,v1; bnez` on a 6-bit field = `int B() { return b0 != 0; }`, a `bool` return drops the sltu. Quotient of an int call result and a member: name the call result as an int first.
     - 001c0170 (NOT exact, later proven equal: equivalent/f_001c0170.cpp, note 383; here 31 structural + 45 register of 894; this draft had one comparison inverted, `<` for `>`): needs `opt_rotateloops on` (458 -> 49 structural). Indexing the point table as `pts[i]` instead of a walking pointer fixes the reload of the spilled table pointer inside the loops (49 -> 37). Packing the colour through an inline that takes four `int` arguments beats one big expression (34 -> 31); `float` or `u8` arguments are worse. Declaration order of the 17 float locals decides f20-f31 and the 0xd4-0xec spill slots; the best order found is in the draft. Left: the order of the first colour multiply against the sine argument at 0x1c0580, and three float registers that rotate.
326. 00234340 (1,644, particle emitter factory, two jump tables): 74, 41, 25, exact in four scripts. The parameter block's struct and all callee prototypes were generated from the offsets and arguments used in the body (build/_hand/me_139a.py `build`): the quickest way to draft a function that copies a big record out through setters.
     - Two vector locals declared once at the top and refilled for every call (`a.S3(x, y, z); f(t, &a, k);`) explain slots 0x90/0x80 that repeat in every case.
     - `slti at,v,2; bnez at` = `x > 1` (`x >= 2` and `!(x < 2)` give v0).
     - Registers of a long `(a ? 1 : 0) | (b ? 2 : 0) | ..` argument were decided by ANOTHER parameter of the same call: `u8` instead of `int` for the plain byte argument beside it.
     - `max.s f1,f1,f0` then `max.s f1,f0,f1` = two in-place helpers with `"+f"`, not one with a separate result.
     - Four values computed before they are stored = four named locals, then the setter.
327. 20381680 (1,611, battle results) PARKED at 55 lines, proven equal later (equivalent/), notes 336, 342, 343, 379; build/_hand/me_20381680.cpp (scripts me_138a-y.py). Everything after 0x2140 is exact apart from a few lines. Learned:
     - `E* At(unsigned i) { return i < (unsigned)idx ? buf[i] : 0; }` instead of an early return moved the result to the lowest s-register and fixed 22 lines.
     - `Df& r = d; r.B()` keeps a one-pointer object on the stack.
     - `u64 t = v; t *= (p + 100) / 100.0f;` with `//@ _f_ulltof at 001002e0` and `//@ __fixunssfdi at 0010cff0`.
     - `if (l < 5 && !((u8)(l * 2 + 5) > v))` for `slt at,v,x; bnez at`.
     - Open: in the three loops over it[] retail leaves a1 unused, as if one more temporary existed. A `u16` inline parameter and a count getter each bring the id loop from 13 to 5-7. Not the cause: dead locals, references, a nested list class, 39 pragmas. The double read of the count is still forced with `volatile`.
328. 002e02f0 (4,303, `ovl_1a2380`, creates the effect for a request: 14 kinds, 131 effect numbers, three jump tables). Whole function written as one draft from a folded listing (build/_hand/me_140a.py: labels only at targets, table cases named, bit-field stores and constructors collapsed), then 653, 601, 493, 348, 188, 121, 80, 39, 9, 0. Scripts me_140b-y.py. Lessons:
     - Every `beq` slot left as `nop` in the whole function: the draft had an `if (kind < 2 || kind > 7)` where a range switch filled the gap. In a later draft the plain `if` left the slots empty too and gave the right `sltiu at`; which of the edits in between caused that was not isolated.
     - `lui/addiu ..,-44` in front of a jump table with `addiu` = `switch (no - 44) { case 0: ..}`; with `case 44:` the compiler printed `addi`. That was the unpatched compiler: with today's default `3.0b38-switch` both forms give `addiu` (note 369), so use `- 44` only where retail reuses the difference.
     - `x = 0.0f; b = c == true ? MAX : x;` with `opt_dead_assignments off` AND `opt_pulloutconstants off` gives `mtc1 zero` first and an unaligned join. With the defaults the known 0.0 replaces `x`. The pair of switches moved only the clamp helpers.
     - Under that pair a value used three times (`m4 + m8`) must be written as an expression each time (or an inline returning it), not kept in a local: the compiler's own temporary gets the lower register.
     - `int v = m0; v += d;` (two statements) gave `lw a0; addu a0,a0,s0`; `int v = m0 + d;` did not.
     - A loop variable of another pointer type (`void* z` cast to `Ob*` at each use, returned as `void*`) keeps its own register and gives the final `move s0,v0`.
     - `u32 * u32` where the first load is the second factor: `x = m->u14.i; x = m->m18 * x / 100;` (x assigned twice, so it is not propagated).
     - `andi v1,a1,1` with a1 = 1 is `o->a0 = 1;`: the constant is shared with the compares around it.
     - Stack order: locals of inlines one level down come above those two levels down, so an inline that wraps another (Get over Look) puts the inner `&k` lower.
     - A load in the slot of a guard (`bnez v0; lw s5,0x20(s3)`) that a listing without nops hides: always check the raw listing for slots.
     - `VCLASS` ends at v99; for slots 100/101 with typed arguments add them after `VC100(..)`.
329. 0023a480 (5,342, `ovl_1a2380`, loads a scene file: a chunk reader with 12 kinds, 39 object types, then three passes that link the objects). One draft from the folded listing (build/_hand/me_fold.py ADDR, reusable, but build/ is not in the repository), then 389, 316, 286, 43, 16, 2, 0. Scripts me_141a-g.py. Lessons:
     - The fold drops `nop`s, so look at the raw listing wherever a slot decides the meaning. A long compare chain also leaves constants in registers that the case bodies use as arguments: follow them by script, not by eye.
     - The vector class is `struct V { float f_[4]; .. ((float*)this)[1] = y; ..}` with quadword copies through `*(__int128*)this`. With a union (`float f[4]; __int128 q`) a local V whose address never leaves the function cannot alias the source record, and `S3(d->a, d->b, d->c)` then reads and stores one float at a time; through the cast all three are read first. This one change took 286 lines to 43.
     - `lq v0; sq v0,member; sq v0,stack` = a setter that returns the vector by value and whose result is not used.
     - 16-byte slots follow the order of the declarations at the top of the function, first one highest; vectors used in one case only are declared there too.
     - The loops test at the bottom behind a guard, so the file has `opt_rotateloops on` from the first draft (not tried without); a compare `slti at,v,0x21; bnez at` is `v <= 0x20`.
     - The load in the slot of `if (flag)` is the index, declared before the test (`int k = d->i4; if (o->b0) ..`).
     - `lw; addiu; sw` of a cursor in memory = `*p++` on an `int*`; `grp = *p++ ? true : false` gives `lw v1; .. sltu v0,zero,v1` after the store of the cursor, `!= 0` does not.
     - `lwc1 f0,24(a); lwc1 f1,28(a); .. ` read in reverse order = arguments of an inline setter; read in order = separate statements.
330. 002203f0 (9,027, `ovl_1a2380`, applies one animation track: a switch with 337 table entries; read the curve's value, compare its priority, store it). The largest function so far. The source was generated by script from the folded listing (build/_hand/me_142a.py): group the cases by the shape of their tail first; 129 of them differ only in the offset. 2562, 1932, 629, 258, 145, 84, 59, 44, 14, 0. Lessons:
     - THREE SYMPTOMS, ONE CAUSE. Unfilled branch slots across the function, members loaded again for every use (`lwc1 f4,m; lwc1 f3,m`, even right after the store), and `mul; mul; add` instead of `mula; madd` in some of the length calculations all went away with one `__asm__ volatile ("sqrt.s %0, %0" : "+f"(x))` (notes 202(a) and the 002a2090 entry describe parts of it). Here the first of the four lengths is fused and the later three are not, from the same source line. When a listing has a `sqrt.s`, try the volatile form BEFORE looking for a switch, volatile members or `fp_contract`.
     - The same change on a parked draft: 001b8900 went from 7 lines to 2 with the volatile `sqrt.s`, then to 0 with `a0->At(a1).w`.
     - A two-way `switch (k) { case 1: goto done; }` in place of an `if` also leaves most slots unfilled, but not those round `lui` and `b`; a partial cure like that means the real cause is something else.
     - `opt_dead_assignments off` for the whole file: `lq v0; sq v0,var; sq v0,tmp` after `m40 = v;` or `v = c->Get();` with `V operator=(const V& o) { ..; return *this; }`.
     - Matrix copy `lq/sq` x4 followed by a second copy at another stack address = the same kind of `operator=` returning by value; the rows must be reached through a cast (`*(__int128*)f[0]` on `float f[4][4]`). With `__int128 r[4]` members the copy is split into four separate stack objects and the frame grows by 0xc0.
     - Clamp of three components with the loads in the order x, z, y or x, y, z = one inline `Set(float x, float y, float z)` with the clamps inside; local copies give neither order.
     - `*p = (*p & 0xffffff) | i;` with `int i = (int)(128.0f * f) << 24;` computed first.
     - A case that falls into the next one shows as the argument register being set again (`mov.s f12,f21` in one case only).
     - `bc1t` to the negative half of a rounding = `if (f >= 0.0f) return (int)(0.5f + f); return (int)(f - 0.5f);`.
331. 001f9220 (5,388, `ovl_1a2380`, particle emitter): PARKED at 2 lines, proven equal later (equivalent/), note 383; never exact. 2658, 1305, 690, 512, 402, 235, 176, 32, 2. Lessons:
     - A SYMPTOM CAN BE CURED FAR AWAY. Range helpers as inline functions with `const float&` parameters load the members in the right order, but every one of them adds temporaries to the function. Turning them into macros (`#define Rr(a, b) ((a) + (b) * Rnd() - 0.5f * (b))`) fixed two unrelated blocks (391 to 235), and turning a two-line "add this vector" helper into a macro made a third block exact that no local spelling (about 1,500 tried) had moved. When a block resists, toggle inline function / macro for the helpers of the WHOLE function before trying more local spellings.
     - Unfilled slots of conditional branches: `switch (x) { default: A; break; case 1: B; break; }` with `default` first, in place of `if (x != 1) A else B`.
     - One `V* d;` reused by six blocks fixes a0/a1 swaps; `{ V* d = &q->m30; Mv(&v, m, d); }` fixes v0/v1 swaps round one VU helper call.
     - `a * (b * (1.0f / 60.0f))` with the constant on the wrong side: `float k = 1.0f / 60.0f;` as a local.
     - Copy loop: `V* c = &s->tab[j]; V* q = &p[j].m20; *q = *c;` gives counter a2, base a0, offset a1; without the two pointers the counter sits in a1.
     - Random step: `static inline float Rnd() { union { unsigned int i; float f; } u; ..; return u.f - 1.0f; }`; `sqrt.s` with a separate output operand here.
     - Never solved, no difference in behaviour: the first of four length calculations has `lwc1 f1; mul.s f7,f1,f0`, ours `lwc1 f7; mul.s f7,f7,f0`. `l *= <loaded value>` gives retail's registers and `l *= 0.01f` does not; no way found to pass the literal so that it counts as loaded without an extra store.
     - TOOL TRAPS: `match.py` names its object after the source file, so parallel runs need different file names (two false "exact" results); a failed compile gives an empty listing, which a difference counter scores as 0.

332. 2026-12-23, two quick ones and one draft:
     - 00252150 (2,676): the seven functions of note 197 have more siblings than the opcode-skeleton search showed. `src/ovl_1a2380/f_0024eeb0.cpp` with
       the source record at 0x80 bytes (`p30[0x50]`) was exact on the first compile. Before drafting a big function, open the matched neighbours that share its unusual instructions (`grep -l vmini src`).
     - 0021a2b0 (505): the parked "one register choice in the last block" was the spelling of the getters, as in 0021aaa0. The dead first division reads its times
       through `float ta() const { int i = T(); return (float)i; }` and the first component through `xb()` (bytes or-ed in place); everything else keeps the plain getters.
     - `build/_hand/me_145a.py` (not in the repository; cosine of opcode 4-gram counts) lists the nearest matched function of every open one by opcode 4-grams (lengths may differ), in under a second.
     - 001c0170 (894, proven equal later (equivalent/), note 383): rewritten from 001c12d0, `build/_hand/me_001c0170.cpp`. Reciprocals `ks; kn; kr;` then the table pointer gives retail's block. Left: retail
       keeps `fi * (rb - ra)` in its own register across the phase sum and finishes green before red; and `ang` has to be coloured before `a0`.
333. Batch 46 findings (2026-12-23, 11 of 13 large functions exact, no near miss solved in that batch):
     - 203a3300 (exact, 1092, player control on the field; 5 runs: 69+41, 12+16, 0+9, 0+3, 0): drafted whole from 00387e90, 0029ea00 and 203a2d60. A test with an empty body kept in the code (`bnez v0,L; b L; nop; nop`) = a stick value that is computed and never read, written as a plain `float dd; if (flag == 0) dd = 0.0f; else dd = pad.m40;` (the same thing as an inline getter disappears). `andi v1,a0,0xff` into a NEW register for a byte local that is already masked, with the result flag in a0 = the byte is passed to its test inline as `const u8&`. Bit-reader loop with the flag number below the collected bits = copy the parameter into a local declared after them (`Bits(int k_) { unsigned bits = 0; int k = k_; ..`).
     - 10385380 (exact, 1222, copies a loaded save into the live game; 6 runs: 383+104, 28+71, 15+31, 11+13, 9+8, 0): one generic `do { } while (i < n)` bit inline is right for n = 3, 5, 8, 32 but for n = 1 the compiler folds it; the one-bit copies need their own inline with `while (i == 0)`. A global pointer loaded again in both arms after an `__int128` store (stores of `__int128` do not end the compiler's knowledge of the pointer; int and byte stores do) = read it through `*(G* volatile*)&D` in just those two setters; `volatile` on the declaration breaks the rest (25+21). Setters written as free inlines that use the global (`S84(a, b)`, `S410(i, v)`) load the pointer after the values, member functions before. A record copied field by field with block loops for its arrays = a written-out copy of all members where the arrays are small structs. `slt at,v,at` with a constant built in at = `v > 99999999`, not `v >= 100000000`. Keys on the stack go down in program order only among inlines of the same depth: a lookup used inside an expression sits one level away from one assigned to a local.
     - 2039b5f0 (2317): a big logic function falls quickly when every small helper is an inline taken from matched neighbours; 164+71 on the first compile. New small levers:
       - `switch` whose default body assigns `r = 1` reused the register of the last case compare; writing `case 0: default:` stopped that (the compare chain is unchanged, no compare for 0 appears).
       - an unused `V* pc = &c;` directly after filling `c` moves the address computation (`addiu t0,sp,x`) up in front of the constant stores.
       - `E* me = s->mc; me->m70->v17(..)` instead of `s->mc->m70->v17(..)` lets the load of the next statement slide into the tail of the previous one.
       - in an inline that loads two fields and compares them, a named local for a field (`k = p->m0; if (k == ..)`) swaps which of constant/field gets the lower register.
       - `dmg *= 1.4f; crit = true;` (int variable, compound assign, flag afterwards) gives the interleaved `sb` in the middle of the conversion.
     - 002fe4e0 (1994, menu window state machine): 92 -> 0 structural in five rounds, the rest was caller-saved registers. What decides those:
       - A function-level local that is assigned in several unrelated places (`fl`, `x`, `y`, `x0`, `y0` reused for later rectangles) is split by the compiler into webs that get the LOW registers; separate `int x = ..` locals per block get higher ones. When everything in a long tail is right but rotated by one register, merge or split such locals first.
       - The same sum written out twice (`y0 + h1 + a`, `y0 + h1 - b`) = one common-subexpression register that sits between the webs and the named locals; `int y1 = y0 + h1` sits one higher.
       - `x = (unsigned)x0 + x` swaps the operands of `addu` without other changes.
       - A clamp inline taking `short& p, short d, int m` called as `Fx(arr[i], hx, 0x140); Fx(arr[i + 1], hy, 0xf0)` puts the narrowing of hx/hy after the loop's own start values.
       - Guard of one loop moved to the very end of the function (note 229) again came from an inline masking its own parameter: `void SetB(unsigned v) { v &= 0x80000000; mc &= 0x7fffffff; mc |= v; m2 |= 8; }` called with 0. `and a1,v1,v1` before a loop = `void SetF(unsigned v, unsigned m) { v &= m; mc &= ~m; mc |= v; }` called as `SetF(fl, fl)`.
       - `if (!(r < n) || (t = tab[r]) == 0) { fail } else { ok }` puts the fail arm first; a `sb`/`sw` in the delay slot of the call belongs BEFORE the call in the source.
     - 00235cf0 (2096, scene builder: record stream -> objects, 17-case inner switch), about 11 runs. What mattered:
       - Each case has its OWN typed local (`T* x = (T*)s->v05(k, id); s->m18[i].m8 = (O*)x;`). One shared `x` for all cases swaps s1/s2/s5/s7; a second alias `Ob* b = (Ob*)x` leaves the object in v0 instead of s1.
       - Spilled locals get their stack slots in reverse declaration order: `int* p; u8 ok; O* last;` = last 0xbc, ok 0xc0, p 0xd0. Statement order `s->m24 = o->m24; ok = 1; last = 0; ..` puts the two spill stores after the first load.
       - A local vector filled member by member and copied with `lq/sq`: read it as `*(__int128*)&v`, not as a union member; then the three source floats are all loaded first.
       - Far array element (`lui at,1; addu at,v0,at; lw v0,-0x4c64(at)`) with index+base operand order: `int j = k * 104; x = ((R*)((char*)c->r + j))->m0;`. Plain `c->r[k].m0` gives base+index, or `addiu 0x7fff; addiu 0x339d` when k is a loop variable. 30 other spellings did not work.
       - `addu v0,v1,v0` for `p + *p * 16 + 4`: `char* n = (char*)(*p * 16); p = (int*)(n + (int)p + 4);`.
       - `lbu v0; nop` before a shared epilogue = the function returns `u8`; `move v0,v0` in that place means the return type is int.
     - 00294500 (never exact, proven equal later (equivalent/), note 383; here about 30 structural + 137 register): foot and step effects of a unit. Draft `build/_hand/u46_00294500_best.cpp`; all calls, stack slots and s-registers agree. What is left is one cause: from the first `Pos` to the end retail never uses a0/a1 for a temporary (v1, then a2, a3, t0) and does not merge copies into argument registers (`move a0,v1` before `jalr`, `move a1,v1` before the sound call), while mine takes a0/a1. 25 pragmas, extra parameters, a return type, pointer or by-value inline parameters and clobber lists on the VU0 block do not change it.
       - The `volatile` on the VU0 length block matters outside the block: without it the s-registers of the whole function change.
       - By-value `p = pos` through a class `operator=` that returns `V` costs one 16-byte slot per copy; `*(__int128*)&p = *(__int128*)&pos` costs none. Use the map of stack offsets to see which of the two each copy is.
     - 001f1830 (exact): sorts a list into 13 buckets and writes them out again; every copy loop is unrolled by 8 by the compiler.
       - An array cleared upwards (`addiu a0,a0,6; slti v0,a0,7; addiu v1,v1,0x18`) while mine ran downwards from the end: `#pragma opt_reverseloops off`. With it on, a counted loop whose index is used for nothing else is reversed.
       - Outer constant loop with `slti at,j,7; bnez at`: `for (int j = 5; j <= 7 - 1; j++)`. `j < 7` gives `slti v0`. (Same rule as `>` for if statements.)
       - List pointer and count kept in registers = locals, count declared before the pointer; written as `s->l[q][i]` and `cnt[q]` both are read again in every step.
       - Loop counters declared inside each `for` (`int i`, `int j`), one shared counter at function level gives 80 to 280 wrong registers.
       - `bnez s2; nop; move s2,zero; move v0,s2`: `n = n == 0 ? 0 : n; return n;`. `if (n == 0) n = 0;` adds an alignment nop after it.
     - 0021aaa0 (exact): evaluates a packed 24-bit quaternion curve with extrapolation, the sibling of `0021a2b0` (exact as well, note 332) and `0021c200`. Started from the draft of `0021a2b0`; first compile was 647 lines off, mostly shifted slots.
       - What closed the registers is the spelling of the 24-bit decoder, and it differs per block: `int x = b[2]; int y = ..; int z = ..; x <<= 8; x |= y; ..` in most blocks, `int x = b[2]; x <<= 8; x |= *(unsigned char*)&b[1]; x <<= 8; x |= *(unsigned char*)&b[0];` (bytes read in place) in the others. Give the key struct both sets of getters and cross them block by block. It solved `0021a2b0` too (`ta()` and `xb()`, note 332).
       - The float getter also has two spellings: `return K * (float)X();` and `int i = X(); return K * (float)i;`. The second fixed the load order of six keys that are decoded into plain float locals.
       - Return-pointer home, `lw t0,N(sp)` after `addiu a3,sp,N`: `{ Q* o = out; o->q = q.q; Q* volatile* p = &out; *p; }`. With `Lh(out).q = q.q;` the two registers are swapped.
       - An extra 16-byte slot for a result that is thrown away: declare the callee as returning the class, `f_001eab40(o, d * (float)n);`, instead of passing a named local.
       - `(u - a) / (b - a)` with both keys addressed through `m4[n - 2]` and `m4[n - 1]`: two pointer locals first, then the call; as inline arguments the second key is computed first.
     - 001c12d0 (exact, no assembly): ring-shaped mesh, vertex and texture coordinates per ring; types from `001bf8d0`.
       - Unrolled loop with offsets 0x20(s2), 0x40(s2).. and one `addiu s2,s2,0x100` at the end, while mine stepped the pointer between the copies: the vector fields are array elements. `((float*)p)[0] = ..; ((float*)p)[1] = ..;` (or `float f[4]`) instead of `p->x`, `p->y`. The order of the increments does not matter.
       - A pointer walked in a loop with calls and spilled to a slot BELOW the compiler's own temporaries (trip counts, hoisted addresses): one function-level variable used by two separate branches. The second live range gets a new number and so the last slot. Declared per block it gets a slot above them.
       - The base address passed to the call after the loop is written out again (`&D[n - 1]`), not taken from a variable; it becomes a hoisted temporary.
       - `mul.s f0,f0,f30` for `sin * r` where every order of the factors gives `f30,f0`: compound assignment in an inline, `float c = v.f[i]; c *= s; return c;`.
       - Reciprocals: the order in the source was the reverse of the order of the divides, `ks = 1 / nr; kr = 1 / (nr - 1); kn = 1 / (n - 1);`, placed before the next field load.
       - Shared case bodies: `case 1: if (solid) { ..; goto fill; } default: ..; fill: ..; break;`.
       - Soft-double names: `//@ fptodp = f_0010e5c8`, `//@ _dpfgt = f_00100230` (`f_00100250` is `_dpflt`).
     - 0029fda0 (exact, 9 runs; assembly: only the VU0 vector blocks already used in `002a7790` and `002a62b0`): ground and wall collision step of a mover. Types from `002a24f0`, vector class from `002a7790`, scale block from `002a62b0`.
       - `b L; nop; nop` right after a switch, with the breaks NOT sent on to the end of the enclosing if/else: a statement that generates no code follows the switch (`Nop(&h)`, `static inline void Nop(const void* v) { const void* p = v; }`). Without it the breaks jump straight to the outer end.
       - `x = getter ? getter : default` written `b L; lw` = inline `if (!p) return D; return p;`.
       - Small switch: the tests are emitted in reverse order of the cases in the source, the bodies in source order.
       - Two dead `addiu v0,sp,N` before the one that is used: `Nop(&a); Nop(&a);` in an inline with a reference parameter, and the used address taken by a fresh pointer. If the used one must come last: `F(const V& a_) { const V& a = *(&a_); ..`.
       - `lbu v0,2(v0)` on a local whose address was just used for the store: read through `const A8* b = a;` in an inline that got `&A`.
       - Vector operations pass references (`Add2(const V& a, const V& b)`), not pointers: with pointers the address of the temporary is taken twice and the order changes. Pointer copy `const V* p = &a;` only for the scale that swaps v0/v1.
       - An unused 4-byte stack slot with no code: a two-element array of which only [0] is used.
       - Slots by depth: temporaries of the statement first, then locals of the first inline level, then the second. A slot in the wrong group = one wrapper too many or too few.
     - 001bb940 (exact, 7 runs; assembly: VU0 vector and matrix blocks, one `min.s`; the blocks of `001bb370` were reused): cloth and chain step. Never leave VU work for last on principle: with the blocks taken from a matched neighbour, the plain C is the whole job.
       - `lui at` sorted lists: `if (this == n) return true; return false;` as an inline gives `bne; daddiu v1,zero,1; b; move v1,zero; beqz v1`. `return this == n;` is merged into the branch.
       - Flag byte read twice, once before and once after the branch, for a bitfield store: test it through `((volatile N*)a)->b5`, store through the plain pointer.
       - Member arrays of a struct with a constructor give a real construction loop in the prologue. Use `__int128 m[2]` and cast.
       - Loop constants hoisted in the wrong order and registers: declare them as float variables before the loop, in the order of the loads (`float z0 = 0.0f, one = 1.0f, lm = 1.9f;`).
       - Address moved into the delay slot of an if with two assembly arms (`addiu v0,sp,N` common to both): declare the pointer without a value and assign it after the first assembly statement of that arm.
       - `v0`/`v1` swapped between a loaded pointer and a constant 1 set right after it: take the address into a local before the statement that sets the flag.
       - Constructor inline on a local object: `Obj* op = &o; Ctor(op);` keeps the address in an s-register; `Ctor(&o)` folds it.
     - 001c4fa0 (exact, 3 runs, no assembly): GS strips with a texture; companion of `001c69a0`. The packet pointer is a local whose address goes to a call, so every step is `lw p; sd; lw p; addiu; sw`: write `*p = v; p++;`.
       - An inline function called inside a loop body stops the unrolling by 8. The same expression as a macro unrolls (`#define Ps(a) ((long)((a) * 16 - 8))`).
       - Two loops over the same range: one counter `int x, k;` at the top of the function for both, and the bound written in the condition (`x < aw / 64`). Separate counters or a count local move all temporaries by one register.
     - 001e0210 (never exact, proven equal later (equivalent/), note 383; 2,208, bloom packets, sibling of `001e2780`): 248 structural + 706 register from 856 + 309, draft `build/_hand/u46_001e0210_best.cpp`. All loops now have the right shape; no assembly. Left: the pointer of the last two vertex loops lives in its own register (retail steps `s4` itself), which shifts most temporaries. `001e2780` is proven equal as well (note 383). Findings:
       - MWCC unrolls by eight only below a body size, and the way the packet pointer steps counts. `struct V { long u, xy; }; V* q = (V*)p; .. q->u = a; q->xy = b; q = q + 1;` unrolls bodies that `*p++ = a; *p++ = b;`, `p += 2`, `(V*)p + 1` with casts, or `p[0], p[1]` leave alone. Divisions are then shared between neighbouring passes (11 `div` for 8 passes and the remainder, as in retail).
       - `q++` twice in a body merges to one step of 32; `q = q + 1` keeps two steps of 16.
       - A loop of four that must stay a loop (`slti v0,j,4`) takes its count from a local that only becomes constant late: `int n = size / 64;` with `size` known.
       - Second vertex of a strip as `cx + (a1 + 0x400)` with its own reduced counter: `((j * (w * 16) + z) + d) + cx` with `int w = 64, z = 0; int d = w * 16;`. With a literal 0x400 it becomes `(j + k) << 10` per pass; with `(j * d + d)` the step 0x2000 sits in a register.
       - `size * (j * 16) / 8` beside `(j + 1) * size * 16 / 8`: the different spelling stops the two equal values of neighbouring passes from being shared (-107 lines).
       - Spilled value set by `movn`: `int psm = 0; psm = s->mad == 0 ? psm : 2;`. `s->mad ? 2 : 0` gives `movz`, an `if` gives a branch.
       - `build/_hand/u46_unr6.py` scores a small loop against an address range of the listing, 150 spellings in about a second. Far cheaper than full compiles for such loops.
     - 0013a690 (exact since, note 366; here 2+0, was 3+3; same body as 0013a5f0): sharing the 0013a5f0 source plus `optimize_for_size on` gives every instruction; the only thing left is the alignment nop in front of the epilogue, which size mode never emits. Without size mode the nop is there but `li v0,1` is hoisted above the `sll`/`addu` of the `m14[a2]++` address. No guard/early-return/else/do-while shape and no other single pragma gives both. The missing piece was an inline helper with two returns, in normal mode without `optimize_for_size` (note 366).
     - 001ffaa0, 203cf240, 001b04b0, 002c7550, 00310fc0, 203b04a0 (unchanged in this batch; five are exact since: 001ffaa0 by a sibling's helpers, note 361; 203cf240 by its sibling, note 363; 002c7550 by the compiler patch, note 369; 00310fc0 by the sibling's in-place conversion `Uz(P*, int& a, int& b, int f)`; 203b04a0 by real classes with declared destructors and exceptions on; 001b04b0 is proven equal, note 379): no single pragma of 19 (batch 46 sweep), no local/inline-helper split and, for the last two, none of the 80 to 120 declaration orders tried (flag against the four coordinates; node pointers against the rest) changes the remaining lines.
     - 002d24b0 (exact since: cast step plus `opt_lifetimes off` TOGETHER, note 351; here 3+0): ten spellings of the `p += 2; v.z = *p` step (extra `p++`, `*p++`, `&p[2]`, dead reads) with opt_dead_assignments, opt_propagation or opt_lifetimes off all still fold to `lwc1 8(s2)`.
     - 0029f270 (never exact, proven equal later (equivalent/); here 7+7): a named `float z = 0.0f` compared and returned is folded back to the same code; the missing `mov.s f12,f0` pair is not a named-zero effect.

334. Two drafts moved on 2026-12-23, both open then, both proven equal in note 383:
     - 001e2780 (1,264): 216 to 137 structural lines, draft `build/_hand/me_001e2780_c.cpp` (tools `me_147a.py` to `me_147q.py`; a full compile and score is about 0.05 s per variant with ten workers).
       The right number of divisions (10 `div`, shared between neighbouring passes) comes from CARRYING the numerator: `int o = 0; for (..) { x = cx + o / m; o = j * S + S; y = cx + o / m; .. }`.
       Left: retail's numerators are `t + (k+1)*S` in one addition, ours `S + (t + k*S)`, and retail divides afresh at the top of each pass of eight. With `o = (j + 1) * S` everything after the loop
       lines up (599 raw lines against 865) but the later passes multiply. `o += S` divides the right number of times but adds serially. An index stepping by 16 folds and shares, but is never strength-reduced.
     - 001c0170 (894): see 332 and, for the outcome, 383. No spelling out of about 600 keeps `fi * (rb - ra)` in its own register; pragmas do not either. Declaration-order search over the floats (`me_146p.py`) reached 12 of 15 registers.
     - `me_climb.py`, 500 s on 001f9220, 00207420, 002b8d30, 001b2240, 0021c200, 001d97f0: no change on any. These need a new reading, not a search. (So it was: 001d97f0 became exact with the float first in a prototype, note 367; the drafts of 00207420, 001b2240 and 002b8d30 had real errors, notes 380 and 381; all but 001d97f0 are proven equal.)

335. 001c91c0 (exact, 2,708, depth-of-field layer packets, companion of 001c4fa0/001c7400; no assembly). Whole function as one draft from a listing with the `*p = v; p++;` pattern collapsed (build/_hand/me_148a.py), then 291, 184, 58, 10, 7, 0 structural lines. Scripts me_148a-z.py.
     - Four row bases computed as x, x + 16, x + 8, x + 24 = a CSM1 palette in swizzled order, not an unrolled loop. Written as four small loops, `for (k = x + 16; k < x + 24; k += 2)`: the bound relative to x keeps the index from becoming a stepped pointer.
     - `opt_unroll_instr_count 127` seemed to give the right shape and was wrong. It also resets every optimiser switch set before it, so a switch sweep that puts pragmas in front of it reports no change for all of them.
     - A 0.0f shared in f20 across calls where retail reloads it: `opt_pulloutconstants off` (also note on 0029c9f0).
     - Strip count: `int st; if (a != b) st = 0x20; else st = 0x40;` puts the division before the constants; the conditional expression does not. A nested loop with its own `int u`, `int v` instead of the shared x, y fixed the last three registers.
     - Spill slots: declare the names first, in slot order from the highest, and assign later.
336. 20381680 (1,611, never exact, proven equal in note 379): 55 lines -> 0 structural + 117 register lines. New draft build/_hand/me_20381680.cpp (old one: me_20381680_old55.cpp).
     - `opt_dead_assignments off` together with `opt_pulloutconstants off` (the pair of note 328): 119 -> 27. Each alone does far less.
     - An operand retail loads after the other one is a `const int&` parameter (`Add(const int& d)`, `Mul(v, const int& p, mx)`).
     - `if (r.B() != false)` keeps the `andi 0xff` before the branch; `bool r = A() == true; if (!r) r = hi == 5; return r;` gives the chained `xori; sltiu`.
     - A switch label whose compare survives although it returns the same as default: `default: n = 1; case 3: return 1;` (an assignment that is dead, kept by the switch above).
     - Left: temporaries in three loops are one register off, as if retail had one more short-lived value in a1.
337. Sweep of the optimiser switches over all 168 saved drafts: `python build/_hand/me_149a.py "opt_x off" ...` (14 s per switch; not in the repository). A gain here is a hint, not the cause: all three below became exact WITHOUT the switch named (notes 338, 357, 371). Improved: 002c4fc0 (21 -> 6, `opt_common_subs off`), 00320f20 (14 -> 5 with `opt_loop_invariants off`; now 4 with other helpers, me_149_00320f20.cpp: only the count load through its own base is left), 003f6290 (16 -> 9, `opt_propagation off`).

338. 002c4fc0 (exact, 159). `mov.s fN,fN` is a value stored and read back from the same address by a plain read; the compiler forwards the stored value. Source: `static inline void Mu(float& p, float k) { p *= k; }`, then `Mu(G1, k); G2 = c * G1;` with `opt_dead_assignments off`. Found by searching matched functions for the same odd instruction: `build/_hand/me_150d.py`.
339. 003f6290 (208, exact since with `exceptions on` and real classes, note 371; here 9 -> 3 structural): first draft that keeps the extra saved register. The clear loop steps a pointer made before the base constructor: `char* p = (char*)n; I0(n, own); ... for (i < 24) { ((N*)p)->m18c[0] = 0; p += 4; }` (me_150l.py, variant lc1f00; saved by me_150n.py as me_150_003f6290d.cpp). Retail steps a second copy of it in v1 and never reads the first.
     - No effect: helpers taking the pointer by value or by reference, two pointers, nested or row-object clear loops, real constructors (me_150h.py to me_150o.py). Real constructors ARE the answer, but only with exceptions on and declared destructors (note 371). 003a4180 has the same shape and the same solution.
340. 001f9220 (still 2 lines; proven equal in note 383): about 1,000 more spellings of the last length and the lines after it change nothing for the better (me_150p.py to me_150t.py).
341. 00320f20 (still 4 lines here; exact since, note 357: the flag at 0x30 belongs to the inner object): 1,584 crossings of base-pointer helpers and switches leave the count load folded into `0x18(a2)` (me_150u.py).

342. 20381680 (proven equal in note 379; 117 -> 72 register lines, structure right; build/_hand/me_20381680.cpp, before: me_20381680_old117.cpp; scripts me_151a-i.py).
     - A global that the loop hoists into the wrong register: read it through an accessor that takes the global by reference, `int Atp(Pl* const& p, unsigned i)` called `Atp(D_0037f9b4, k + 0x15)` (8 -> 0 in the first loop).
     - Global pointer and id swapped around a lookup: load the global inside the inline (`Gi(id) { Mg* g = D_0037fe88; .. }`) instead of passing it (5 -> 0).
     - Running id against accumulator: `const int& a` parameter and `int id = a;` before `int m = 0;`, in the one-step reader only. The same change to the counted reader costs 400 lines.
     - Two loops over the same list share one `int i` declared before the object pointer (11 lines).
     - `*s->Pp(s->m4c++) = v` for one of two byte appends, `Sb(..)` for the other (5 lines).
     - Left: 532-667 keep a1 unused in three neighbouring loops; 213-227 and 1138-1153 swap id and accumulator; 1346-1548 swap the element and the index; 342 operand order.
     - Trap: a variant that does not compile gives two empty listings and scores 0. A scorer must also check the listing length.

343. 20381680 (proven equal in note 379; 72 -> 40 register lines; build/_hand/me_20381680.cpp; scripts me_152a-f.py).
     - An element pointer coloured before all the short temporaries (lowest free register) = ONE function-level variable used by several loops. Its later live ranges are split and numbered last. `E* ee;` shared by two of the three list loops: 70 -> 40.
     - Constant start of a counted reader: `int id_ = 0x1bb; if (Rx(id_, 2) == 0)` with an unsigned id parameter (6 lines).
     - Left, 532-667: with a separate `int nn` for the count of the id loop every value is in retail order, except one unseen value between the two stepped pointers (a1). Same gap in the two loops before it. A list object with methods, item accessors and pointer/reference spellings do not produce it.
344. 001b5b00 (exact, batch 47): read the numbering from retail before trying spellings. Highest number is coloured first and takes the lowest free register. Declared variables < optimiser temporaries (source order) < expression temporaries. (Full text was in build/_recipe47.md, not in the repository; docs/sregs.md has the numbering.)

345. 001b2240 (never exact, proven equal in note 381: equivalent/f_001b2240.cpp; 764 -> 762 instructions like retail; scripts me_152g-k.py). The joined x/y word is a 64-bit value of its own (`long xy = x | (long)(int)(16.0f * y0) << 16;`), which removes the extra `dsll32; dsra32`. Left, 16 lines: the compiler moves the word into the store, retail computes it before the first store and keeps it in x's register (t7).
     - No effect: inline packet writers in every argument order, `|=` in steps, updating x before the store, declaration at function level. Keeping `int x` for both gives retail's registers but the extra pair (me_001b2240_n.cpp), and is WRONG in behaviour: retail combines the word in 64 bits (note 381).

346. 002b8d30 (never exact, proven equal in note 380 after an error was removed: the draft passed the whole byte, `pg = bb`, instead of `bb & 0xf`; here still 4 lines, cause of these known; scripts me_153d-s.py). Correction to note 304: the header is not a scheduling question.
     - `n = bb >> 4; h = e->m30; pg = bb & 0xf; if (h)` already gives retail's order. It only breaks because our byte `bb` sits in a0, the register the load of h needs, so the `andi` cannot move into the branch slot. Retail has bb in a1.
     - On the other path (`c >= 0x10`) the page bits (retail a0) overlap bb. They must be coloured before bb, and the constant ~0xc0 (v1) before both. Declaration order of bb and v2 has no effect (119 orders).
     - Proof: with bb merged into `x` or `al` (other registers) the header is exact. With the page mask written after `c -= 0x10` bb goes to a1 and the header is exact, but 9 lines on that path are out of order (variant a_b_200 of me_153o.py).
     - Untried: a reason for bb to be numbered below the page bits, for example a live range that is carried round the loop, as `x` has.
     - A score that counts lines in place hid the right header for 1,000 variants, because one extra `nop` moved everything after it. Compare the block itself with registers ignored.
347. Switch sweep over the 12 nearest drafts (me_153c.py, 29 switches, 14 s): no gain on any that is close. Scope sweep of every local of 20381680 (local, own function-level, shared by name; me_153a.py): no gain either.
348. 001f3290 (exact, batch 47): `opt_reverseloops off` and the arrays used directly in every loop. Stepped pointers are numbered in the order the arrays occur; a pointer local is numbered before all of them.

349. 0021c200 (never exact, proven equal in note 379; still 7 lines; scripts me_154b-i.py). Retail wants result pointer v1, key pointer a0, index a1. Ours gives index v1, pointer a0, result a1.
     - An inline with an empty-destructor local (`Lk l;`) that also copies its pointer argument (`K* q = k;`) puts the result pointer in v1, but index and pointer are then a0 and a1, and the local takes a stack slot retail does not have (frame 0x10 too big).
     - `Lk l; int j = i; K*& q = k; q += j; return Dec(q);` gives all three registers, at the price of four extra instructions (the pointer goes to memory).
     - No effect: conditions on a constant parameter in 16 forms, parameter order, the index computed in the caller, in the helper or at function level.
350. 002b8d30: `opt_lifetimes off` with 119 declaration orders changes nothing (me_154a.py).

351. 002d24b0 (exact). A pointer step before the last read of the pointer (`addiu s2,s2,8; lwc1 (s2)`) that ours folds to `lwc1 8(s2)`: write the step as `p = (U4*)((char*)p + 8)` AND set `opt_lifetimes off`. Neither alone is enough. With the switch on, the last range of the pointer becomes a variable of its own with one definition and is folded into its use.
     - 00207420 (never exact, proven equal in note 381, which also found that the draft wrote the last packet entry twice; here one folded step): with the switch on, one function-level `n` shared by both loops and the parts of me_00207420_rl.cpp, only the step before `f_001417d0` is folded (me_155c.py `Bfn_u0`, 1,502 of 1,504 instructions). With the switch off the step is right, but the last loop's count is not in a0. 225 ways to join the last range to an earlier one (dead branches, equal arms, self copies) are all merged away (me_155f.py).
     - 0012e270 (exact since, note 373: volatile fields in the struct; here 3): the same recipe has no effect on the kept `addiu a1,a0,0x4ec` (270 variants, me_155h.py).
     - 002c7550 (exact since, note 369: a compiler difference, patched; here 1): the `addi` is the switch's own range subtraction. `switch (k - 1000)` with cases 0 to 13 is 130 lines off, so the switch is on the plain value (me_155i.py).
352. Batch 47 (9 of 20 exact):
     - Only s-registers wrong: put all locals on one line and try every order. 001acfc0 lost its last 85 register lines that way (6 of 720 orders are right).
     - Take the draft's `opt_*` pragmas out again once the real cause is fixed.
     - `if (r) { T* p = (T*)r; p->C(arg, r); r = p; }`, the constructor passing `r` on, gives `move s0,v0; move a0,v0` and later `move v0,s0` (002b5f10).
     - Address temporaries in reverse order in a zeroing constructor: the fields are cleared last to first.
     - Two byte offsets for one loop counter: a second counter in the `for` header.
     - Both never exact, both proven equal later (equivalent/): 0021d590 (0+1): one `addu` with its operands swapped. 00231f70 (0+9): hoisted constant 1 and table pointer swapped.

353. 0021d590 (never exact, proven equal in note 379: equivalent/f_0021d590.cpp; 1 line; scripts me_156a-g.py, about 5,000 variants). In the third branch retail has `addu t4,s1,s2` for the element (index first) and `addu t3,a1,t4` for the write (index first). Every variant falls into one of these groups:
     - element read by subscript, write as `in[kk]`: only the write's operands are swapped (1 line).
     - element address formed as a pointer value (`T1(K& e)`, `&s->m4[i]`), write through a byte offset: only the element's operands are swapped (1 line).
     - element read by subscript, write through a byte offset: both orders are right, but the element is no longer shared with the read and t3/t4 change places (8 lines).
     - One-element structs, unions and rows for the tangents, accessor inlines and the order of the product change nothing.

354. CHECK THE LOGIC BEFORE THE REGISTERS. Five "register" near misses were wrong readings (scan: build/_hand/me_158b.py, not in the repository, 20 s; it lists branch targets and constants that differ when registers are ignored):
     - 00289860 (exact): the shifts of an index give the element size (`((i*8-i)*8-i)*16` = 0x370); the draft's struct was 0x310.
     - 002aa320 (exact): the failed test jumped to `b end; move v0,s2`, so it returns the pointer, not 0.
     - 203e98c0 (exact): a null entry ends the loop (`if (e == 0) break;`), it is not skipped.
     - 003009c0 (exact): the first test's branch jumped past the next check, so that check is inside the first `if`.
     - 0012e270 (3 -> 2): same, the second null check is inside `if (r == 0) { }`. Left: the kept `addiu a1,a0,0x4ec`, solved in note 373.
355. THE STYLE OF HARDWARE ASSEMBLY CHANGES THE WHOLE FUNCTION. One `__asm__ volatile ("...")` statement anywhere in a function stops several late folds in the rest of it; `asm { }` does not.
     - 002c4be0 (exact): the stack switch as `__asm__ volatile` keeps `bne; daddiu v1,zero,1; b; nop; move v1,zero; nop` for `bool r; if (a == b) r = true; else r = false; return r;`. No opt_* pragma is needed any more.
     - 2039a3f0 (exact): `max.s` through an `__asm__ volatile` helper instead of FMax of auto.h.
     - Use it only where the function has a hardware instruction anyway. An empty statement for the effect is not allowed.
     - Operands must be plain variables (`"r"(p)`, not `"r"(&r)`). `.word` is accepted only as the first instruction of a statement; `cfc2.i $t1, $vi0` and `vcallms N` work.
     - No effect on 001f9220, 002b8d30, 0021c200. 001e6cf0 and 001e9e10 get worse (42 lines for a clean rewrite, me_164a.py).
356. Fable on 001f9220 and 002b8d30 (no change; both proven equal later, notes 383 and 380):
     - 001f9220: a scheduling difference before register allocation. In retail the load of `s->m270.x` comes after the first `mul.s`; something that counts as a load, or is deleted later, takes its slot.
     - 002b8d30: header and else path can each be made exact, not together. The page bits must be alive across the creation of the mask constant and be coloured before `bb`.
     - `mul.s f7,f7,f0` may be two values in one register; the operand's register shows what it overlaps.

357. A FLAG THAT BELONGS TO THE INNER OBJECT. 00320f20 (exact, had stood at 4 lines through 1,584 variants of note 341; no opt_* pragma needed):
     - Sign: the outer test `if (t->m30)` and the loop's "not found" exit jump to one shared `li v0,-1`. Then the test is inside the same method as the loop: 0x30 is byte 0x18 of the object at 0x18 (`int Al() { if (m18) { loop } return -1; }`).
     - The kept `addiu t2,a2,0x18; lw t0,(t2)` that all the switches failed to produce then comes by itself.
     - Registers: small methods `Ts(i)` / `St(i)` that recompute the word and bit, and the counter declared before the limit (`int i; int c = n; for (i = 0; ...)`).
     - 0012e270 (still 2 lines; exact in note 373): 2,490 more variants (me_166a.py, me_166b.py) keep `lhu a1,0x4ec(a0)` folded. 0029f270 (still 17; proven equal later): 1,972 forms of the step length (me_165a-d.py); the missing `mov.s f12,f0; mtc1 zero,f0` never appears.

358. THE dsll32/dsrl32 PAIR. SOLVED in note 376: it is `v & m` with m = 0xffffffff in a general bit setter, none of the forms below. 002d8450 (exact since; here 2 -> 1 line; only `dsra32` against retail's `dsrl32`; 002d8310 has the same `mc = 0; mc |= v` step). What each form gives:
     - `unsigned` in a register widened to 64 bits: `dsll32; dsrl32`. Straight from memory it becomes `lwu` instead.
     - any 64-bit value narrowed to 32 bits, to `int` or to `unsigned`: `dsll32; dsra32`, never `dsrl32`.
     - `(v << 32) >> 32` with a signed `long v` fed from an `int` load: `lw; dsll32; dsra32` and no further narrowing (the present draft). With an unsigned first shift it becomes `and` with a mask built by `pcpyld`.
     - `k >> 32` of `(unsigned long)x << 32`: the right `dsll32; dsrl32`, but then a narrowing pair before the `or`.
     - A 32-bit wide bitfield puts the value on the stack.
     - About 3,700 variants: me_167a-g.py. For 0012e270 (solved in note 373), a small struct passed by value gives `lh`, still folded.

359. 0013a870 (never exact, proven equal in note 380: equivalent/f_0013a870.cpp; 82 -> 67 lines, registers only, about 4,000 variants in me_168a-h.py). What moves what:
     - Per-case locals for `src`/`dst` instead of function-level ones; loop step in the middle (`P; i++; P`) gives retail's order in case 1.
     - `__asm__` ppach with the order `m, dst, t/u, i, src`: the first copy loop is all right (src a0, i a1, dst a2, m a3), but the saved pointer `p2` gets a3 and every later register shifts by one.
     - `asm { }` ppach with `p2` declared first: `p2` is right (v0), but src and dst are swapped. With the address built in its own `u32 k`, dst is right (a2) and src and m are swapped.
     - The place of `p2` in the declarations, inline copy/pack helpers and 16 optimiser switches change nothing useful.

360. 001de030 (never exact, proven equal in note 380; really about 4 instructions; the raw count of 134 is only the shift, use the aligned count of me_169a.py). In the dot product retail reads each component through two pointers set twice: `v1 = s1 (&p.y)`, `a0 = &ax.y`, then `v1 = s0 (&p.z)`, `a0 = &ax.z`.
     - `opt_lifetimes off` with a cast step on `w` keeps the `ax` addresses; the two copies of s1/s0 are still folded. 864 variants: me_169a.py, me_169b.py.
     - Not the effect of note 355: with an `__asm__` statement in the function (diagnosis only, me_169c.py) the whole function changes (182 lines). So the copies come from plain C++.
     - me_001c0170.cpp does not compile (helper `LM` is missing), and u45_001c0170_best.cpp has an inverted comparison (note 383); use equivalent/f_001c0170.cpp.

361. LOOK FOR A MATCHED FUNCTION WITH THE SAME CODE BEFORE TRYING SPELLINGS. 001ffaa0 (one swapped `or` since batch 46, 2,400 more variants tonight) and 001ffc50 (223 instructions, never drafted) both became exact at once with the helpers of the matched 00209cd0: `v | (Clut(0) | Hi(bank))`, `Clut`/`Tex` reading `D_0037f290` again in each call, `Hi(int v) { return (u64)(unsigned)v << 56; }`.
     - `python build/_hand/me_rank.py 0 1 > build/_rank0.txt` (these scripts are not in the repository) scores all open drafts with aligned counts (7 s); `python build/_hand/me_simwin.py` then lists, for every place where a draft differs, the matched functions holding the same nine instructions with registers ignored (`address:hits`).
     - Leads of the first run (exact since: 002f5570, 0029ac90, 0040c0d0, 203cf240, 203c3830, 00283ab0; proven equal: 001c7400, 002a17a0, 20381680, 00310b30; the sibling itself was the solution for 002f5570 and 203cf240, note 363, while 0029ac90, 0040c0d0 and 00283ab0 needed exceptions, note 371): 002f5570 (0030d1f0, 0030d650, 0030da70), 001c7400 (001c7e50, 001c5fe0), 002a17a0 (203dc710, 002c0b20), 0029ac90 (002d5fb0), 0040c0d0 (0040b420), 203cf240 (203cf420), 203c3830 (203c2490), 20381680 (00387e90), 00283ab0 (002cfce0), 00310b30 (0030d1f0).
     - A `b end; nop` that jumps to the next instruction = an inline helper with two returns: `Ent* r = a->m20; if (r == 0) { r = load(); a->m20 = r; return r; } return r;`.
362. What is left (12-24): 206 open. 133 are hand-written assembly or fragments that never were C (SDK copy tables, system stubs; `me_nodraft.py` checks it from the bytes). 73 are C, all with drafts. (Outcome the same day: every C function is exact or proven equal, note 383; 41 are proven, 132 are no C.)

363. Batch 48 (7 of 22 exact) and the sibling search (203cf240, 002f5570 exact). New levers:
     - 002f5570 (was 46 lines): convert dx/dy in place as the siblings do, swap the loop's two pointer declarations (0 structural differences), then `python build/_hand/me_declimb.py FILE OUT SECONDS SEED` climbs over the declaration order between `/*D*/` and `/*E*/` (74 -> 13 in a minute); the last lines were the set-up expression without its own `cx`/`cy`.
     - 203cf240: the sibling's `int x = a0->m30; int y = a0->m34;` with propagation off, and the percentage computed from a `float d = 100 - n`.
     - Order of int and float arguments in a prototype: they use separate registers, so a wrong order shows only as a scheduling difference (20392910). Compare with a matched caller.
     - Independent neighbouring statements: permute them together (203c3830, 002ccfe0).
     - List walk with `beqz out; nop; b loop`: `for (;;) { n = p->a; if (n == 0) break; p = n; }` (203a1340).
     - `volatile __int128 p; p = At(a0)->a.q = a1->q;` keeps the copy on the stack (002312f0).
     - Template search with choices and permutations: build/_hand/u48_t.py, `search(name, template)`.
     - Tried without gain, never exact, all proven equal later (equivalent/): 001cd2d0, 002a17a0, 001f5930, 002196f0, 002cbb80, 00310b30. 0013d1c0 was at 5 here and is exact since: all arguments of the call as locals in the order id, o, sz, h, q (q loaded last), and `q + n`.

364. 00385880 is 1 off (was 2; never exact, proven equal in note 379, meaning of the code in note 376): only the operand order of the last `or`.
     - A one-bit field is always accessed by byte, for every storage type tried (int, long, unsigned long, long long, bool, short, enum, packed, volatile). `lw; and -2; or; sw` is an explicit mask on a word.
     - The registers come right with `static inline void I(unsigned* w, int b, unsigned M = 1) { unsigned t = *w; *w = (t & ~M) | b; }`, called as `I(&a0->m34, z & 1)` with propagation off. About 3,900 variants of types, casts, parameter orders and temporaries did not turn the `or`.
     - `python build/_hand/me_hoist.py IN OUT` moves the local declarations to the top between `/*D*/` and `/*E*/` for me_declimb.py. Climbing (300-530 orders each) gave no gain on 001c7400, 002f09e0, 0021c200, 001e9e10, 001e6cf0 and 001b04b0: their register differences do not come from the declaration order.

365. Sibling follow-ups without a match (00283ab0 is exact since, note 371; 001c7400 and 0021c200 are proven equal, note 379):
     - 00283ab0 (20 lines, one block at instruction 490-524): the other blocks come in two schedules, with and without a call in the constructor. The wrong block has a call but gets the no-call order. Passing the memset argument from the untouched `r` (`(char*)r + 0x20`) flips it to retail's order, but then the address is taken from v0 instead of s1 (18 lines). About 1,460 role splits of r / t / copies tried (me_175a-d.py), none has both. Hand-written allocation was the wrong reading: `new (0) N` of real classes with exceptions on gives all blocks.
     - 001c7400 (21 lines, registers only, from instruction 516): in the last strip loop retail colours the block's constants first (v1) and the counter after them (a2); ours the other way round. All 15 ways of sharing the four loop counters (560 variants) and 408 forms of the loop head, the step floats and `u` keep the same 21 lines (me_176a.py, me_176b.py).
     - 0021c200 (7 lines): the two leads only share the set-up, which already matches.

366. 0013a5f0, 0013a690, 0013a550 exact (from size-mode near misses): `static inline int Fix(N* n, int i) { if (i == -1) return (short)n->v1(); return i; }` and `i = Fix(n, i);` instead of `if (i == -1) i = (short)n->v1();`.
     - Same instructions, but the inlined result changes the order in which later temporaries are created: the `m14[i]` address is computed first and `li 1` reuses its register.
     - If only `optimize_for_size` gives the right order while an alignment nop is missing, the function is in normal mode and a helper with two returns is missing. None of the 61 opt_ switches, levels or scheduler pragmas imitates it.
     - `optimize_for_size` counts as it stands at the end of the function body.

367. 001d97f0 exact: `f_001e8d30` takes the float first, `(float, V*)`; with `(V*, float)` only `mov.s f12` / `addiu a0` were swapped (same lever as in note 363). `python build/_hand/me_178c.py 0|1` tries every float position in the prototypes of all open drafts (50 variants, 20 s); no other draft gained. (The script is not in the repository; try every float position in the prototypes of your own drafts.)
     - 001cd4f0 exact (agent, no assembly).
     - 00281810 is 1 off (was 2; exact since as nested virtual classes with exceptions on, notes 371 and 372). The slot address order `addu v1,v1,s4` came in this draft from `int i = Ind(x) * 4; p = (void**)(i + (int)t + 0x20);`; the exact source writes plain `t->e[i]` each time. Left: `sb zero,0x231(s2)` where ours writes 0x39(s4). The inner object pointer (m + 0x1f8) lives across the call in s4 although nothing uses it afterwards; 1,080 store forms did not give that.

368. ANSWERED IN NOTE 371 (C++ exceptions: the unwinder needs the pointer) for four of five near misses: retail keeps a value alive after its last visible use. The fifth, 001b04b0, is only proven equal.
     - 003f9d90, 003f6290, 003a4180: a copy of `this` made in the delay slot of the base constructor call (`jal 0x31df10; move s0,s3`) and never read. In 003f6290 only the class whose constructor holds a loop has it, its two loop-free siblings do not. 15 matched source files contain both that constructor call and the 16-byte clear helper; the three read (0039feb0, 003a1c30, 003f93d0) have no such copy.
     - 00281810: `addiu s4,s2,0x1f8; move a0,s4` before a call, s4 never read afterwards.
     - 001b04b0: `lw t0; subu a1,t0,a3` although a1 is free (the loaded value or `first` interferes with something unseen).
     - Tried with exceptions off, so without producing such a copy: inline constructor chains 1 to 5 deep with and without returned pointers (1,080), real C++ constructors with operator new, base classes and member constructors (1,000 of 2,592), 34 uses that the optimiser deletes (empty if, dead compare, `if (0)`, unused local, zero-trip loops, ...) in 3 places with 5 switches (1,530), 1,106 forms of the subtraction in 001b04b0. Tools: me_179a.py (search for dead copies in matched code: only 0030c220, where the copy is read on one path), me_179b.py, me_179c.py, me_180a.py, me_181a.py.
     - 001eaa30 exact (agent, no assembly).

369. 203d5a80 and 002c7550 exact through a COMPILER difference, not a source form. Retail never contains `addi`: a `switch (x)` with cases from K up gives `addiu` there and `addi` in our build. One-byte patch in the jump-table lowering (0x4cfd7a, pseudo `sub` -> `subu`), new default `3.0b38-switch` (tools/py/patch_mwcc.py). Supersedes note 123: `switch (x)` with the real case values is fine again, `switch (x - K)` only when retail reuses the difference.
     - Method, for the next suspected compiler difference: count the odd instruction over the whole game (me_183a.py); if retail never has it, patch every place that emits it one at a time and compile a tiny test (me_183g.py, 855 sites in 19 s).
     - The dead copies of note 368 are the same in 2.4.1, 3.0b38 and 3.0b38-noself: they come from exceptions, not from the compiler build (note 371).
     - Agent batch 49: 6 of 22 exact. Better drafts: u49_0029ac90_best (14) and u49_0040c0d0_best (41, registers only), both exact since with exceptions on (note 371); u49_203da070_best (24), proven equal later. Two-stage search: `escore` in u49_df.py compares value trees without registers, `clb` in u49_cl.py climbs choices and permutations. (build/ is not in the repository.)

370. DEAD LOADS come from tests that vanish late (001c4610, 001c41d0, never exact, both proven equal in note 380; head now reproduced up to two `nop`s, draft me_184l1.cpp 20 lines, 15 structural, was 33/28; scripts me_184b-m.py).
     - `if (x) q = 1;` with q never read: the branch goes after the last dead-code pass, so the load of x stays, with the `nop` of its delay slot. `if (x) { }`, `x ? 0 : 0`, `(void)x` and plain inline getters leave nothing.
     - What the test leaves: against 0 or a register only the load and a `nop`; `== K` the load and the constant; `<`/`>`/`&` also the `slti`/`andi`.
     - An inline check with early returns whose result is ignored (`if (w <= 0) return 0; if (h <= 0) return 0; return 1;`) keeps the first load only.
     - A pointer `t = &g->m3c60` is folded into its base (`0x3c6c(g)`) only inside the block that sets it; a use through the pointer (`0xe(t)`) marks a block boundary. Read retail's boundaries from that.
     - With volatile fields a discarded read after a boundary survives without `nop`. Not found: a boundary without a branch between the two reads.
     - Survey (me_184c.py, straight-line): 783 loads overwritten before use in 547 functions, many matched as plain C. The script does not follow branches, so some are false.
     - Census of the open drafts (me_184a.py): no instruction is systematically over- or under-used, so no second difference like note 369 shows up that way.

371. RETAIL WAS COMPILED WITH C++ EXCEPTIONS ON (Fable found it; answers note 368). Exact with it: 003f9d90, 003f6290, 003a4180, 0040c0d0 (41 lines off before), 0029ac90 (14), 002bbd20 (2).
     - A pointer copy that is never read (`move s0,s3` in the delay slot of a base constructor) is what the unwinder needs to destroy the finished base or member if a later call throws.
     - The ELF has an exception index at 0x16a700 (6,734 functions). `python tools/py/extab.py ADDR` prints a table. A destroy action is `a6 RR 00 <destructor address>` for a pointer in register RR/2; `26`/`27` with an offset (twice the byte offset) is a subobject. It names the class layout and every destructor.
     - `#pragma exceptions on` alone changes nothing (51 drafts tested). It needs real classes: base and members with DECLARED destructors (`//@ __dt__4RootFv = f_0031ddf0`), constructors mapped or inline, `new (0) C(args)` with a global `void* operator new(unsigned, int);` (`//@ __nw__FUii = f_00124f10`), and usually `#pragma always_inline on`.
     - A vtable stored before the members are constructed is a real virtual class: `virtual void v0();` as last member, `//@ __vt__2B0 at 00155c70`.
     - A member array with a constructor (`El a[8]`) gives the call to 0x141c30 (`//@ __construct_array = f_00141c30`); an array of a class with an empty inline constructor before it keeps the next member's address in a register.
     - Try this first for any constructor or `new` whose table has destroy actions. Open when this was written: 00281810, 00283ab0 (both exact since by exactly this), 002ed000 (exact since; its last lines came from a helper with two returns, note 374), 002a35d0 and 003083f0 (exceptions on as well, proven equal).

372. After note 371 (12-24): one exact, the rest tried without gain:
     - 00281810 exact as nested virtual classes; its last register swap went when the slot was written `t->e[i]` each time instead of through a named pointer.
     - 001c4610 head: a size object (`int`, `short`, `float`) returned by value or by reference from an inline function, 936 variants with volatile and pragma settings (me_192a.py). None gives the four `lh` in retail's form.
     - 002d8450 `dsrl32`: pointer, enum, reference and union types for the value and for the field, 960 variants (me_192b.py), 5 lines at best against 1 for the draft. Solved in note 376 (a mask of all ones). 0022d770 has the same pair from a pointer widened to 64 bits, but stored with `sd`.

373. 0012e270 exact (open since note 351, about 7,000 variants before). The kept `addiu a1,a0,0x4ec; lhu a1,(a1)`:
     - The entry's fields are `volatile` IN THE STRUCT (`volatile unsigned short id; volatile unsigned char kind;`), and the id is read twice through a pointer to its sub-struct (`Id* e = &a0->s[i].m8; if (e->id) f(.., e->id, ..)`). The first read folds into the base, the second is in the next block and goes through the pointer (note 370).
     - Volatile on one field but not on its neighbour in the same call gives a wrong argument order: volatile reads keep their order among each other only. Mark all fields of such an entry.
     - The element is written `&a0->s[i].m8`, not from the raw base integer; that decides which register is the base.
     - Found by surveying the instruction pair over the whole game (4 places, one of them matched: 203fcd60).
     - `me_ad.py` hides branch targets: 0/0 there is not yet exact, always finish with match.py.

374. 002ed000 exact (agent batch 50): the id comes from an inline helper with two returns, kept in a local before the call (note 366 again). 001c4610/001c41d0 (proven equal in note 380; 18 lines, head still two `nop`s; me_194a-c.py, 470 more forms with volatile fields):
     - Conditional-move forms, comparisons and conditions the compiler can fold (`short >= 32768`, `* 0`, `& 0`, `/ 1`) all leave a `nop` or their own instruction.
     - Only a test between two loaded values leaves nothing but the loads (`if (t->mc != t->mc) q = 1;`), because the second load sits in the delay slot. Retail has both loads in v1, so they are not compared with each other. A form where the dead load itself fills the slot of an unrelated test has not been found.
     - Survey (me_194a.py): a read through the base followed by one through the new pointer without a branch between occurs in 17 functions; the matched ones are pointer steps or branches, no direct model.

375. 002196f0 (never exact, proven equal in note 379): structure solved (6 -> 0 structural lines, 25 lines of register names; equivalent/f_002196f0.cpp; climbers me_195b.py, me_195c.py). One variable `c` holds the colour everywhere (`c = col[k]; c = Un(c); Qi(c);`), the row address is `(H**)(a2 * 4 + (int)a1 + 0x18)`, and `opt_lifetimes off`. Left: retail gives `col` v1 BEFORE the temporaries (a0); here temporaries come first. Declaration orders and writing `a1->m10`, `h->n`, `h->ix` out in full do not change that. Not tried: a CodeWarrior `asm { }` block instead of the `__asm__` statements.

376. General bit setter `SetF(v, m) { w = (w & ~m) | (v & m); }` (agent batch 50; 002d8310, 002d8450 exact). Called with a constant mask it leaves traces: m = 0xffffffff gives a `dsll32/dsrl32` pair (this replaces notes 358 and 372 on 002d8450), v = 0 with m = 1 gives `andi rX,zero,1`.
     - 00385880 (never exact, proven equal in note 379) is that second case, on a full word at 0x34. With the setter all instructions are right and only two registers trade places (-2 in a2 instead of a1), or one operand order is off as in note 364. About 1,700 forms (order of parameters, named values, nested inline constructors, four pragmas; me_196b/d/e/f.py) did not turn it. Nested constructors as inline functions move other registers as well; the flat body is closer. The matched functions with the same `andi` use byte-sized bit fields and are no model for a word.
     - 001b04b0: `volatile` on the five counters (288 forms) changes nothing.

377. 203f95e0 exact (agent batch 50): plain inline getters decide the saved registers (`a1->At(i)` instead of `&a1->e[i]`: 30 -> 7; `a0->Gt()` instead of `a0->mc4`: 7 -> 0); 720 declaration orders did nothing. Try getters before orders.
378. 001e9e10 and 001e6cf0 (never exact, proven equal in note 379; 10 and 15 lines, registers only). Models for the `!(!Odd(n))` flags are 001e8c00, 001e8d30, 001e8e60 (survey me_197b.py: only six functions have the pattern).
     - `opt_propagation off` is NOT needed: the constants 0xbf800000/0x3f800000 stay in registers by themselves when used as `int` locals. Peephole off is.
     - In the model the order of the flag declarations decides which flag gets the new register (me_197h.py). Here all 120 orders of the two constants and three flags, times five places for the two pointers, give eight results only, best 10. Constructors, getters, selection helpers and moving the vector instruction (560, 360 and 690 forms) are worse.

379. Register-only drafts are proven equivalent with `tools/py/equiv.py` and kept in `equivalent/` (not counted as exact): 001b04b0, 001c7400, 001e6cf0, 001e9e10, 002196f0, 0021c200, 0021d590, 00385880, 20381680.
     - Same length, same instructions, and at every source operand the two registers hold the same value; registers that differ at a call are checked against what the called function reads. 300 planted wrong registers: 296 reported, the other four really harmless (a dead write or an equal value).
     - Getters for the last key do not help 0021c200 (490 forms, best 9).
     - For other drafts first get the instructions right, then run equiv.py; register order no longer has to be solved before the recompilation.

380. `tools/py/symequiv.py` proves drafts whose instructions are ordered or laid out differently (symbolic run from branch to branch, jump tables included). 26 drafts are proven and in `equivalent/`.
     - Planted wrong bits: all behaviour changes reported except wrong arguments to functions that make a system call; that hole (livein in equiv.py ignored `syscall`) is closed. What still passes are bits the instruction ignores.
     - equiv.py used to look only at the first function of a file, so its earlier result for 003083f0 (not in the list of note 379) was no proof; symequiv.py now proves all three functions there.
     - It found two real errors in "close" drafts: 002b8d30 passed the whole byte instead of its low four bits (a register trick, `pg = bb`), and 001cd2d0 divided before multiplying. Check a draft's behaviour before polishing its registers.

381. 00207420 and 001b2240 proven (28 in `equivalent/`, 13 C functions left). `SHOW=1 python tools/py/symequiv.py FILE` prints the differing memory writes of both versions. Two more real errors found in drafts:
     - 00207420 wrote the last packet entry twice and stepped the pointer once too often (another register trick).
     - 001b2240 kept `x | y << 16` in a 32-bit variable; retail combines it in 64 bits.
     - The checker places anonymous constant tables by content, at an address the retail code itself uses.

382. 002d79fc (true start 002d79f0, so the file is equivalent/f_002d79f0.cpp), 001b8d70, 001ef7c0, 001f0e30, 002fd370 and 001ec3e0 proven (34 in `equivalent/`, 7 C functions left). symequiv.py learned:
     - a register that is a formula of another one (a multiple, an address, a loaded value nothing has overwritten) keeps that relation over branches;
     - a short branch over plain register instructions is the same as a conditional move; comparisons of constants are decided;
     - registers saved in the prologue are followed by name, so the stack frames may differ in size (001ec3e0: retail saves s0 without using it).
     - 72 planted wrong bits in the six new files: every behaviour change reported; the 7 that passed are in fields the instruction ignores. All earlier proofs rerun and still hold.
     - Another real error in a draft: in 002fd370 the last block runs always, not only in the `else` case.

383. The last seven proven: 002cbb80, 002a35d0, 00294500, 001c0170, 001e2780, 001e0210, 001f9220 (41 in `equivalent/`)
     Checker fault fixed: `sltu(0,x) == 0` was taken with the wrong sense, so an inverted test could pass when only one
     side used sltu. All 41 rerun on the fixed tool; 001c0170's old draft had a really inverted comparison (`<` for `>`).
  - Name the soft-double helpers with `//@ fptodp = f_0010e5c8` and so on, or the calls compare as different.
  - The checker loses the relation of a value read twice across a branch: read it once into a local (002cbb80).
  - All stack stores are compared, so spill slots must agree. A `volatile` byte parameter gives the byte spill at its own slot (002a35d0).
  - Packet writers: `V* p; p->u = a; p->xy = b; p = p + 1;` lets the unroller step p itself, unlike `*p++` on u64*.
  - A single extra 8-byte word shifts the pairs: ONE(x), then W(0x47, ..) W(0, ..), then one lone nibble word (001e0210).
  - Loop sums that must not become separate running sums: a `long` counter, or `o = o * 2 + S * 8 - o` (001e2780).
  - Operand order of `|` moves loads: `(tb[0] >> 11 | 0x40000) | psm << 24` loads psm after the packet store, the other order before it.
  - 001e0210: sharing size/lod between all three loops gave retail's spill slots; separate variables did not. `opt_lifetimes off` puts p in s4 as in retail but moves the lod slot, so it is not used.
  - Which corner constants get registers in an unrolled loop depended on the q loops elsewhere: `cx + (j * d + d)` with d = w * 16 gave retail's choice.

## Constraints

- Compile only through `match.py` or `tools/py/score.py` with their defaults. Never run a compiler
  executable directly; do not set `MATCH_MWCC` or `MATCH_FLAGS`.
- Scratch files go in `build/_hand/` with names starting `f<addr>_`; touch nothing else under
  `build/` (a pipeline run may be using it). Do not run `pipeline.py`, `permute.py`,
  `randperm.py`, `autogen.py` or `progress.py`.
- Install nothing, do not commit or push, start no GUI programs, start no other agents.
- A compile that runs longer than about two minutes is a compiler hang: drop that variant.
- Stop after about 50 compiles, or 12 attempts in a row without progress. If the first full
  version differs wholesale in registers with no clear cause, try a handful of declaration
  orders, then report and stop.

## Report

1. Result: exact, or the `score.py` differing count of the best version.
2. The file left in place: `src/<module>/` only if exact (verified with `match.py`), otherwise
   `build/_hand/f_<addr>_best.c(pp)`; other scratch files removed.
3. What the function does, in two or three sentences.
4. The differences that remain and what was tried against each.
5. Compiler behaviour learned that this file and the README lack.
6. Compile iterations used.
