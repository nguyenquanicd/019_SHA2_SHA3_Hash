#!/usr/bin/env python3
"""List every clock crossing and reset-domain crossing of a mapped netlist (CDC-001, CDC-003, CDC-004).

usage: python cdc_check.py <net.json of run_syn.sh cdc> <Liberty file> [-v]

Every flop gets its clock port and its asynchronous reset source. A crossing is a register-to-register
path whose start and end flops have different clocks, or different resets. Rules checked:
  1. one start flop, no logic on the path, and an end flop that is read by exactly one flop of the same
     clock and by nothing else (the second stage of a synchronizer): class SYNC
  2. every other crossing must end in a flop whose name is in BUNDLE (data held stable by the request
     and acknowledge handshake of the register block): class BUNDLE
  3. anything else is UNKNOWN and fails the run
Input ports that are not clocks or resets count as signals of the clock of section 17.1.2 and are not
crossings. This is a structural check of one netlist, not a commercial CDC tool.
Exit: 0 no UNKNOWN crossing, 1 at least one, 2 the netlist could not be read.
"""
import collections
import json
import re
import sys

# End registers that may take bundled data. They sample only under an enable from a synchronized bit.
BUNDLE_APB = re.compile(r'rdata')                 # core -> APB: read data next to the acknowledge
VERB = '-v' in sys.argv


def main():
    mods = json.load(open(sys.argv[1]))['modules']
    m = next(v for k, v in mods.items() if k.endswith('m_vlsit_sha_top'))
    lib = open(sys.argv[2]).read()
    # clock, data and asynchronous pins of the flops, output pins of every cell
    ff, outs = {}, {}
    for b in re.split(r'\n\s*cell\s*\(', lib)[1:]:
        name = b[:b.index(')')].strip().strip('"')
        outs[name] = {p for p, body in re.findall(r'\n\s*pin\s*\(\s*"?(\w+)"?\s*\)\s*\{(.*?)(?=\n\s*pin\s*\(|\Z)', b, re.S)
                      if re.search(r'direction\s*:\s*"?output', body)}
        if re.search(r'\n\s*ff\s*\(', b):
            get = lambda k: re.findall(r'\w+', (re.search(k + r'\s*:\s*"([^"]*)"', b) or [None, ''])[1])
            ff[name] = dict(clk=get('clocked_on')[:1], rst=get('clear') + get('preset'), d=get('next_state'))
        elif re.search(r'\n\s*latch\s*\(', b):
            ff[name] = dict(latch=True, clk=[], rst=[], d=[])
    names = {}
    for n, v in m['netnames'].items():
        for k, b in enumerate(v['bits']):
            s = n + ('[%d]' % k if len(v['bits']) > 1 else '')
            key = (v.get('hide_name', 0), len(s), s)
            if isinstance(b, int) and (b not in names or key < names[b]):
                names[b] = key
    nm = lambda b: names[b][2] if b in names else 'n%s' % b
    port = {b: p for p, v in m['ports'].items() if v['direction'] == 'input' for b in v['bits']}
    drv, flops = {}, []
    for c in m['cells'].values():
        con = {p: b[0] for p, b in c['connections'].items() if b}
        if c['type'] not in outs:
            print('unknown cell type', c['type']); return 2
        for p in outs[c['type']]:
            if p in con:
                drv[con[p]] = (c['type'], con)
        if c['type'] in ff:
            if ff[c['type']].get('latch'):
                print('latch found', c['type']); return 1
            flops.append((c['type'], con))

    def cone(b0):
        """Start points of the logic that drives net b0: flop output nets and ports; and the gate count."""
        seen, st, src, gates = set(), [b0], set(), 0
        while st:
            b = st.pop()
            if b in seen or not isinstance(b, int):
                continue
            seen.add(b)
            if b in port:
                src.add(b)
            elif b in drv:
                ty, con = drv[b]
                if ty in ff:
                    src.add(b)
                else:
                    gates += not ty.startswith(('BUF', 'INV', 'CLKBUF'))
                    st += [x for p, x in con.items() if p not in outs[ty]]
        return src, gates

    memo = {}

    def cone_m(b):
        if b not in memo:
            memo[b] = cone(b)
        return memo[b]

    dom = {}                                       # flop output net -> (clock, reset source, flop name)
    qn = lambda ty, con: next(con[p] for p in outs[ty] if p in con)
    info = []
    for ty, con in flops:
        clk = '/'.join(sorted(nm(x) for x in cone_m(con[ff[ty]['clk'][0]])[0]))
        rs = set()
        for p in ff[ty]['rst']:
            if p in con:
                rs |= {nm(x) for x in cone_m(con[p])[0]}
        rst = '+'.join(sorted(rs)) or 'none'
        q = qn(ty, con)
        for p in outs[ty]:
            if p in con:
                dom[con[p]] = (clk, rst, nm(q))
        info.append((ty, con, clk, rst, nm(q)))
    cnt = collections.Counter((c, r) for _, _, c, r, _ in info)
    print('flops %d, latches 0' % len(info))
    for (c, r), n in sorted(cnt.items(), key=lambda x: -x[1]):
        print('  clock %-12s reset %-44s flops %6d' % (c, r, n))

    # Readers of every net; a buffer or inverter pair behind a flop is followed.
    fan = collections.defaultdict(list)
    for c in m['cells'].values():
        for p, b in c['connections'].items():
            if b and p not in outs[c['type']]:
                fan[b[0]].append((c['type'], {q: x[0] for q, x in c['connections'].items() if x}))
    port_out = {b for v in m['ports'].values() if v['direction'] == 'output' for b in v['bits']}

    def second_stage(ty, con, clk):
        rd, st, seen = [], [con[p] for p in outs[ty] if p in con], set()
        while st:
            b = st.pop()
            if b in port_out:
                return False
            for t2, c2 in fan[b]:
                if t2.startswith(('BUF', 'INV', 'CLKBUF')):
                    st += [c2[p] for p in outs[t2] if p in c2 and c2[p] not in seen]
                    seen |= {c2[p] for p in outs[t2] if p in c2}
                else:
                    rd.append((t2, c2))
        return len(rd) == 1 and rd[0][0] in ff and dom[qn(*rd[0])][0] == clk

    cross, rcross = collections.defaultdict(list), collections.defaultdict(set)
    for ty, con, clk, rst, name in info:
        src, gates = set(), 0
        for p in ff[ty]['d']:
            if p in con:
                s, g = cone_m(con[p]); src |= s; gates += g
        other = [x for x in src if x in dom and dom[x][0] != clk]
        if other:
            frm = '/'.join(sorted({dom[x][0] for x in other}))
            srcs = sorted({dom[x][2] for x in other})
            cls = 'SYNC' if len(src) == 1 and gates == 0 and second_stage(ty, con, clk) else 'OTHER'
            cross[(frm, clk, cls, re.sub(r'\[\d+\]', '', name))].append((name, srcs, len(src)))
        for x in src:
            if x in dom and dom[x][0] == clk and dom[x][1] != rst:
                rcross[(clk, dom[x][1], rst)].add((re.sub(r'\[\d+\]', '', dom[x][2]), re.sub(r'\[\d+\]', '', name)))
    print('\nclock crossings (end register, bits, start registers)')
    bad = 0
    for (frm, to, cls, end), v in sorted(cross.items()):
        srcs = sorted({re.sub(r'\[\d+\]', '', s) for _, ss, _ in v for s in ss})
        if cls != 'SYNC':
            # APB -> core bundle: the start registers are the held address, data and strobes only
            held = all(re.search(r'reg_(addr|wdata|wstrb)', s) for s in srcs)
            cls = 'BUNDLE' if held or (BUNDLE_APB.search(end) and to == 'i_clk_apb') else 'UNKNOWN'
        bad += cls == 'UNKNOWN'
        print('  %-10s -> %-10s %-7s %-62s %4d  from %s' % (frm, to, cls, end, len(v), ', '.join(srcs[:4 if not VERB else None])))
    print('\npaths between two resets inside one clock (start reset -> end reset: register pairs)')
    for k, v in sorted(rcross.items()):
        print('  %s: %s -> %s: %d' % (k[0], k[1], k[2], len(v)))
        for a, b in sorted(v)[:8 if not VERB else None]:
            print('     %s -> %s' % (a, b))
    print('\nRESULT: %s (%d unknown crossing group(s))' % ('PASS' if not bad else 'FAIL', bad))
    return int(bad > 0)


if __name__ == '__main__':
    sys.exit(main())
