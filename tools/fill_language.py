"""Adds lines in order to the phrases a language is missing. Usage: fill.py xx < lines"""
import re,sys
g=sys.argv[1];p=f'tools/languages/{g}.txt'
en=dict(l.split('|',1) for l in __import__('subprocess').run([sys.executable,'tools/make_languages.py','--list'],capture_output=True,text=True).stdout.splitlines())
d=dict(l.split('|',1) for l in open(p).read().splitlines() if '|' in l)
need=[k for k in en if not d.get(k)]
got=[l for l in open(f'/tmp/new_{g}.txt').read().splitlines() if l.strip()]
m=lambda s:sorted(re.findall(r'\{\w+\}',s))
bad=[(k,en[k][:40],v[:40]) for k,v in zip(need,got) if m(en[k])!=m(v) or en[k].count('\\n')!=v.count('\\n')]
print(g,len(need),'needed',len(got),'given','bad:',bad[:4])
if len(need)==len(got) and not bad:
    d.update(zip(need,got)); open(p,'w').write('\n'.join(f'{k}|{d[k]}' for k in sorted(d,key=int))+'\n'); print('  saved')
