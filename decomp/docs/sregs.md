# s-register numbering: findings (Fable, 2026-12-18)

## Allocator as read from the compiler (3.0b38-fold, image base 0x400000)
- colorgraph 0x4c45b0: per register class: build graph (0x4bc260), simplify (0x4c3f30), select (0x4c42a0),
  spill (0x516d60) + retry or rewrite (0x4c4420).
- build 0x4bc260: liveness 0x4bb530, interference 0x4bb900, coalesce 0x4bbcb0, repeated until no copy is coalesced.
  Coalesce walks blocks/instructions in order; a move whose two registers do not interfere is removed and the
  HIGHER number is renamed to the LOWER. Never coalesces with $zero (0x4c8e80) or when the higher one is in the
  "call operand" set 0x588ba4 (filled at 0x4bbb5c).
- simplify 0x4c3f30: K = number of allocatable registers of the class (0x4ae810). Repeated ascending passes over
  virtual registers: degree < K -> push (neighbours' degrees drop at once). When only degree >= K nodes remain:
  spill costs (0x516530), push the node with the lowest cost/degree, resume ascending passes.
- select 0x4c42a0: pops in reverse push order; takes the lowest-NUMBERED real register in
  {volatile} + {callee-saved already handed out} not used by a coloured neighbour; if none, the next callee-saved
  from the list s0..s7,fp (0x4c8a3c) / f20.. (0x4ae890).
- The backend listing (`#pragma debug_listing`, flag 0x5b5185) is compiled out: 0x4bb130 is a bare `ret`.

## Cases
- 003947f0: EXACT in 2 compiles. Order needed: declared sum, w2, h, then cast copy of a0 LAST (fix 87).
  The remaining diff was not registers: `y = (float)(w2 - sum) / 2.0f; y += (float)(short)h;` with `int h`.
- 00239400, 002394c0: EXACT (13 compiles for both). Volatile registers follow the same rule as s-registers:
  colouring runs from the highest virtual number down and each value takes the lowest-numbered free register.
  Retail order (low->high register) e, n, off, i means numbers i < off < n < e, so `e` is NOT a declared
  local: it is an IRO common-subexpression temp. Temp creation order inside the optimiser (dump: @NN names):
  strength-reduction temps < hoisted invariants < CSE temps (inner subexpression first). Fix: delete the local,
  write `a0->m18[i].mc` out at each use. Second trap: CSE also shared `a0->m18` with the return statement
  (one more temp, shifting n/off/i up one register); retail reloads it. CSE only merges loads of the SAME
  scalar type: reading the member through an `unsigned` union view in the loop and as the pointer at the
  return keeps them apart (const-qualified or other-struct pointer views are still merged; volatile blocks it
  but changes `addu` operand order).

## Vreg numbering (read from the compiler)
- allocate_locals 0x4356c0 -> 0x4352e0: arguments list (0x5b460c) first via 0x434a10, then the locals list
  (0x5b42f8) strictly in list order; each used, register-able local takes used_virtual_registers[class]++
  (0x435140). Locals are appended at the tail (0x476580), so list order = creation order: declared locals
  (any scope, in source order), inline-expansion locals/parameters, then IRO temps in creation order.
  An inline function's parameter is numbered BEFORE IRO temps (tested), same as a declared local.
- 002afd20: EXACT (17 compiles). Three separate lessons:
  1. Loop bound in a LOWER s-register than the strength-reduced pointer (retail m:s1, ptr:s2, base:s3, j:s4):
     the bound is an `unsigned char` (or any narrower/other-signed) local compared against an int counter.
     The implicit conversion in `j < m` is loop-invariant, IRO hoists it into a temp created AFTER the
     strength-reduction temp, the declared local disappears. An `int` bound stays a declared local (number
     below every IRO temp -> higher register). Tested: uchar, `(int)m` on unsigned, `m & 0xff` all give it.
  2. Loop counter in a lower register than the loop's pointer (retail k:s0, ptr:s1): the natural
     `for (k..) f(&a0->e[k])` makes the pointer an IRO temp (higher number, coloured first -> s0).
     Declare the pointer yourself BEFORE the counter: `El* el; int k; for (k = 1, el = &a0->e[1]; ...; k++, el++)`.
  3. Not registers: `mtc1 $zero,$f15` scheduled before `mtc1 $v0,$f14` = the zero was already materialised
     for float stores (`el->m14 = 0.0f`, emitted as `sw $zero`); int members gave the other order.
  Also: inline-function return values replace the local they are assigned to (`p = Get(..)`: p vanishes, the
  inline's return temp is the register; numbered after all declared locals, before IRO temps).

## THE MISSING PIECE: deferral levels (proved by controlled test build/_hand/fq_t4.c, since deleted)
simplify (0x4c3f30) runs repeated ascending passes; a node is pushed only when its CURRENT degree < K.
K (GPR) = 25: 32 minus $zero,$at,$k0,$k1,$gp,$sp,$ra (0x4c86d4). Degree = distinct neighbours, real registers
included (edge insert 0x4bb2d0). A value live across a call has the 16 caller-saved registers as neighbours, so
it is skipped ("deferred") when it still has >= 9 unpushed virtual neighbours. When a low-numbered variable is
visited, every expression temp that overlaps its live range is still unpushed (codegen temps are numbered
last), so EVERY TEMP COUNTS: `a0->m[0] = a0->m[1] + 1;` is two temps. Test: `x = g(a0); y = g(a0); N such
statements; return g2(a0, x, y)`: N <= 3 -> a0 in s1 (coloured last), N >= 4 -> a0 in s0.
Colouring order is therefore: LAST pass first; within a pass, highest virtual number first; each value takes
the lowest free register. Declaration order only orders values inside one pass. A value "stuck" in the
wrong s-register no matter how declarations are permuted is on a different pass than its rival.
- pass 1 pushes: all short temps, and variables whose live range overlaps few temps (< 9 incl. other variables).
- pass 2 pushes deferred variables whose unpushed neighbours (now only other deferred variables) are < 9.
- pass 3...: a variable that overlaps >= 9 OTHER DEFERRED variables (typically `this`/a0 in a big function).
FPR: K = 32, 20 caller-saved, so a float needs >= 12 unpushed neighbours to be deferred (rare: floats are
almost always ordered by number alone).
Why fix 87 (cast copy) works: the parameter's own vreg then dies at the copy, is coalesced into the real $a0,
and the copy is a new local with a late number. Without it the parameter has the lowest number of all.

## CORRECTION: deferral threshold is 8, not 9 (test: k ints live across one call)
A value live across a call has 17 real neighbours (16 caller-saved + one more, probably $ra), so it is
deferred when it has >= 8 unpushed virtual neighbours. Test fq_t6: 7 locals + a0 across a call -> plain
descending order (v7=s0 ... a0=s7); 8 locals -> nobody can be pushed, the spill-candidate path (0x4c4060)
pushes the highest-numbered equal-cost node first (v8 -> coloured last -> fp), the rest follow as usual.
NOTE the scheduler runs BEFORE register allocation: argument moves (`move a1,x`) are hoisted to just after
the previous call, so a variable whose last use is a call argument stops overlapping the code before that
call. Do not count neighbours from source order alone.

## SECOND BIG LEVER: IRO lifetime splitting (`#pragma opt_lifetimes`)  [proved: 00408fa0 exact]
With project defaults the optimiser splits a local that is assigned in several independent places:
the FIRST range keeps the variable (its declared number), every later range becomes a new temp `@NN`
numbered after all declared locals (seen in the IR dump of fq_t7: second `x = g(a0)` became `@33`).
Consequences with defaults:
 - a reused variable never behaves as one long-lived value; each range is short, is not deferred, and
   later ranges are coloured BEFORE all declared locals (lower register than declaration order suggests);
 - declaration order of a reused variable only affects its first range.
Not split: a range reached by a conditional assignment (`if (c) x = ...; use(x)`).
`#pragma opt_lifetimes off` (per file; project defaults otherwise) disables the split: a reused variable is
ONE node again. It then usually has >= 8 neighbours -> deferred -> coloured in the same late pass as the
parameter, and since its number is higher than the parameter's it takes the LOWER s-register.
Tell-tale in retail: the same role keeps one register through several blocks AND that register is lower
than a0's register; or a float keeps its callee-saved register after its last call (00381dc0: B stays in
f20 after `b = fmod(b,..)` although nothing after needs a saved register; default build puts it in f0).

- 00408fa0: EXACT. `#pragma opt_lifetimes off`; one function-scope `O3* P;` used as the object pointer by
  blocks 2-6 (deferred, number > a0 -> s0; a0 -> s1); list pointer `l` block-local in every block (short ->
  pass 1 -> s2); block 1 keeps its own `O1* p; VObjVAt<0xc>* l;` (p declared first: l coloured first -> s0,
  p -> s2). Ruled out before finding this (all gave a0=s0): cast copy of a0 at 3 positions, shared P and/or
  L with defaults (split, so no effect), real `new` with inline constructors and inline operator new.
- 00381dc0 float part reproduced in a mini test (fq_t8): defaults give A=f20, B=f21 and B's second range in
  f0 whatever the declaration order; with opt_lifetimes off and `float a; float b;` -> a=f21, b=f20, b keeps
  f20: the retail picture.

- 003fa1a0: EXACT with project defaults (4 compiles), by applying the model:
  retail x=s0, a1=s1, old id=s2, w=s3; loops i < mask < idx (Set), i < idx < r (Get).
  1. loop registers: inline locals declared in reverse of the wanted register order
     (`int idx; unsigned mask; unsigned i;` -> i lowest).
  2. A local that IRO replaces by a CSE temp loses its declared number: `unsigned char old` passed to
     inline params of type `unsigned` became temp @186 (numbered after every inline local, visited after
     the loop variables were pushed, so NOT deferred, coloured after w). Declared as `unsigned old` (same
     type as the inline parameter, plain copies) it stays the declared variable, is visited early with
     all loop variables still unpushed (>= 8 neighbours) -> deferred with x and w -> ordered by number.
  3. The four long values are then all in the last pass, coloured by descending declaration order:
     `W* w; unsigned old; unsigned id; X* x;` -> x s0, id s1, old s2, w s3.
  4. The parameter: `id = a1;` as first statement (cast copy, fix 87) puts the raw a1 at id's position;
     the later `id = (unsigned char)id;` is a second range (split temp, short) that simply reuses s1.
  Use the IR dump to see point 2: build/_mwv2 dump + opt_alwaysdumpopts, look for `@NN=` where your local
  should be assigned.

- 00381dc0: EXACT (f20/f21 case). Needs three per-file pragmas together:
  `#pragma opt_propagation off`, `#pragma opt_common_subs off`, `#pragma opt_lifetimes off`.
  With the first two only, everything matches except A in f20 / B in f21 (the reported swap) and B's
  second range leaving f20; adding opt_lifetimes off makes `a`, `b` single nodes ordered by declaration
  (`float a; float b;` -> b f20, a f21). Without opt_common_subs: 105 off. `#pragma optimization_level
  1/2/3` do not reproduce it (118/156/74 off), so it is these three switches, not a plain level.
  Signs that a function belongs to this build mode: a constant compared unfolded (`move v1,zero;
  li v0,-1; bne v1,v0`), float constants re-materialised before every use, every if/else join 8-aligned
  (inline `if (c) { T r = X; return r; } return 0;`), a value keeping its saved register after its
  last call.
  Other shapes found on the way (not register rules): bool-like flag in a0 with `andi v0,a0,0xff` =
  inline returning int from an `unsigned char r` declared BEFORE the compared `int c`; `slti at` =
  `!(c > 6)`; constant 2 shared by two compares = `(two = 2)` assigned inside the condition; float
  argument loaded before the byte argument = float read into a local first; `K < d` for c.olt/bc1f.

## Summary of rules (source shape -> register order)
1. Order of colouring = last simplify pass first; inside a pass, highest virtual number first; each value
   takes the lowest-numbered free register (volatile ones and already-used saved ones before a new one).
2. Virtual numbers: parameters, then declared locals in declaration order (all scopes), then locals of
   inline expansions in expansion order (params, then their locals), then optimiser temps in creation
   order (split ranges, CSE temps, hoisted invariants, strength-reduction pointers), then code-generator
   temps (constants, loads) in code order.
3. Pass: a value live across a call is deferred to a later pass when, at the moment it is visited in
   ascending order, >= 8 of its virtual neighbours are not yet pushed. In practice: a declared variable
   that overlaps >= 8 other values (variables + expression temps) is "late" (coloured first, low
   register); a short one, or an optimiser temp visited after its neighbours were pushed, is "early".
4. Things that silently move a variable to another number (check the IR dump for `@NN`):
   - reassigned variable: later ranges become temps (unless opt_lifetimes off, or the assignment is
     conditional);
   - a local whose every use needs a conversion (uchar local passed to unsigned inline parameter, uchar
     loop bound compared with int) becomes a CSE/hoisted temp;
   - pointer local assigned from an inline's return = the inline's return temp;
   - parameter: lowest number; `T* p = (T*)a0;` as cast copy gives it p's declaration position.
5. Float registers: same rules, K = 32, 20 volatile; deferral is rare, so order is by number only.
Total compiles: about 120.
