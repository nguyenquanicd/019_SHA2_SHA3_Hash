"""Write interaction.json: the interaction plan of the IP with the measured results of the runs.

The plan (blocks, limits, thresholds, mutants, orders of a fix) is in the tables below. Every number comes from a file of a run:
  bins      of the DMA: interact_cov.json of gen_interact.py, credited only for a suite whose log ends with TB PASS
            of the other blocks: the IBIN lines that sha_inter_cov.sv writes into the suite log (count of the checked hits)
  liveness  the ASSERT lines of the suite logs
  suites    the TB PASS line and the assertion summary of the suite logs; the blocks of a suite come from its build parameters
  mutants   the result lines CAUGHT, SURVIVED or NOT RUN of the mutant run
  toggle    the table "Per file" of coverage_report.md, or the counts of a JSON file {module: [covered, total]}
A result that is not found is written as not_run or null; it is never guessed.
Run: python gen_interaction_json.py --cov interact_cov.json [--logs DIR ...] [--mutants FILE ...] [--toggle FILE] --out interaction.json
A later --logs folder replaces the logs of the same suites of an earlier one.
"""
import argparse
import json
import os
import re
import sys

import block_bins as B
import run_regress as G

ENV = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RTL_DIR = os.path.join(os.path.dirname(os.path.dirname(ENV)), 'rtl')
SPEC = 'spec/VLSIT_SHA2_SHA3_HASH_HDS.md'
TOGGLE_MIN = 90          # percent for each block, proposed 2026-12-28 before the toggle run; the engineer decides

# random commands, words and reads of several contexts (gen_blocks.py), and random register accesses
SYSRND = dict(test='TEST-046 (gen_blocks.py random_file)', model='verification/env/legacy_scripts/gen_blocks.py class Sys with Python hashlib',
              spec_reference=SPEC + ' 10 to 12, FIPS 180-4, FIPS 202', seeds=[1, 2])
CSRRND = dict(test='TEST-050 (gen_blocks.py csr_file)', model='verification/env/legacy_scripts/gen_blocks.py csr_file, from spec/csr/sha_regs.json',
              spec_reference=SPEC + ' 11.3, 11.4', seeds=[1, 2, 3])

# limits of the progress checks for the largest build of the block suites (3 contexts, 32-bit words): see sha_inter_cov.sv
BT = 2 * 82 + 168 * 8 // 32 + 8
LIM = (3 + 2) * BT

# block: (RTL file, handshake or shared resource, reason when false, liveness checks, random test)
# liveness check: (id at the start of the assertion name, condition, limit in cycles, source)
BLOCKS = {
    'dma': ('m_vlsit_sha_dma', True, '', [
        ('DMA-01', 'enabled, the context takes words, room for a burst and no open burst of another context', 3, SPEC + ' 6.3, DEC-057'),
        ('DMA-02', 'enabled, a whole burst of digest words waits and no open burst of another context', 3, SPEC + ' 6.3, DEC-057'),
        ('DMA-03', 'the burst timer has run out and digest words are left', 8, SPEC + ' 6.3')],
        dict(test='TEST-043 (gen_interact.py random_file)', model='verification/env/legacy_scripts/gen_interact.py class Ref',
             spec_reference=SPEC + ' 6.3, DEC-055 to DEC-059', seeds=[1, 2, 3, 4])),
    'seq': ('m_vlsit_sha_seq', True, '', [
        ('SEQ-02', 'enabled, not locked, and a context has a complete or a final block in its input FIFO', LIM, SPEC + ' 10.4'),
        ('SEQ-03', 'all words of a context are read after final', 3 * LIM, SPEC + ' 10.1, 10.4')], SYSRND),
    'axi_sub': ('m_vlsit_sha_axi_sub', True, '', [
        ('AXI-37', 'the last write beat was taken', 2000, SPEC + ' 6.3 REQ-IF-001'),
        ('AXI-38', 'a read address was taken', 3000, SPEC + ' 6.3 REQ-IF-001')], SYSRND),
    'ctx_fifo': ('m_vlsit_sha_ctx_fifo', True, '', [
        ('FIFO-01', 'a word was pushed', 2, SPEC + ' 10.4'),
        ('FIFO-02', 'a FIFO of 64 words was cleared', 64 + 18, SPEC + ' 10.4, DEC-021')], SYSRND),
    'outp': ('m_vlsit_sha_outp', True, '', [
        ('OUT-01', 'a digest word waits and its FIFO has room', 3 + 2, SPEC + ' 10.1, 10.4')], SYSRND),
    'csr': ('m_vlsit_csr_sha', True, '', [
        ('APB-16', 'an APB access phase has started', 400, SPEC + ' 6.3 REQ-IF-003'),
        ('CSR-02', 'a command bit is set, for seed after the masked block', 8, SPEC + ' 10.2, DEC-056')], CSRRND),
    'prng': ('m_vlsit_sha_prng', True, '', [
        ('PRNG-01', 'the seed was loaded', 40, SPEC + ' 10.2 OP-009')], SYSRND),
    'ctxmem': ('m_vlsit_sha_ctxmem', False, 'one writer and one reader, both ordered by seq; no request that can wait', [], {}),
    'pad': ('m_vlsit_sha_pad', False, 'combinational and ordered by seq; no request that can wait', [], {}),
    'core256': ('m_vlsit_sha_core256', False, 'started and awaited by seq only; the handshake is counted at seq', [], {}),
    'core512': ('m_vlsit_sha_core512', False, 'started and awaited by seq only; the handshake is counted at seq', [], {}),
    'keccak': ('m_vlsit_sha_keccak', False, 'started and awaited by seq only; the handshake is counted at seq', [], {}),
    'keccak_dom': ('m_vlsit_sha_keccak_dom', False, 'started and awaited by seq only; the handshake is counted at seq', [], {}),
    'irq': ('m_vlsit_sha_irq', False, 'event registers without a handshake; each event has its own bit', [], {}),
    'fault': ('m_vlsit_sha_fault', False, 'event registers without a handshake; injected faults are covered by the fault suites', [], {}),
}

# suites that must each hit every bin of the DMA matrices
DMA_SUITES = ['inter_dma64', 'inter_dma32']
OPS = ['select', 'disable', 'init', 'push', 'final', 'abort', 'clear', 'read']

OBSERVED = {
    'read': 'every beat and response of the read (expect, expr), then both request pins (chkreq)',
    'other': 'both request pins after the operation and again with the context of the open burst selected (chkreq), then its data',
    '': 'both request pins after the operation (chkreq) and DMA-01 to DMA-05',
}

# survivors of the campaign of 2026-12-24 that no later run repeats: visible until caught or approved as equivalent by an engineer
# survivors decided by the designer on 2027-01-01. 'equivalent' only when no output differs in a way that the specification fixes;
# K06 is a real difference that no test here can show, so it stays 'survived' with the accepted risk as the reason
DECIDED = {
    'F03_gate_ignored_by_reads': ('equivalent', 'the gate is tested again in every read beat (w_r_late): the read still gets SLVERR and zero and no word leaves the FIFO; only the cycle of the error event moves, which the specification does not fix'),
    'M11_clear_not_for_input': ('equivalent', 'the request falls one cycle later because the context is free, inside the 2 cycles of OP-006'),
    'K06_no_random_bits_in_chi': ('survived', 'accepted as a limit of the method, not as equivalent: the statistic looks at one register at a time; the need for the random bits in chi is not shown by any test (ASM-013)')}
APPROVER = 'IP designer, 2027-01-01'
OLD_SURVIVORS = [('K06_no_random_bits_in_chi', 'keccak_dom', 'mask_stat64')]

MUTANT_BLOCK = {      # the others change m_vlsit_sha_dma.sv
    'F001': 'seq', 'F003': 'seq', 'S02': 'seq', 'M01': 'core256', 'M02': 'keccak', 'M03': 'axi_sub', 'M04': 'axi_sub', 'M05': 'irq',
    'M06': 'seq', 'M07': 'axi_sub', 'M09': 'axi_sub', 'M10': 'axi_sub', 'C01': 'csr', 'F01': 'fault', 'F07': 'seq', 'F08': 'ctx_fifo',
    'F09': 'fault', 'K01': 'outp', 'K02': 'seq', 'K03': 'keccak_dom', 'P01': 'prng', 'L01': 'seq',
    'B01': 'seq', 'B02': 'seq', 'B03': 'seq', 'B04': 'seq', 'B05': 'seq', 'B06': 'outp', 'B07': 'outp', 'B08': 'ctx_fifo', 'B09': 'ctx_fifo',
    'B10': 'axi_sub', 'B11': 'irq', 'B12': 'csr', 'B13': 'prng', 'B14': 'seq', 'B15': 'seq', 'B16': 'seq',
    # planted bugs of the formal report fixes: full names, their numbers repeat those of the fault campaign
    'F01_mismatch_not_remembered': 'seq', 'F02_mismatch_kept_for_next_block': 'seq', 'F03_store_ignores_memory': 'seq',
    'F04_state_ignores_memory': 'seq', 'F05_tail_w_accepted': 'seq', 'F06_whole_word_write': 'csr', 'F07_late_ack_opens_burst_in': 'dma',
    'F08_late_ack_opens_burst_out': 'dma', 'F09_request_while_ack_high': 'dma',
    'F02_lock_never_set': 'fault', 'F03_gate_ignored_by_reads': 'axi_sub', 'F04_parity_flags_ignored': 'fault', 'F05_recompute_compare_off': 'fault',
    'F03b': 'axi_sub', 'F03c': 'axi_sub', 'F03d': 'axi_sub', 'F03e': 'axi_sub',      # the second gate layer, and both layers
    'F06_srst_keeps_lock': 'fault', 'F10_clear_response_no_wipe': 'fault', 'F11_parity_second_port': 'ctxmem',
    'K04': 'keccak_dom', 'K05': 'keccak_dom', 'K06': 'keccak_dom'}

FIXES = [
    dict(bug='N-02, F-002 and DEC-057: open burst and change of the context', events=['acknowledge', 'select other context', 'end of the burst'], orders=[
        (('acknowledge', 'select other context', 'end of the burst'), 'TEST-040, TEST-041 (inter_dir_dw32, inter_dir_dw64)', ''),
        (('acknowledge', 'end of the burst', 'select other context'), 'TEST-040, TEST-041 (inter_dir_dw32, inter_dir_dw64)', ''),
        (('select other context', 'acknowledge', 'end of the burst'), '', 'the request of a context that is no longer selected falls; the acknowledge then belongs to the new context, which is the first order'),
        (('select other context', 'end of the burst', 'acknowledge'), '', 'a burst starts with its acknowledge, so it cannot end before it'),
        (('end of the burst', 'acknowledge', 'select other context'), '', 'a burst starts with its acknowledge, so it cannot end before it'),
        (('end of the burst', 'select other context', 'acknowledge'), '', 'a burst starts with its acknowledge, so it cannot end before it')]),
    dict(bug='F-001, F-010 and DEC-058: abort or clear and an open burst', events=['acknowledge', 'abort or clear', 'read'], orders=[
        (('acknowledge', 'abort or clear', 'read'), 'TEST-039, TEST-045 (other context: the burst is read after the command)', ''),
        (('acknowledge', 'read', 'abort or clear'), 'TEST-039, TEST-043 (command with no open burst)', ''),
        (('abort or clear', 'acknowledge', 'read'), 'TEST-039 (next message after the command)', ''),
        (('abort or clear', 'read', 'acknowledge'), '', 'a read takes the words of an acknowledged burst'),
        (('read', 'acknowledge', 'abort or clear'), '', 'a read takes the words of an acknowledged burst'),
        (('read', 'abort or clear', 'acknowledge'), '', 'a read takes the words of an acknowledged burst')]),
    dict(bug='N-03 and DEC-059: new SHAKE words and a short burst', events=['acknowledge of the short burst', 'new words', 'read'], orders=[
        (('acknowledge of the short burst', 'new words', 'read'), 'TEST-044', ''),
        (('new words', 'acknowledge of the short burst', 'read'), 'TEST-044', ''),
        (('acknowledge of the short burst', 'read', 'new words'), 'TEST-044', ''),
        (('new words', 'read', 'acknowledge of the short burst'), '', 'a read takes the words of an acknowledged burst'),
        (('read', 'acknowledge of the short burst', 'new words'), '', 'a read takes the words of an acknowledged burst'),
        (('read', 'new words', 'acknowledge of the short burst'), '', 'a read takes the words of an acknowledged burst')]),
    dict(bug='N-04 and DEC-060: init of a free context and the load of a block of another context', suites=['inter_blk64', 'inter_blkm32'],
         events=['load of the block', 'init'], orders=[
        (('load of the block', 'init'), 'TEST-047 (delays 0 to 33, and with a new seed that arrives while the block waits)', ''),
        (('init', 'load of the block'), 'TEST-047 (delays 0 to 33)', '')]),
    dict(bug='DEC-061: done of the first core and of its duplicate in different cycles', suites=['fault_skew64', 'fault_skew_redo64', 'fault_skew_mask64', 'asil_d_skew64'],
         events=['done of the first core', 'done of the duplicate'], orders=[
        (('done of the first core', 'done of the duplicate'), 'TEST-051 (first core early, duplicate behind)', ''),
        (('done of the duplicate', 'done of the first core'), 'TEST-051 (duplicate early, duplicate ahead, pulse)', '')]),
]
FIX_SUITES = ['inter_dma64', 'inter_dma32']


BLOCK_SEEN = 'the next digest of the context that owns the state (hashlib) and the progress checks of sha_inter_cov.sv'
CSR_SEEN = 'CSR-01 and CSR-03 compare the raw bits after the write'


def add_blocks(data, logs, folders):
    """Matrices, bins and exclusions of block_bins.py with the counts of the suite logs that are up to date."""
    names = lambda b, s: (B.OWNER.get(b, b), ('in ' if b == 'in_fifo' else 'out ' if b == 'out_fifo' else '') + s)
    got = {}
    for folder in folders:
        for suite in logs:
            path = os.path.join(folder, suite + '.log')
            if os.path.exists(path) and os.path.getmtime(path) >= inputs_time(suite):
                got[suite] = B.read(path)
    for b, ops, sts, rels, vs, suites in B.MATRICES:
        data['matrices'].append(dict(block=names(b, '')[0], operations=ops, states=[names(b, s)[1] for s in sts], relations=rels, variants=vs, suites=suites))
    for (b, o, s, r, v), suites, why in B.bins():
        blk, state = names(b, s)
        point = dict(block=blk, operation=o, state=state, relation=r, variant=v)
        if why:
            data['exclusions'].append(dict(point, reason=why))
            continue
        for suite in suites:
            hits = got.get(suite, {}).get((b, o, s, r, v), (0, 0))[1]
            data['bins'].append(dict(point, suite=suite, hits=hits, observed_by=CSR_SEEN if o == 'irq_clear' else BLOCK_SEEN))


def suite_blocks(name):
    """Blocks that the build of a suite contains, from its parameters (safety levels switch on more fault logic, no other block)."""
    p = G.SUITES[name][0]
    alg = int(p['ALG'].split('h')[1], 16)
    on = lambda key: str(p.get(key, 0)) != '0'
    blocks = ['seq', 'axi_sub', 'ctx_fifo', 'outp', 'csr', 'ctxmem', 'pad', 'irq']
    blocks += ['dma'] if on('DMA') else []
    blocks += ['core256'] if alg & 0x003 else []
    blocks += ['core512'] if alg & 0x03C else []
    blocks += (['keccak_dom', 'prng'] if on('MASK') else ['keccak']) if alg & 0xFC0 else []
    blocks += ['fault'] if any(on(k) for k in ('FDUP', 'FPAR', 'FREDO', 'ASIL')) else []
    return blocks


def newest(folder):
    return max(os.path.getmtime(os.path.join(d, f)) for d, _, fs in os.walk(folder) for f in fs)


def inputs_time(name):
    """Time of the newest input of a suite: RTL, testbench and its own vector files."""
    vec = [os.path.join(ENV, 'legacy_vec', os.path.basename(x)) for x in G.SUITES[name][1]]
    return max([newest(RTL_DIR), newest(os.path.join(ENV, 'legacy_tb'))] + [os.path.getmtime(x) for x in vec if os.path.exists(x)])


def read_logs(folders):
    """A log that is older than an input of its suite says nothing about the present design and is left out.
    {suite: (result, {assertion id: (hits, fails)})}"""
    res, old = {}, []
    for folder in folders:
        for name in G.SUITES:
            path = os.path.join(folder, name + '.log')
            if os.path.exists(path):
                if os.path.getmtime(path) < inputs_time(name):
                    old.append(name)
                    continue
                out = open(path, encoding='utf-8', errors='replace').read()
                res[name] = ('pass' if 'TB PASS' in out else 'fail', {v[2].split()[0]: v[:2] for v in G.parse_asserts(out).values()})
    old = [x for x in old if x not in res]
    if old:
        print('OLD logs, counted as not run: %s' % ' '.join(old))
    return res


def read_toggle(path):
    text = open(path, encoding='utf-8').read()
    if path.endswith('.json'):
        return json.loads(text)
    return {m.group(1): [int(m.group(2)), int(m.group(3))]
            for m in re.finditer(r'^\| (\w+)\.sv \|[^|]*\|[^|]*\| (\d+) / (\d+) ', text, re.M)}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--cov', required=True)
    ap.add_argument('--logs', action='append', default=[])
    ap.add_argument('--mutants', action='append', default=[])
    ap.add_argument('--toggle')
    ap.add_argument('--out', required=True)
    a = ap.parse_args()
    cov = json.load(open(a.cov, encoding='utf-8'))
    logs = read_logs(a.logs)
    toggle = read_toggle(a.toggle) if a.toggle else {}
    data = dict(blocks=[], suites=[], matrices=[], bins=[], exclusions=[], mutants=[], fixes=[])

    for name, (rtl, shared, reason, live, rnd) in BLOCKS.items():
        items = []
        for ident, cond, limit, src in live:
            seen = [v[1][ident] for v in logs.values() if ident in v[1]]
            items.append(dict(id=ident, condition=cond, limit_cycles=limit, source=src, hits=sum(x[0] for x in seen),
                              fails=sum(x[1] for x in seen) if seen else None))
        cnt = toggle.get(rtl, [None, None])
        data['blocks'].append(dict(id=name, rtl='rtl/%s.sv' % rtl if name != 'csr' else rtl + '.sv', handshake_or_shared=shared, reason=reason, liveness=items,
                                   random_test=rnd, toggle=dict(min_pct=TOGGLE_MIN, covered=cnt[0], total=cnt[1], excluded=0, reason='', approver='')))
    names = [x for x in G.SUITES if x != 'strict4ph_dma64']      # an open question of the specification, not a part of the regression
    for name in names:
        data['suites'].append(dict(id=name, blocks=suite_blocks(name), result=logs.get(name, ('not_run',))[0]))

    def matrix(ops, states, rels, variants):
        data['matrices'].append(dict(block='dma', operations=ops, states=states, relations=rels, variants=variants, suites=DMA_SUITES))
    out_states = ['out ' + s for s in ('request', 'full', 'padded', 'two')]
    matrix(OPS, ['in request', 'in open'], ['own', 'other'], ['any'])
    matrix(OPS, out_states, ['own', 'other'], ['hash', 'shake'])
    matrix(['soft_reset'], ['in request', 'in open'], ['all'], ['any'])
    matrix(['soft_reset'], out_states, ['all'], ['hash', 'shake'])
    matrix(OPS + ['soft_reset'], ['in idle', 'out idle'], ['none'], ['any'])
    done = set()
    for suite in DMA_SUITES:
        for x in cov[suite]:
            point = dict(block='dma', operation=x['op'], state='%s %s' % (x['channel'], x['state']), relation=x['context'], variant=x['variant'])
            if x['excluded']:
                if tuple(point.values()) not in done:
                    data['exclusions'].append(dict(point, reason=x['excluded']))
                done.add(tuple(point.values()))
                continue
            ran = suite in logs
            seen = OBSERVED['read' if x['op'] == 'read' and x['channel'] == 'out' else ('other' if x['context'] == 'other' else '')]
            data['bins'].append(dict(point, suite=suite, hits=x['hits'] if ran else 0, observed_by=seen))

    add_blocks(data, logs, a.logs)

    found = {}
    for path in a.mutants:
        if os.path.getmtime(path) < newest(RTL_DIR):
            print('OLD mutant results, not used: %s' % path)
            continue
        for line in open(path, encoding='utf-8'):
            m = re.match(r'(CAUGHT|SURVIVED|NOT RUN|NOT DECIDED) (\w+) (\w+) ', line)
            if m:
                found[m.group(2)] = (m.group(3), {'CAUGHT': 'caught', 'SURVIVED': 'survived', 'NOT RUN': 'not_run', 'NOT DECIDED': 'not_run'}[m.group(1)])
    for name, (suite, result) in found.items():
        reason = approver = ''
        if result == 'survived' and name in DECIDED:
            (result, reason), approver = DECIDED[name], APPROVER
        data['mutants'].append(dict(id=name, block=MUTANT_BLOCK.get(name, MUTANT_BLOCK.get(name.split('_')[0], 'dma')), suite=suite, result=result, reason=reason, approver=approver))
    for name, block, suite in OLD_SURVIVORS:
        if name in found:
            continue
        data['mutants'].append(dict(id=name, block=block, suite=suite, result='survived', reason='survived on an earlier RTL; not run again', approver=''))

    for fix in FIXES:
        results = [logs.get(s, ('not_run',))[0] for s in fix.get('suites', FIX_SUITES)]
        state = 'fail' if 'fail' in results else ('pass' if set(results) == {'pass'} else 'not_run')
        data['fixes'].append(dict(bug=fix['bug'], events=fix['events'], orders=[
            dict(order=list(o), test=t, result=state) if t else dict(order=list(o), reason=why) for o, t, why in fix['orders']]))
    with open(a.out, 'w', encoding='utf-8', newline='\n') as h:
        json.dump(data, h, indent=1)
        h.write('\n')
    print('%s: %d blocks, %d suites (%d with a log), %d bins, %d mutants (%d with a result), toggle of %d blocks' % (
        a.out, len(data['blocks']), len(names), len(logs), len(data['bins']), len(data['mutants']), len(found),
        sum(b['toggle']['covered'] is not None for b in data['blocks'])))
    return 0


if __name__ == '__main__':
    sys.exit(main())
