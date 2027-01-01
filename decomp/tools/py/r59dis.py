"""R5900 disassembly: capstone for the MIPS III/IV core, hand decoding for what the
Emotion Engine adds (lq/sq, the MMI group, the COP2 VU0 macro instructions), which a
stock MIPS decoder misreads as SPECIAL3/MSA.

dis(code, addr) -> [(addr, word, mnemonic, operands)]
"""
import capstone, struct

_md = capstone.Cs(capstone.CS_ARCH_MIPS, capstone.CS_MODE_MIPS64 | capstone.CS_MODE_LITTLE_ENDIAN)
GPR = ('zero at v0 v1 a0 a1 a2 a3 t0 t1 t2 t3 t4 t5 t6 t7 '
       's0 s1 s2 s3 s4 s5 s6 s7 t8 t9 k0 k1 gp sp fp ra').split()

_MMI = {0x00: 'madd', 0x01: 'maddu', 0x04: 'plzcw', 0x10: 'mfhi1', 0x11: 'mthi1', 0x12: 'mflo1',
        0x13: 'mtlo1', 0x18: 'mult1', 0x19: 'multu1', 0x1a: 'div1', 0x1b: 'divu1',
        0x20: 'madd1', 0x21: 'maddu1', 0x30: 'pmfhl', 0x31: 'pmthl',
        0x34: 'psllh', 0x36: 'psrlh', 0x37: 'psrah', 0x3c: 'psllw', 0x3e: 'psrlw', 0x3f: 'psraw'}
_MMI0 = {0: 'paddw', 1: 'psubw', 2: 'pcgtw', 3: 'pmaxw', 4: 'paddh', 5: 'psubh', 6: 'pcgth',
         7: 'pmaxh', 8: 'paddb', 9: 'psubb', 10: 'pcgtb', 16: 'paddsw', 17: 'psubsw', 18: 'pextlw',
         19: 'ppacw', 20: 'paddsh', 21: 'psubsh', 22: 'pextlh', 23: 'ppach', 24: 'paddsb',
         25: 'psubsb', 26: 'pextlb', 27: 'ppacb', 30: 'pext5', 31: 'ppac5'}
_MMI1 = {1: 'pabsw', 2: 'pceqw', 3: 'pminw', 4: 'padsbh', 5: 'pabsh', 6: 'pceqh', 7: 'pminh',
         10: 'pceqb', 16: 'padduw', 17: 'psubuw', 18: 'pextuw', 20: 'padduh', 21: 'psubuh',
         22: 'pextuh', 24: 'paddub', 25: 'psubub', 26: 'pextub', 27: 'qfsrv'}
_MMI2 = {0: 'pmaddw', 2: 'psllvw', 3: 'psrlvw', 4: 'pmsubw', 8: 'pmfhi', 9: 'pmflo', 10: 'pinth',
         12: 'pmultw', 13: 'pdivw', 14: 'pcpyld', 16: 'pmaddh', 17: 'phmadh', 18: 'pand',
         19: 'pxor', 20: 'pmsubh', 21: 'phmsbh', 26: 'pexeh', 27: 'prevh', 28: 'pmulth',
         29: 'pdivbw', 30: 'pexew', 31: 'prot3w'}
_MMI3 = {0: 'pmadduw', 3: 'psravw', 8: 'pmthi', 9: 'pmtlo', 10: 'pinteh', 12: 'pmultuw',
         13: 'pdivuw', 14: 'pcpyud', 18: 'por', 19: 'pnor', 26: 'pexch', 27: 'pcpyh', 30: 'pexcw'}

_BC = 'xyzw'
_VU1 = {0x1c: 'vmulq', 0x1d: 'vmaxi', 0x1e: 'vmuli', 0x1f: 'vminii', 0x20: 'vaddq', 0x21: 'vmaddq',
        0x22: 'vaddi', 0x23: 'vmaddi', 0x24: 'vsubq', 0x25: 'vmsubq', 0x26: 'vsubi', 0x27: 'vmsubi',
        0x28: 'vadd', 0x29: 'vmadd', 0x2a: 'vmul', 0x2b: 'vmax', 0x2c: 'vsub', 0x2d: 'vmsub',
        0x2e: 'vopmsub', 0x2f: 'vmini', 0x30: 'viadd', 0x31: 'visub', 0x32: 'viaddi',
        0x34: 'viand', 0x35: 'vior', 0x38: 'vcallms', 0x39: 'vcallmsr'}
for _i, _n in enumerate(('vadd', 'vsub', 'vmadd', 'vmsub', 'vmax', 'vmini', 'vmul')):
    for _b in range(4):
        _VU1[_i * 4 + _b] = _n + _BC[_b]
_VU2 = {0x10: 'vitof0', 0x11: 'vitof4', 0x12: 'vitof12', 0x13: 'vitof15', 0x14: 'vftoi0',
        0x15: 'vftoi4', 0x16: 'vftoi12', 0x17: 'vftoi15', 0x1c: 'vmulaq', 0x1d: 'vabs',
        0x1e: 'vmulai', 0x1f: 'vclip', 0x20: 'vaddaq', 0x21: 'vmaddaq', 0x22: 'vaddai',
        0x23: 'vmaddai', 0x24: 'vsubaq', 0x25: 'vmsubaq', 0x26: 'vsubai', 0x27: 'vmsubai',
        0x28: 'vadda', 0x29: 'vmadda', 0x2a: 'vmula', 0x2c: 'vsuba', 0x2d: 'vmsuba',
        0x2e: 'vopmula', 0x2f: 'vnop', 0x30: 'vmove', 0x31: 'vmr32', 0x34: 'vlqi', 0x35: 'vsqi',
        0x36: 'vlqd', 0x37: 'vsqd', 0x38: 'vdiv', 0x39: 'vsqrt', 0x3a: 'vrsqrt', 0x3b: 'vwaitq',
        0x3c: 'vmtir', 0x3d: 'vmfir', 0x3e: 'vilwr', 0x3f: 'viswr', 0x40: 'vrnext', 0x41: 'vrget',
        0x42: 'vrinit', 0x43: 'vrxor'}
for _i, _n in enumerate(('vadda', 'vsuba', 'vmadda', 'vmsuba')):
    for _b in range(4):
        _VU2[_i * 4 + _b] = _n + _BC[_b]
for _b in range(4):
    _VU2[0x18 + _b] = 'vmula' + _BC[_b]

def _simm(op):
    v = op & 0xffff
    return v - 0x10000 if v & 0x8000 else v

def _ee(op):
    """(mnemonic, operands) for an EE-only encoding, or None."""
    top, rs, rt, rd, sa, fn = op >> 26, op >> 21 & 31, op >> 16 & 31, op >> 11 & 31, op >> 6 & 31, op & 63
    if top in (0x1e, 0x1f):
        s = _simm(op)
        off = ('-0x%x' % -s) if s < 0 else ('0x%x' % s if s > 9 else str(s))
        return ('lq', 'sq')[top - 0x1e], f'${GPR[rt]}, {off}(${GPR[rs]})'
    if top == 0x1c:
        sub = {8: _MMI0, 0x28: _MMI1, 9: _MMI2, 0x29: _MMI3}.get(fn)
        name = sub.get(sa) if sub is not None else _MMI.get(fn)
        if name is None:
            return 'mmi', '0x%08x' % op
        if name in ('mfhi1', 'mflo1'):
            return name, f'${GPR[rd]}'
        if name in ('mthi1', 'mtlo1'):
            return name, f'${GPR[rs]}'
        if name in ('div1', 'divu1'):
            return name, f'$zero, ${GPR[rs]}, ${GPR[rt]}'
        if fn >= 0x30 and sub is None:
            return name, f'${GPR[rd]}, ${GPR[rt]}, {sa}'
        return name, f'${GPR[rd]}, ${GPR[rs]}, ${GPR[rt]}'
    if top == 0x12:
        if not op & 0x2000000:
            name = {1: 'qmfc2', 2: 'cfc2', 5: 'qmtc2', 6: 'ctc2'}.get(rs)
            if name is None:
                return 'cop2', '0x%08x' % op
            return name, f'${GPR[rt]}, ' + (f'$vf{rd}' if name[0] == 'q' else f'$vi{rd}')
        dest = ''.join(c for c, bit in zip('xyzw', (8, 4, 2, 1)) if rs & bit)
        if fn >= 0x3c:
            name = _VU2.get(sa << 2 | fn & 3)
            ops = f'$vf{rd}, $vf{rt}'
        else:
            name = _VU1.get(fn)
            ops = f'$vf{sa}, $vf{rd}, $vf{rt}'
        if name is None:
            return 'cop2', '0x%08x' % op
        return name + ('.' + dest if dest else ''), ops
    return None

def dis(code, addr):
    out = []
    for o in range(0, len(code) - 3, 4):
        w = code[o:o + 4]
        op = struct.unpack('<I', w)[0]
        ee = _ee(op)
        if ee is None:
            i = next(_md.disasm(w, addr + o), None)
            ee = (i.mnemonic, i.op_str) if i is not None else ('.word', '0x%08x' % op)
        out.append((addr + o, op, ee[0], ee[1]))
    return out
