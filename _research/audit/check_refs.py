import re, os, glob, sys
root = sys.argv[1]
specs = {}
for f in glob.glob(os.path.join(root, 'spec', '*.md')):
    n = os.path.basename(f)[:2]
    txt = open(f, encoding='utf-8').read()
    heads = set()
    for m in re.finditer(r'^#{2,4}\s+(?:[A-Z]?\d+(?:\.\d+)*|P2-\d+|§?\d+)', txt, re.M):
        h = m.group(0).lstrip('#').strip().lstrip('§')
        heads.add(h)
    # also headings like "## 2. Foo" -> "2", "### 2.5 Foo" -> "2.5"
    nums = set()
    for m in re.finditer(r'^#{2,4}\s+(\d+(?:\.\d+)*)\.?\s', txt, re.M):
        nums.add(m.group(1))
    for m in re.finditer(r'^#{2,4}\s+(P2-\d+)', txt, re.M):
        nums.add(m.group(1))
    specs[n] = (os.path.basename(f), nums)
bad = []
files = glob.glob(os.path.join(root, '**', '*.md'), recursive=True)
pat = re.compile(r'spec/(\d{2})(?:[-a-z0-9]*)(?:\.md)?`?\s*(?:§\s*([0-9]+(?:\.[0-9]+)*|P2-\d+))?')
for f in files:
    if '/_research/' in f: continue
    for i, line in enumerate(open(f, encoding='utf-8'), 1):
        for m in pat.finditer(line):
            n, sec = m.group(1), m.group(2)
            if n not in specs:
                bad.append(f'{os.path.relpath(f,root)}:{i}: spec/{n} does not exist'); continue
            if sec:
                fname, nums = specs[n]
                top = sec
                if sec not in nums and sec.split('.')[0] not in nums:
                    bad.append(f'{os.path.relpath(f,root)}:{i}: spec/{n} §{sec} not found in {fname}')
                elif sec not in nums and '.' in sec:
                    bad.append(f'{os.path.relpath(f,root)}:{i}: spec/{n} §{sec} (subsection) not found; top §{sec.split(".")[0]} exists in {fname}')
print('\n'.join(bad) if bad else 'NO BROKEN REFS')
print('total issues', len(bad))
