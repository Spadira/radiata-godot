# Radiata Stories (SLUS-21262) — matching decompilation

New here? `docs/README.md` lists all guides, `docs/porting-guide.md` is a map of the game, `docs/guide-for-other-decomps.md` holds the lessons for a similar project,
`docs/functions.txt` says what single functions do (`tools/py/annotate.py` writes it above them; run it again after `pipeline.py`).
`docs/globals.txt` says what the variables, tables and constants are. `python tools/py/read.py NAME` shows a function with names instead of addresses, or a variable and who uses it.

Companion to [../recomp](../recomp/README.md), the static recompilation. The programs of the game are not here: `python tools/py/get_input.py YOUR.iso` takes them out of your own disc
into `../recomp/input`. The list of functions is `../recomp/ps2recomp/radiata_functions.csv`. The game without the original program, written from these pages, is the Godot port in this same repository.

**Left out on purpose:** the folder `asm/` (the machine code of the game itself; `python tools/py/look.py asm` writes it from your disc) and the compiler.
Also left out: **the C and C++ code rebuilt from the game** (`src/`, `equivalent/`, `docs/helpers.txt`, and the headers `classes.h`, `objects.h`, `auto.h`, `m2c_prelude.h` of `include/`).
These pages still name those files where they tell how something was found. Tools that read them (`read.py`, `named.py`, `annotate.py`, `checkall.py`, `match.py`, `progress.py` and others) do not run from this copy; those for the disc do.
Where a page says `radiata-recomp` it means `../recomp`, and `radiata-godot` is this repository.

Current numbers are in `PROGRESS.md` (`python tools/py/progress.py --write`).

## Toolchain — established 2026-10-06, by matching retail bytes

| | |
|---|---|
| Compiler | What matches is build 3.0b38 with two patches, `tools/mwcc/3.0b38-switch` (see "Compiler build", "The compiler is patched" and "Second compiler patch" below). The game names **MW MIPS C Compiler 2.4.1.01** — the ELF's own `.comment` says so, and it is `mwccps2.exe` from CodeWarrior for PS2 **R3.04 MPTP1**. R3.01/R3.03J cabs did not open and are not needed. |
| Flags | `-O4,p -sdatathreshold 0 -Cpp_exceptions off -RTTI off -strings readonly -pragma "opt_rotateloops off"` — `-O2`/`-O3` do not match (no delay-slot scheduling); retail has zero `$gp`-relative accesses; loop rotation is off (see below). |
| Pragmas | `#pragma tailcall off` — retail keeps a frame around calls in tail position. |
| Language | Game code is **C++**: virtual calls through `$t9`, real multiple inheritance (see `src/ovl_1a2380/queue_self.cpp`), stack objects with virtual destructors. |

MWCC's object layout, as observed: the vtable pointer goes after the members of the first
class that declares a virtual (offset 0 when that class has none); the first virtual is at
+8 in the table, so slot N is at `8 + 4*N`. The game's function table at `0x0016A6FC` is
the linked `.mwcats` section — MWCC emits one record per function with a frame.

Sony's GCC-built libraries sit at the bottom of the ELF (`sd`-saved registers, syscall
stubs, no `lui $at`) and stay as asm. The game's own code there is `0x123940`-`0x142b00`
plus static-initialisation glue at `0x14e280` (`rs.ELF_GAME` begins at `0x14e110`; the eight entries before the glue are names and type records of the exceptions, data, see `docs/not-functions.md`); the MSL runtime sits between.
The first overlay also opens with GCC library code, `0x1a2380`-`0x1acfc0` (139 functions,
`rs.OVL_LIBRARY`); the unexplained two-level pointer reads around `0x1a8000` were that.

## Layout

```
tools/mwcc/             the compilers; NOT in the repository (.gitignore), put them there yourself
tools/mwcc/3.0b38/      the build the patches start from; `tools/py/patch_mwcc.py` makes 3.0b38-switch (the default), -fold and -noself of it
tools/mwcc/2.4.1/       mwccps2, mwldps2, asm_r5900_elf
tools/mwcc/PS2_Support/ MSL headers/runtime, PREFIX/PRAGMA headers, .lcf files from R3.04
tools/py/rs.py          retail images + function list (shared by the tools below)
tools/py/r59dis.py      R5900 disassembly: capstone + lq/sq, MMI and VU0 macro decoding
tools/py/match.py       compile one source, compare its functions against retail
tools/py/look.py        read retail code: listing, callers of a function, users of a global
tools/py/callcheck.py   finds calls and declarations that do not fit the function they mean
tools/py/unfold.py      lays out functions that stand on one line; changes white space only
tools/py/checkall.py    compiles all of src/ and compares it with the game (one to five minutes)
tools/py/tidy.py        folds helper variables and draft shapes away where the code stays exact (run it after autogen.py)
tools/py/named.py       writes named/: the whole source with names in place of addresses, sorted by class; --check proves it
tools/py/libnames.py    finds Sony's library functions in the game, with their real names
tools/py/autogen.py     draft C for trivial functions, keep the byte-exact ones (src/auto)
tools/py/progress.py    compile everything, write PROGRESS.md
tools/py/classify.py    sort the drafts that compile but miss by kind of difference
tools/py/dtorgen.py     declare classes for vtable-only destructors into src/gen
tools/py/dtorgen2.py    the same for destructors with a body, starting from the C draft
tools/py/ctorgen.py     the same for constructors
tools/py/pipeline.py    runs every generator in order, keeping what already matches (--full redrafts all)
tools/py/classtree.py   a class with its base classes, size and numbered methods by name; --write makes docs/classes.txt
tools/py/classes.py     groups matched functions by vtable; --write makes include/classes.h (reference only)
tools/py/m2cin.py       m2c's C for one function (a starting point; tools/m2c is a clone of m2c, not committed)
tools/py/thunkgen.py    the classes whose vtables need a this-adjusting thunk (src/gen/thunk_*)
tools/py/permute.py     retry near misses with locals declared in other orders (src/gen/perm_*)
                        (order: thunkgen, dtorgen, dtorgen2, ctorgen, autogen, permute,
                        progress --write; `autogen.py` compiles its files
                        in parallel, `AUTOGEN_JOBS` threads, 10 by default)
tools/py/trymode.py     measure a generator or flag change on a sample, in minutes
tools/py/near.py        the nearest reading of a sample of misses, sorted into families
                        by which instructions differ (--gen for a side copy of autogen)
tools/py/undrafted.py   why the functions that cannot be drafted are refused, by reason
include/auto.h          FIELD() and VObj, the placeholders drafted code is written in
src/                    matched sources; src/auto is machine-written and regenerated  (not in here)
equivalent/             41 functions proven to behave the same, not byte for byte (not in here)
named/                  the readable copy, NOT in the repository; `named.py` makes it
include/objects.h       every known object with its fields; made by `tools/py/objects_h.py`
docs/                   the guides and tables; begin with docs/README.md
tools/formats/          readers for every format of the disc: `python tools/formats ISO`
tools/py/ (the rest)    readers for the disc (disc, texts, storyscript, scriptforms, shops, doors ...); each says at its head how it is called, the guide of its subject explains it
asm/<region>/           one listing per function, for the ELF and the default images only: title and battle image (ovl_381180_a, ovl_381180_b, ovl_3f5800_b) are empty, and the borders are those of an older function list. `python tools/py/look.py asm` writes all of them; for one function use `look.py 0xADDRESS`
```

## Matching a function

```
python tools/py/look.py 0x001ae870            # read it
python tools/py/look.py calls 0x00141160      # who calls it
python tools/py/look.py refs 0x0037f238       # who touches a global
python tools/py/match.py src/<file>.cpp [-v]  # compile and compare
```

Names carry addresses. A function is `f_<8 hex>`, a global `D_<8 hex>`; `match.py` reads
the address out of every such symbol, applies the object's relocations and compares with
retail **byte for byte**. The results:

- `EXACT` — identical, every reference resolved. The only result that counts.
- `LOOSE` — identical except for references to symbols with no address in their name
  (a vtable, a string), which cannot be checked.
- `SIZE` — identical as far as it goes, but retail's function has a different length.
- `DIFF` — printed side by side.

When a function gets a real name, keep it findable: the address has to stay in the symbol
until there is a linker script to place it.

## The swap banks

Two address ranges, `0x381180` and `0x3f5800`, are loaded from one of several images. All
five are in `..\recomp\input\overlays`, and `radiata_functions.csv` mixes their rows
together, so `rs.py` finds the functions in each image itself (`rs.sweep`). A function in
an image other than the default pair is addressed with a digit in front: `f_1038xxxx` is
the small `0x381180` image, `f_2038xxxx` / `f_203fxxxx` the battle pair. Only the name of
the function being defined carries the digit; calls are named by real address.

The function list needed more corrections, all in `rs.py` (besides the three here: functions listed only in the start-up list of an image, `0x3f3e00` of the battle image, and a piece ending on a conditional branch, `0x2d79f0`, joined with the next): it cuts every function
longer than 8192 bytes into pieces of that size (merged again); it counts 200 KB of VU
microcode and tables at `0x3272b8` as code (`rs.OVL_DATA`); and a two-instruction
this-adjusting thunk has no `jr $ra`, so the sweep used to glue it to the function behind
it. With all of that the game has 10,601 functions in 2,583,556 bytes.

## What the generator has taught about this compiler

`tools/py/autogen.py` drafts C by symbolic execution and keeps only byte-exact results
(`--why 0xADDR` shows a function's drafts against retail). What it found applies to
hand-written matches too:

- **`-O4,p` is right for every image.** `-O4,s` loses about 500 matches and gains 14. Speed
  mode pads branch targets to 8 bytes with `nop`, and retail has that padding.
- **The way the C is written decides the rest**, not a setting:
  - a value read once in retail must be read once in the source (use a local);
  - `return` on each path, `if ... return ...; else return ...;`, and `c ? a : b` each lay out
    differently from one result variable;
  - a call result used inside the expression (`f() % n`) differs from one stored first;
  - adding a large constant to a pointer differs from adding it to an int;
  - `p = p->next` on a parameter reuses its register; a new local does not;
  - `c ? a : b` is one place where `movz`/`movn` come from (the other is a clamp written as inline assembly, `hand-match.md` notes 210 and 211): the register gets `a`, then `b` is moved
    over it when `c` fails;
  - a local array or struct that is filled member by member and passed by address must be
    declared as one (`float v[4]`), or the frame comes out the wrong size;
  - an array indexed through a pointer (`(&D)[i]`) differs from the same sum done on ints.
- **Bitfields are real.** A load followed by `dsll32`/`dsrl32` is a C bitfield read; the same
  pair on a computed value is a narrowing cast. A store of `(old & ~mask) | (x << lo)` is a
  bitfield assignment and only matches written as one (`BITF(...) = x`). A bitfield
  compared with a constant is `xori; sltiu`, which is `f == K`, not `(f ^ K) == 0`; and
  `v = A; if (!v) v = B;` on two conditions is `A || B`.
- **A value read once is a local.** An int member loaded into a saved register and used
  after a call or a store was a local variable in the source (`old = p->m; p->m = x;
  return old;`); reading the member again where it is used gives different code, and after
  a store to the same member a different meaning.
- **`$t9` calls are C++ virtual calls**; a plain function-pointer call goes through `$v0`.
- **Not C at all:** the decompressor around `0x12a4d8`-`0x12b000` is hand-written assembly.
- Function sizes in the list include alignment padding; `rs.functions()` trims it.
- **Compiler build:** retail pads short loops to 7 instructions; the R3.04 compiler
  (`tools/mwcc/2.4.1`, 26 Sep 2002) pads to 6. Build 3.0b38 of 7 Mar 2003
  (`tools/mwcc/3.0b38`, from the decomp.me compiler collection, with the same patched
  licence DLL) pads to 7 and gives the same result on every function matched so far, so
  `match.py` uses it, with two patches described below (`3.0b38-switch`; `MATCH_MWCC=3.0b38` for the unpatched build, `MATCH_MWCC=2.4.1` for the older one). It stamps objects `3.0.0`
  where retail says `2.4.1.01`, so retail's own build lies between the two and is not
  public. Builds 3.0.1b44 and later pad to 6 again; the 2005-06 builds need a second
  licence DLL and only open a licence dialog.
- **Loop rotation is off by default and on in many files:** 613 of the source files here need `#pragma opt_rotateloops on` to match. When a loop has its test copied in front, try that first. Where it is off, retail enters a top-tested loop by jumping to the test at its
  foot (`b test` ... `test: bne ..., body`). Plain `-O4,p` instead copies the test in front
  of the loop, and `-O4,s` drops the alignment padding; neither matches. The optimiser has
  undocumented pragmas (their names are strings in `mwccps2.exe`: `opt_rotateloops`,
  `opt_unroll_loops`, `opt_common_subs`, ...), and `opt_rotateloops off` gives retail's
  shape. `match.py` passes it to every compile. Before it, 29 matched loops were
  `do ... while` and one was a `while`.
  Retail also has loops in the rotated shape (a guard on the loop variable, then the test
  at the foot), so the setting differed between source files (see above), or those loops were
  written that way. The drafts spell that shape out (`i = 0; if (i < n) { do { ... }
  while (i < n); }`), which compiles the same with rotation on or off.
- **Members, not offsets.** `FIELD(T, p, off)` puts a member at the right place, but the
  compiler does not treat two of them as one member of one object: where a byte is read,
  compared and written back, it keeps the member's address in a register (`addiu a3, a0,
  0x51; sb a1, (a3)`) and retail does not. A real struct fixes it, so every draft is also
  tried with a struct of its own per pointer (`struct S_<fn>_a0 { char p0[80]; char m50;
  unsigned char m51; }`), first for the parameters and then for local pointers too. On a
  fixed sample of 159 earlier misses this took the matches from 7 to 33. The structs are
  per function for now; merging them into real classes is the step after.
  Two more of the same kind: an element of an array reached through a pointer member only
  matches as a subscript on that member, declared as a pointer to the element struct
  (`((struct A*)p)->m4[i].m4`; a cast of the loaded int does not do it); and members
  loaded together and stored together in the same order are one struct assigned
  (`FIELD(struct VF3, p, 0x58) = FIELD(struct VF3, &D_0032e220, 0)` for three floats;
  the stand-in types are in `auto.h`). With these and the bitfield and local-variable
  readings below, the same sample stands at 52 of 159.
- **A vtable pointer that is not at 0, with another at 0,** in a destructor that stores to
  the far one first: the class has a member object at its start (the stores at 0 are that
  member's classes, destroyed after the body) and its own vtable pointer sits right behind
  the member. `dtorgen2.py` builds `struct K { M m; virtual ~K(); }` for it.
- **Floats.** A sum of products uses the EE's float accumulator (`adda.s`/`madd.s`) without
  being asked. `sqrtf` is an intrinsic (`sqrt.s`); `abs.s` and `rsqrt.s` only come from the
  compiler's own intrinsics `__s_abs(x)` and `__rsqrt(a, b)` (= a / sqrt(b)). The intrinsic
  names are strings in `mwccps2.exe`: `__abs __labs __s_abs __d_abs __mulhi __mulhiu __sqrt
  __rsqrt __memcpy __strcpy __clear __sel`.
- **Calls with floats** need the callee's real type: unprototyped, a float argument is
  widened to double, and a cast of the function makes the call go through a register. The
  drafts give such a callee a second name that carries its type (`gfif_<addr>` = returns
  float, takes an int and a float); `match.py` reads the address from any
  `<letters>_<addr>` name. Virtual calls with floats use a stand-in class whose slots all
  have that type (`VCLASS` in `auto.h`).
- **Other shapes the generator now reads:** a member more than 32K into its object
  (`lui` + `addu` + load); the ninth argument on, read from above the frame; division by a
  constant, from its multiply-high sequence; 64-bit shifts and masks (`1L << n`); a bare
  `lui` as a constant; an early exit followed by a loop.
- **Loops:** `for (i = 0; i < n; i++, p++)` with the pointer set up before the counter
  matches where indexing `a[i]` does not; a pointer retail keeps in an argument register
  is that argument reassigned (`a0 += 4`).
- **`bool` is its own type.** Retail sets a `bool` to true with `daddiu`, an `int` with
  `addiu`. A draft that differs only there is C++ with its 0-or-1 variables (or its
  return type) declared `bool`; two such variables handed one to the next are one variable.
  The permuter retries C misses this way; a function that returns `bool` goes to
  `src/gen/permb_*`, apart from the callers that declare it `int`.
- **Small spellings that change the code:** `if (a < b)`, not `if ((a < b) != 0)` (the
  second makes the compare in a register first); `x->m += y`, not `t = x->m + y; x->m = t`
  (other operand order); `i * 20`, not `((i << 2) + i) << 2` (the sum around it then comes
  out in retail's operand order); the old byte a bitfield store was built from is the
  compiler's temporary, never a call argument; a stack object can be 16 bytes bigger than
  what the function touches.
- **Virtual calls on member objects:** the vtable pointer is read at `this + N` while
  `this + k` is passed: a virtual call on the member at `k` whose vtable pointer is at
  `N - k`. Slots past 100 exist (the stand-in classes have 200).
- **Switches.** `sltiu at, x, n; beqz at, default; lui; sll; addiu; addu; lw; jr` is a
  `switch` with its targets in a table (another instruction may ride in the `beqz` delay
  slot). A draft writes each case as `goto` to its code, which compiles the same as the
  code inside the case. The table is an unnamed object (`@27`) in `.rodata`; `match.py`
  takes retail's table address only when every entry there equals the compiled one, so a
  function with a switch can be exact.
- **Loops with no test of their own.** A loop closed by a plain backward `b` is
  `while (1)`, left by `goto` (or `return`); an earlier branch back to its top is
  `continue`. A loop whose foot has two tests, the first leaving, is `while (a && b)`.
- **Addresses are passed as pointers.** `f(a0, a0 + 0x2b4)` loads its arguments right to
  left; `f(a0, (char*)a0 + 0x2b4)` (or `&obj->member`) loads them left to right, as retail
  does. The same holds for `&D_...` and stack objects: an `(int)` cast on an address
  argument is what put the drafts in the wrong order.
- **An element's address is taken once.** Retail computes `&obj->items[i]` (or the address
  of a member object) once and reads and writes through it; `FIELD()` on the same sum
  folds the offsets instead. A pointer local with a struct of its own
  (`p = (struct E*)(base + i * 32 + 0xd8); p->m1c ...`) compiles as retail does.
- **A null-checked `p + K` is a cast to a base class.** `v = p; if (p != 0) v = p + 0x210;`
  is `(Base2*)p` where `Base2` is the second base and sits at 0x210. It only matches
  written as that cast from a pointer to the derived class, so the parameter's struct is
  cut at K into two bases (`struct S : S_A, S_B {}`). C++ only.
- **A local filled from constant data is one struct copy.** Retail takes the address of
  the constant and of the local and copies through both (`lwc1 0(v0); lh 4(v0); swc1
  0(a1); sh 4(a1)`), where separate member stores load each piece by its own address.
  `struct { char b[6]; } s; s = K;` matches, with the constant declared as that struct
  (under a second name; any `<letters>_<address>` names the address). A cast of a
  differently typed extern does not: the compiler then copies byte by byte.
- **One result variable, one exit.** `if (a) return 0; if (b) return 0; return x;` and
  `r = 0; if (!a) { if (!b) r = x; } return r;` differ: retail's `r` is in a saved
  register from the first instruction. The generator's draft propagates the 0 into the
  returns, so the second form is offered as a reading of its own.
- **A result is assigned to the variable, not copied into it.** `p = alloc(n); if (p)
  p = ctor(p);` (what `new T` compiles to) copies `$v0` to the saved register and tests
  the copy; with a temporary for the call result the test is on `$v0` and the copy sits
  in the delay slot. The same holds for a loop variable set from a call (`for (p =
  first(); p; p = next(p))`).
- **`a == b` kept as a value.** `xor; sltiu 1; beqz` in a loop test is `(a == b) == 0`:
  an inlined comparison whose result is then tested. `a != b` compiles to `bne`, and
  `(a ^ b) == 0` to one `xor` more.
- **A call result masked at once is a byte variable.** `r = f() & 0xff` right after the
  call and `return r` untouched at the end is `unsigned char r = f();` in a function
  that itself returns `unsigned char`. Such functions go in `src/gen/permb_*`, apart
  from the callers that declare them `int`.
- **A clamp is an inlined function.** `if (x < lo) return lo; if (x > hi) return hi;
  return x;` inside an inline function (`Clamp()` in `include/auto.h`) compiles to
  retail's code; the same tests written in place branch one instruction short.
- **A value that passes through the frame is a struct passed by value.** `sw $a1,
  0x1c($sp); jal f; lw $a1, 0x1c($sp)` is a one-member struct (a handle or id class)
  given to `f` by value.
- **A global read back after its own store is volatile**, as a member re-read in a loop
  is. `D &= m; if (old != D)` loads `D` again in retail.
- **A byte result kept in an int.** `andi $s0, $v0, 0xff` straight after a call, with
  the saved register used unmasked later, is `r = f() & 0xff`.
- **A narrow parameter is masked once.** `andi $a1, $a3, 0xffff` followed by tests of
  `$a1` is an `unsigned short` parameter; `(a3 & 0xffff)` written at each use masks
  each time.
- **Vector code is inline assembly, and the compiler takes it.** `asm { lqc2 vf20, 0(a1) }`
  inside a C function compiles (so does GCC's `__asm__` form). 163 undraftable functions
  holding 206 KB stop at an `lqc2`; 26 more at `pcpyld` (a 128-bit move), 21 at `pextlw`,
  18 each at `mfc0` and `qmtc2`. The drafter writes each vector instruction as its own
  block (`tools/py/vu0.py` gives the text; its self-check assembles all 1,933 distinct
  words of the game back to the same bytes).
- **Some vector routines were one assembly block with registers written out**, followed by
  a C `return` that lands in the delay slot (`f_001f7d00`). `tools/py/asmbody.py` offers
  that reading for frameless leaf functions with vector code and no branches.
- **m2c is a reader, not a matcher here.** Run on the 703 functions the drafter refuses,
  m2c (`-t mipsee-mwcc-c`, through `tools/py/m2cin.py`) decompiles 534 of them (617 KB),
  269 with no unhandled instruction. Its `--valid-syntax` output, with `void *` made
  `char *` and callees left unprototyped (`include/m2c_prelude.h` has its types),
  compiles for 113 and matches none. The 169 it gives up on mostly branch into the
  middle of another function: those entries of the function list are pieces of one.
- **An inlined `new` tests the result as it comes back.** `if ((p = f()) != 0)`, not
  `p = f(); if (p != 0)`: retail tests `$v0` and copies it to the saved register in the
  branch's delay slot.
- **An if-else chain that sets one value is one variable**, and its last test is written
  the way retail wrote it: `else if (x == 2) k = 5; else return 0;`, not
  `if (x != 2) return 0; k = 5;`.
- **A flag polled in a loop is a volatile struct member.** `while (!a0->done) { }` gives
  retail's `lw; sltu; xori; bnez` with the load inside the loop; read through `FIELD()` the
  address is hoisted out. `!` on the volatile read is the `sltu; xori` pair.
- **`sltu $at, $zero, x` is a compare with a zero the compiler learned late**, such as an
  inlined accessor's index: `at(unsigned i) { return i < count ? slot[i] : 0; }` called as
  `at(0)`. The drafter writes `z0 < (unsigned)x` with a local `unsigned z0 = 0;`.
- **max.s, min.s and pref are inline assembly.** No C spelling or MWCC intrinsic compiles
  to them; the drafter writes `FMax(a, b)` / `FMin(a, b)` (asm helpers in `auto.h`) and
  `asm { pref 0, 0(p) }`.
- **A struct copy has the copied pieces' types, as one-element arrays.** `char b[16]` is not
  aligned enough for one `lq`/`sq`, and a struct of one plain `float` is copied as a float
  without retail's two addresses.
- **At most 1,000 readings per function** (`AUTOGEN_MAX_READINGS`): the drafter's passes
  apply to each other's readings, one function reached 16,575, and each file is compiled
  once per reading of its most varied function.
- **The compiler is patched.** `tools/py/patch_mwcc.py` makes `tools/mwcc/3.0b38-fold`, a copy of
  build 3.0b38 whose optimiser pass `IRO_PropagateSelfAssignments` (folding pointer steps into
  addressing offsets) follows retail's weaker rules: a `p++` step and a `p += N` step never fold
  into each other, and a `p += N` step is not folded into a use that already has an offset.
  So an unrolled `*d++ = *s++` loop is stepped in pairs, while written `p += 2` steps with plain
  `*p` uses fold completely. Stock 2.4.1 and 3.0b38 fold everything; no flag, level or pragma
  reproduces retail. `match.py` uses it with one more patch, see below (`MATCH_MWCC=3.0b38` for stock,
  `3.0b38-noself` for the earlier copy with the pass skipped). When matching by hand: a pointer
  folded in pairs was stepped with `++`, a fully folded one with `+=`, and a loop that looks
  hand-unrolled in pairs is a plain `for` loop. The compiler can also dump its intermediate code
  after every pass (`build/_mwv2/dump` and `#pragma opt_alwaysdumpopts on`).
- **Second compiler patch (12-24).** `tools/mwcc/3.0b38-switch` is `3.0b38-fold` plus one byte in
  the jump-table lowering (0x4cfd7a): the range subtraction `x - min` is `addiu`, not `addi`. The
  game holds no `addi`, `add` or `sub` in any of its 10,601 functions and all 15 of its range
  subtractions are `addiu`; our build emits `addi` for every `switch (x)` whose cases start above
  0. The 443 matched files with a switch compile the same with both. It is the default now;
  `MATCH_MWCC=3.0b38-fold` selects the earlier copy.
- **Optimiser settings differ by source file.** More than 400 source files here switch one or more optimiser pragmas (first count: 45 functions that match only with one
  optimiser pragma switched off around them (`opt_common_subs`, `opt_loop_invariants`,
  `opt_dead_assignments`, `opt_arithtransformation`, `opt_propagation`, `opt_dead_code`)), and
  the hits cluster in neighbouring functions. `randperm.py` tries each pragma on the closest
  reading and as an edit. Some settings hang the compiler on some functions, so compiles
  time out (`MATCH_TIMEOUT`).
- **`tools/py/randperm.py`** is a random source permuter. From the drafter's closest reading
  it reorders declarations, swaps operands and independent statements, inlines or hoists
  variables and flips signedness, keeping variants with fewer instructions off retail.
  Run `randperm.py --list FILE --max-start 12`; matches go to `src/gen/rperm_<addr>.c`.
  Its first sweep found 43 new matches, nearly all from 5-6 instructions off.
  Its edits include `bool` for a variable set to 1 (MWCC sets a bool with `daddiu`) and
  signedness flips of char/short variables and `FIELD` types (`lb`/`lbu`, `-1`/`0xff`).
  Zero tests in other spellings (`x`, `!(x == 0)`), narrow variables widened to int and a
  call's last argument dropped added 23 more in one round.
- **`tools/py/refusals.py`** drafts every unmatched function and ranks the refusal reasons
  by the bytes they block (`build/_refusals.txt`).
- **The PCSX2 PC samples** (`radiata-recomp/pcsx2_trace_samples.csv`, boot to in-game)
  rank the unmatched functions by how often they run; `f_0012c740` (a busy-wait, `src/elf/wait_flag.cpp`, matched since)
  took about 1.07 million of 1.8 million samples.
- **A multiply is a multiply** even on a member read: `a0->n * 12`, not
  `((n << 1) + n) << 2`, decides the operand order of the sum around it.
- **Leftovers are not arguments.** An argument register past a hole (a register nothing
  set) is not passed. A saved register some paths never set is a variable those paths
  leave unset.

## Ideas taken from victor-takai/rogue-galaxy-recomp (read 2026-12-12)

That project is a PS2Recomp port, not a decompilation, but three of its habits apply here:

- **One function map per image, names plus addresses, checked by a script.** Here that is
  the `f_`/`D_` convention plus `progress.py`, which fails on anything not exact.
- **A `calls` lookup before touching a function** (`tools/mipsdis.py ... calls`): `look.py
  calls` / `refs` are the same thing for this game.
- **Host replacements through the function table, with the tail-jump caveat.** A matched
  function can replace its lifted version in `..\recomp` by registering it at the
  guest address in both the direct and the indirect table; a caller that reaches it by a
  tail `j` bypasses the replacement, and a replacement must finish with the guest `jr $ra`
  or it is re-entered after a thread switch. That is step 4 below.

## Next (list of 2026-12-12 to 12-24, kept as a record: points 2, 4 and 5 are done)

10,428 of 10,601 functions match byte for byte (98.4%), which is 95.6% of the code bytes.
The 173 left hold 4.4% of the bytes. 132 of them are fragments, hand-written
assembly or no code at all (eight data records at 0x14e110-0x14e268, one padding word at 0x1c2f9c); the other 41 are proven to behave the same (`equivalent/`), not exact.

1. The optimiser's other hidden pragmas were measured the way `opt_rotateloops` was found
   (400 current misses and 600 existing matches each, `MATCH_FLAGS=... trymode.py`): none
   is right. Turning off `opt_common_subs` loses 117 of the 600; `opt_dead_assignments`,
   `opt_propagation`, `opt_strength_reduction`, `opt_dead_code` and `opt_loop_invariants`
   each gain 0 to 4 misses and lose 1 to 9 matches; `opt_pointer_analysis`,
   `opt_lifetimes` and `opt_unroll_loops` change nothing. The flags stay as they are.
2. `switch` statements and loops with `continue` or no test now draft (about 100 more
   functions), and all of them have since been matched or proven equal; the families below are solved, the sources show how.
   A small one that showed the problem is `f_001b82d0` (exact now: an inline method `bool Last() { return (ma & 0x20) != 0; }` put into an `int`): retail tests a 0-or-1 value
   (`sltu; bnez`) to leave its loop, and no `bool` spelling tried reproduces it.
   Other families seen in near misses (`python tools/py/near.py` finds them):
   - vector maths: a 16-byte aligned vector class; a by-value copy is left on the stack
     that no C spelling tried so far keeps;
   - a bool chain (`f_203b5f60`: `sltiu 1; xori 1; sltiu 1; beqz`, a negated inline
     test negated again): `return (a0->m17 == 0) == 1 && a0->m14 >= 2;` in a function returning `bool` matches;
   - an interrupt lock on the stack (vtable `D_0014e3d0`, about 15 users such as
     `f_00125680`): `mfc0 s, $12` in an inline constructor compiles, and a class named
     `Klock_0014e3d0` gets the retail vtable, but the compiler keeps the vtable slot's
     address in a saved register (frame 0x40 against retail's 0x30). Solved: `__asm__ volatile ("mfc0 %0, $12" : "=r"(s));` in place of the plain asm block, see `docs/lock.md`;
   - indexed reads of an array of structs (`f_002fa060`, `f_203fdbd0`, `f_004070f0`:
     `addu $v0, $v0, $a0` where the draft gives `$a0, $v0`): the function written over a
     typed array (`a0->e[i].val`, element 24 bytes at 0x35c) matches; no cast of the
     draft's `(i * 24) + a0` does;
   - objects built on the stack with an inline constructor and destructor: one is
     matched by hand (`src/ovl_381180_b/stack_list.cpp`), the generator cannot draft
     them, and about ten more functions use that same class. `f_203e6080` is exact now (`list.At(0)` as an inline method, `src/ovl_381180_b/f_203e6080.cpp`); before, it came within
     one register: write the count read as `FIELD(int, &list, 0x314)` (a member access keeps
     its address in a saved register and grows the frame), and it differs only in
     `sltu $at` where the source gives `sltu $v0`, the same bool test as `f_203b5f60`;
   - an index from a pointer difference (`f_001d5440`): retail divides by `(p + 0xd0) -
     p` with a real `divu`. Written with a struct pointer (`(int)(b + 1) - (int)b`) the
     division is kept; matched in `src/ovl_1a2380/f_001d5440.c` with `(unsigned)((char*)(b + 1) - (char*)b)`;
   - destructors of classes with three vtable pointers (`f_00413380` and a dozen like
     it): `dtorgen2.py` builds them now (third base);
   - `addu` operand order (`f_002e7bd0`, matched since, `src/auto/ovl_1a2380.cpp`): swapping the sum in the source moves one of
     the two additions, not the other.
3. Recover real class layouts from the vtables, constructors and destructors in `src/gen`,
   and redraft with typed members instead of `FIELD()`.
4. Done: functions that use VU0 (`lqc2`, `vmul`, ...) are matched with inline assembly, see `docs/vu.md`.
5. Done: `f_00141160` is exact in `src/elf/f_00141160.cpp`; how its lock class is written is in `docs/lock.md`.
6. Swap matched functions into the recomp, so it keeps running as the test bed.
