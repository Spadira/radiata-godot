"""overrides.py -- the old port's hooks on game functions (radiata_overrides.cpp): which ones replace a function or write its memory"""
import re,bisect
s=open('ps2xRuntime/src/overrides/radiata_overrides.cpp',encoding='utf-8').read().replace('\r\n','\n')
s=re.sub(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\\n])*"|\'(?:\\.|[^\'\\\n])*\'',lambda m:re.sub(r'[^\n]',' ',m[0]),s,flags=re.S)
off=[0]
for l in s.split('\n'): off.append(off[-1]+len(l)+1)
A=[];W=[];n=0
for m in re.finditer(r'\bregisterFunction\(\s*(\w+)\s*,',s):
    i=s.index('(',m.start()); d=0; k=i
    while k<len(s):
        d+=(s[k]=='(')-(s[k]==')')
        if d==0: break
        k+=1
    b=s[i:k]; n+=1; ln=bisect.bisect(off,m.start())
    ret=re.findall(r'setReturn\w+\(ctx, *([^;]*)\);',b); own=len(re.findall(r'ctx->pc = getRegU32\(ctx, 31\)',b)); env=len(re.findall(r'getenv',b))
    wr=len(re.findall(r'memcpy\(\s*rdram|memset\(\s*rdram|WRITE\d+\(|\bwr\w*\(|rdram\[[^\]]*\] *=[^=]|setReg\w*\(',b))
    if own: A.append((m[1],ln,'returns',ret,'env' if env else '','writes %d'%wr if wr else ''))
    elif wr or ret: W.append((m[1],ln,wr,ret,'env' if env else ''))
print(n,'hooks'); print('replace the function:'); [print(' ',*a) for a in A]; print('call it but write memory or registers:'); [print(' ',*a) for a in W]
