# Argument-load order / addu-vs-daddu copy: findings (Fable, 2026-12-18, in progress)
(written as the work goes)

## B. addu vs daddu "copy" (00402a80) -- SOLVED, EXACT (src/ovl_3f5800/f_00402a80.cpp)
- A register copy is always `daddu rd, rs, $zero`. Ours `addu s0, s6, $zero` was not a copy: it is the
  strength-reduction temp's initial value `a0 + 0` (IR dump: `@51 = EADD(a0, 0)`; i's start value 0 is
  propagated into `a0 + i*4`, constant folding gives `a0 + 0`). Removing `x + 0` is done by
  IRO_DoTransformations (0x51cf90, flag 0x5b5261 = opt_arithtransformation), which is off in this file
  because the same pass folds `c ? 0 : 1` into `sltu` (retail has the movn).
  With arith ON the copy is daddu but the movn is gone; no spelling of the ternary survived arith ON
  (tested: bool/uchar/long arms and targets, locals holding 0/1, inline Sel(), `i ? 1 : 0`).
- Fix: explicit walking pointer `S* p; p = a0; ... p->md0[0] ...; p = (S*)((char*)p + 4);` -> real copy.
  That alone left p/k swapped (s1/s0): the `?:` result is an IRO temp (@47, created in IRO after all
  declared and inline locals), numbered above any declared local, so it is coloured before p.
  `#pragma opt_propagation off` + `#pragma opt_lifetimes off` keep `k = @47` as a copy into the declared
  k (one node); the backend coalesces the temp into k (lower number wins) and `p`, declared AFTER k,
  is coloured first -> s0. All four pragmas (loop_invariants, arithtransformation, propagation,
  lifetimes off) are needed.
- General rule: `addu rX, rY, $zero` where retail has `move` (daddu) = an unfolded `x + 0` under
  opt_arithtransformation off (strength-reduced `base[i]` with i starting at 0). Write the pointer.
- Why this function resisted declaration order: nobody could be pushed in the first simplify pass, the
  spill-candidate path pushed `h` first (-> s7), then everything else ascending.

## Backend ConditionalMoveOptimization (0x4c48b0, called at 0x437144 when flags 0x5b523e and 0x5b518e)
Runs after register allocation, before the second scheduling. Fires only on a DIAMOND: block ends in
beq/bne-vs-$zero (opcodes 0x18/0x28 with operand 2 == r0), 0x1a/0x2a, or bc1 (0xc/0xe); both successors
have exactly ONE predecessor and the same single successor; one arm is "simple" (0x4c4770: one
instruction, or one + jump, the instruction flagged 0x10 = move/li, destination != condition register)
and the OTHER ARM STARTS WITH A JUMP (0x4c4820: jump-only block). A triangle (`if (c) x = y;`) never
qualifies (join block has two predecessors). 0x4c4a70 builds the conditional move: register source ->
movz/movn (0x10f/0x110), immediate source -> pseudo 0x117..0x11a (li into a scratch + movn).
So a movn/movz appears when one arm's move was coalesced away by the allocator (`c ? x : y` with the
result in x's register): this is how `?:` becomes movn; ECOND codegen emits a branch diamond.

## A. Order of independent argument loads before a call -- mechanism (read from the scheduler + logged)
Tool: build/_mwv2/fb5sched (deleted at the end; recipe below) = 3.0b38-fold + IR dump patch + a hook on the
`call pick` at 0x4c3e68 that prints every picked node (cycle, opcode, earliest/slack, critical path,
operands) into the dump log. Hook code lives in the .data slack at 0x573e60, format string at 0x573e30,
printf = 0x51a0a0 (vfprintf to the IRO dump file [0x5a16e0]).

Scheduler facts (0x4c3da0, both passes: before RA on virtual registers, after RA on real ones):
- Issue width 2 per cycle (machine table 0x566368/0x566348 word 0). A block-start label is a pseudo
  instruction (opcode 0x460) and TAKES ONE SLOT of cycle 0. Only one load per cycle (pipe model in
  0x4c29d0/0x4c2650), so a run of argument loads is interleaved with moves/li one pair per cycle.
- Node fields: +0x10 latency, +0x14 earliest cycle, +0x16 slack = (max critical path) - (own critical
  path), +0x18 critical path, +0x1a unscheduled predecessors. Latency: load 6 (cp 7 when it feeds only
  the jal), ALU/move 1. Before RA `lw aN, sym` is ONE pseudo (0x412); after RA it is `lui at` (0x90) +
  `lw` (0x9d) and the lw is ready one cycle after the lui.
- pick 0x4c3bf0: list is in ORIGINAL order (pass 2: pass-1 order). First ready node wins unless a later
  ready one is strictly better on: (1) "urgent" = slack <= current cycle, (2) more successors that would
  become ready, (3) LONGER CRITICAL PATH. Ties keep list order.
So among argument loads with equal critical path the order is the code generator's (argument order,
a0 first). A load jumps the queue only when its critical path is longer.

### RULE A1 (solved 002d0e30): implicit type conversion on the argument
`lw a1, 0x4c(sp)` scheduled before `lw a0, global`: the argument variable and the callee's parameter
differ in type (int -> unsigned, pointer -> int ...). The conversion is a no-op but the code generator
loads into a temp and copies (`lw v; move a1, v`; coalesced away later), so in pass 1 that load has
critical path 8 instead of 7 and is picked first. Any of: `unsigned s4c;` with an int parameter,
parameter `unsigned` with an int variable, `void* s4c` passed as `(int)s4c`. (int -> void* did NOT.)
  More A1 hits: 003a6ab0 EXACT (prototype `int f_0031fd10(int, int, int, unsigned)`; or `(unsigned)`
  cast on the 4th argument), 00401bf0 EXACT (`(unsigned)a2->m18` written in the argument; this one is
  under opt_propagation off where a typed prototype or an `unsigned x` local did NOT do it -- the cast
  must be in the argument expression). Files: src/ovl_1a2380/f_002d0e30.cpp, src/ovl_381180/f_003a6ab0.cpp,
  src/ovl_3f5800/f_00401bf0.cpp.
  Reading retail: the argument whose load comes FIRST (or stays before the jal while another goes to
  the delay slot) is the one with the conversion.
  More A1 hits: 00304500 EXACT (src/ovl_1a2380/f_00304500.c: prototype parameters 2 and 7 unsigned ->
  retail's a1, t2, a2, a0 order), 203fb000 EXACT (src/ovl_3f5800_b/f_203fb000.cpp: `f_00320830(A*,
  unsigned)`; the conversion copy of a5 is then made inside the if-block: `move s0,t1` after the beqz,
  `addiu s2,-1` in its delay slot, `move a1,s0` in the jal delay slot. Also exact with `unsigned a5`
  parameter or a block-local `unsigned i5 = (unsigned)a5`).
  002d4770: argument order fixed (4 -> 2 off) with the 6th parameter of f_00271610 `int` (the local is
  `unsigned sub[1]`): `void f_00271610(G*, int, float, unsigned, float, int, float*, int, int)`.
  Solved since (exact): `li t0,1; beq a1,t0` (ours v0) meant a missing argument: the constant 1 is the fifth integer argument of the call in `case 1` (hand-match.md note 268).

### RULE A2 (solved 001d29c0, EXACT: src/ovl_1a2380/f_001d29c0.c): who is created first decides registers,
### and registers decide the order after RA
Retail `lq v1,(a3); lw a1,4(a0) [base]; lh a3,0x48(a0) [index]` vs ours index-first with other registers.
Virtual registers are coloured highest number first, each taking the lowest free register, so the
register pattern tells the CREATION order of the temps: retail base=a1, tmp=a2, index=a3, value=v1 means
index < tmp < base < value, i.e. the element address `&a0->m4[a0->m48]` was computed BEFORE the
right-hand side `*a3` was loaded. The optimiser had substituted `e = &...` into its single use (IR
dump: no assignment left), so the address was built at the store, after the value. Keep `e` a real
variable by using it twice: `e = &a0->m4[a0->m48]; e->c = *a3; s0[0] = e->c;` (the chained
`s0[0] = e->c = *a3` uses e once). The second pass then orders lq / lw / lh by the register
anti-dependences (`lh a3` must follow `lq v1,(a3)`).
Note the one-load-per-cycle picture is not exact: the pipe model (0x4c29d0 can-issue) sometimes issues a
single instruction in a cycle; trust the log, not the model.

### Rule for reading argument blocks (pass-1 log of ours vs retail)
- loads with a conversion copy: cp 8, first, in argument order; plain loads: cp 7, argument order;
  `lw aN, global` is `lui at` + `lw` after RA and usually ends up last of its group.
- one extra slot at the block start (label pseudo 0x460) shifts every pair by one.

## Backend pass dumper (new tool; rebuild from the script below, it was scratch and is deleted; the script needs `build/_mwv2/mk.py` and `sc.py`, and `build/` is not in the repository)
The compiler has a stripped per-pass dump: every backend pass in the driver (0x436c00..0x437300) is
followed by `if (flag 0x5b5185) dump(fn, "After <pass>")`, where dump = 0x4bb130 is an empty `ret` in
this build. Making the 20 tests unconditional and pointing 0x4bb130 at a small stub that walks the
block list (head 0x5b412c; block: +0 next, +0xc pred edges, +0x10 succ edges, +0x14 first instr,
+0x18 last instr, +0x1c index, +0x2c instr count, +0x2e flags; instr: +0 next, +0xc flags, +0x28
opcode, operands at +0x3c/+0x52/+0x68 with the register at +4) prints every pass. Output goes to the
`#pragma opt_alwaysdumpopts on` log next to the source, lines `P <pass>`, `B ptr count index flags
succIdx succNext predIdx predNext`, `I opcode reg1 reg2 reg3 flags`.
Pass order at our flags: code selection, coalesceregisters, pipeline1, first time CSE, peephole,
Macro Expansion B, coalesce registers, schedule before, register (allocation), Peephole (after),
macro expansion, conditional move optimization (0x4c48b0), dividefix, binary1, block optimization
(0x4c6810), schedule after, NOP (delay slots).
Useful opcodes: 0x460 label pseudo (every block that starts at an IR label has one, counted as an
instruction; compiler-internal labels such as the arms of ?: have none), 0x39/0x361/0x362
unconditional jumps, 0x18/0x28 beq/bne, 0x1a/0x2a beqz/bnez forms, 0xab move, 0x3 addiu/li, 0xd3 slt,
0x10f movn, 0x110 movz, 0xba nop. Instr flags: 1 = branch/jump, 0x10 = register move,
0x10000000 = conditional branch.

mkpc.py (run from the repo root; makes build/_mwv2/fb5pc):
```python
import re,struct,subprocess,sys
F1=0x573e30; F2=0x573e38; F3=0x573e58; C=0x573e70; PRINTF=0x51a0a0; SITE=0x4bb130
f1=b'P %s\n\0'; f2=b'B %x %d %d %x %d %x %d %x\n\0'; f3=b'I %x %x %x %x %x\n\0'
assert len(f1)<=8 and len(f2)<=0x20 and len(f3)<=0x18
code=bytearray()
def emit(b): code.extend(bytes.fromhex(b))
def call(t): code.extend(b'\xe8'+struct.pack('<i', t-(C+len(code)+5)))
def push(v): code.extend(b'\x68'+struct.pack('<I',v))
emit('5356'); emit('ff742410'); push(F1); call(PRINTF); emit('83c408'); emit('8b1d2c415b00')
Lb=len(code); emit('85db'); jzb=len(code); emit('7400')
emit('8b430c85c0740b'); emit('ff7008'); emit('8b400c'); emit('ff701c'); emit('eb04'); emit('6aff6aff');emit('8b431085c0740b'); emit('ff7004'); emit('8b4010'); emit('ff701c'); emit('eb04'); emit('6aff6aff');emit('0fb7432e50'); emit('ff731c'); emit('0fb7432c'); emit('50'); emit('53'); push(F2); call(PRINTF); emit('83c424'); emit('8b7314')
Li=len(code); emit('85f6'); jzi=len(code); emit('7400')
emit('ff760c'); emit('0fbf466c50'); emit('0fbf465650'); emit('0fbf464050'); emit('0fb7462850'); push(F3); call(PRINTF); emit('83c418'); emit('8b36')
code.extend(b'\xeb'+struct.pack('b', Li-(len(code)+2)))
nb=len(code); code[jzi+1]=nb-(jzi+2); emit('8b1b'); code.extend(b'\xeb'+struct.pack('b', Lb-(len(code)+2)))
dn=len(code); code[jzb+1]=dn-(jzb+2); emit('5e5bc3')
assert C+len(code)<0x574000
jmp=b'\xe9'+struct.pack('<i', C-(SITE+5))
import pefile
p='tools/mwcc/3.0b38-fold/mwccps2.exe'; pe=pefile.PE(p); d=open(p,'rb').read(); o=pe.get_offset_from_rva(SITE-pe.OPTIONAL_HEADER.ImageBase); old=d[o:o+5]
fm=f1.ljust(8,b'\0')+f2.ljust(0x20,b'\0')+f3
sites=[]
base=pe.OPTIONAL_HEADER.ImageBase
for m in re.finditer(re.escape(bytes.fromhex('803d85515b000074')), d):
    va=pe.get_rva_from_offset(m.start())+base
    if 0x436c00<=va<=0x437300: sites.append('%x:%s:9090'%(va+7, d[m.start()+7:m.start()+9].hex()))
args=sites+['%x:%s:%s'%(SITE,old.hex(),jmp.hex()), '%x:%s:%s'%(F1,'00'*len(fm),fm.hex()), '%x:%s:%s'%(C,'00'*len(code),code.hex())]
subprocess.check_call([sys.executable,'build/_mwv2/mk.py','fb5pc','../../tools/mwcc/3.0b38-fold','4d4d02:c605685e5b0000:c605685e5b0001']+args)
```
Run: add `#pragma opt_alwaysdumpopts on` to a copy of the source, then
`python build/_mwv2/sc.py fb5pc <copy> <addr>`; read `<copy>.log`.

## D: 0021e020 family (movn with zero in a register, sitting in a `b` delay slot) - SOLVED later, and not by the way below: it is no conditional move of the compiler but a clamp in inline assembly, `i = Lo(i, 0, i < 0);` (hand-match.md notes 210, 211). What follows is only right about
## the movn the compiler makes itself
Ten functions (brief, "keyframe-search family"). Retail: `move v1,zero; slt v0,t0,zero; b test;
movn t0,v1,v0` (delay slot). Best draft: `movn t0,zero,v0; b test; nop`.
1. The zero register: a variable that holds 0 and is not propagated:
   `{ int z = 0; i = (i < 0) == 0 ? i : z; }` + `#pragma opt_propagation off` gives retail's
   `move v1,zero; slt v0,t0,zero; movn t0,v1,v0` (3 words -> same words, wrong place: 6 off because
   the jump is not filled and the function is one pad longer). Without the pragma z is folded to
   `$zero`. (The cmov pass refuses an `li` arm below MIPS IV level, 0x4c4770; it needs a register
   move, which is why retail has the zero in a register at all.)
2. Why the `b` is unfilled in ours. The cmov pass (0x4c48b0) fires only on a diamond whose two arm
   blocks have NO label pseudo, i.e. only on the code generator's own ?: diamond (an if/else always
   has a 0x460 label on the branch-target arm, so its count is 3 and 0x4c4770/0x4c4820 reject it;
   a triangle is rejected because the join must have one predecessor). Blocks at that point:
   A:[.. slt; bne] T:[b J] F:[move i,z] J:[b test]. The rewrite (0x4c4d20) appends the movn and a
   clone of T's jump to A: A:[.. slt; movn; b J]. Block optimization (0x4c6630) then deletes `b J`
   because J is the next block; it threads jumps to jump-only blocks only for CONDITIONAL branches
   (flag 0x10000000), and its merge of a jump-only successor into its single predecessor needs the
   predecessor lists, which the pass clears after its first change. Result: A:[.. movn] J:[b test],
   two blocks, and the delay-slot filler does not cross blocks.
3. So retail's `b test` was in A's block: at cmov time T's jump already pointed at the loop test
   (T:[b test], F:[move; b test] - the two-instruction arm 0x4c4770 allows - or J = the test block).
   No source tried produces that: ?: in the for-init, void-context ?:, &&/||, if/else into a second
   variable (right blocks, but F has a label pseudo -> pass does not fire), goto forms, loop forms,
   pragmas (rotateloops, dead_code, lifetimes, loop_invariants, common_subs, schedule, peephole).
   Next thing to try: a construct where the ?: join IS the next loop's test (no statement and no
   entry jump between them), or a nested ?: whose inner arm ends in a jump.

## Switch constant one register too low (002d4770 t0, vu_203b10c0 a2, 002ee1c0 a2) - SOLVED later, all three exact. In 002d4770 and 002ee1c0 a call lacked an argument, and the constant sits in the register of that argument (hand-match.md note 268); in 203b10c0 it belongs to a local `int k = 1` that is also passed as an argument
Same picture in all three: the compare constant of a two-case switch (`li rX,1; beq k,rX`) is in the
first register above the ones used by the argument set-up of the FIRST call in case 0 (002d4770:
f_002c7840 uses a0-a3 -> t0; 203b10c0: v05(this,0xfab) uses a0,a1 -> a2), while ours takes the lowest
free (v0). At "After register" ours has the constant as a block-local vreg (head block is
[label; li; beq]). Retail's vreg therefore lived longer than the head block (interfering with v0/v1
and the argument registers of that call). Not it: unsigned/int switch variable, `switch (a0->m14)`,
opt_lifetimes off, a shared `one = 1` variable under propagation off (goes to an s-register), reusing
the dead pointer p as the constant in an if-chain (loses the switch's `b default` shape).

## Other items
- 002de740 (exact since: the select stays inside the argument list, `f(D, a1 != 6 ? 0 : 4, ..)`; was 2 off, `move a2,s3` one slot late): A1 does not apply (unsigned/char/int parameter and
  global types tried). Needs the `lui at` to be the first pick of its cycle in pass 2.
- 001b04b0 (never matched, proven equal, `equivalent/f_001b04b0.cpp`; 2 off): load temp in t0 vs a1; conversions do not move it.
- C: 0027c630 and 001e3e20 are exact since (`#pragma opt_lifetimes off` AND the step through an int, `p = (T*)((int)p + 0x10);`), 0027e1b0 is proven equal (`equivalent/`). 001e3e20 has the same shape as
  0027c630 (`addiu s1,s1,0x10` kept as a real increment before the call instead of folded into the
  argument `addiu a1,s1,0x10`).

pd.py (viewer: `python pd.py "<pass substring>" [opcode-hex]`, reads build/_hand/fb5_p.log):
```python
import sys,re
# pd.py PASS-substring [around-opcode-hex] : blocks of a pass from build/_hand/fb5_p.log
N={0x460:'ALIGN?',0x39:'b',0x361:'j361',0x362:'j362',0xd3:'slt',0x10f:'movn',0x110:'movz',0x18:'beq',0x28:'bne',0x1a:'beqz?',0x2a:'bnez?'}
want=sys.argv[1]; op=int(sys.argv[2],16) if len(sys.argv)>2 else None
cur=None; blocks=[]
for l in open('build/_hand/fb5_p.log',errors='replace'):
    if l.startswith('P '): cur=l[2:].strip(); continue
    if cur is None or want not in cur: continue
    if l.startswith('B '): blocks.append([l.split()[1:],[]])
    elif l.startswith('I ') and blocks: blocks[-1][1].append([int(x,16) for x in l.split()[1:]])
def s16(v): v&=0xffff; return v-65536 if v>32767 else v
for i,(h,ins) in enumerate(blocks):
    if op is not None and not any(abs(j-i)<=3 and any(x[0]==op for x in blocks[j][1]) for j in range(len(blocks))): continue
    print('B#%s n=%s f=%s succ=%s%s pred=%s%s:'%(int(h[2]),h[1],h[3],h[4],'+' if h[5]!='0' else '',h[6],'+' if h[7]!='0' else ''), ' ; '.join('%s %d,%d,%d/%x'%(N.get(x[0],'%x'%x[0]),s16(x[1]),s16(x[2]),s16(x[3]),x[4]) for x in ins))
```
