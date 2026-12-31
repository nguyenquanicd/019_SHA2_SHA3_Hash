"""Interaction matrices of the sequencer, AXI subordinate, FIFOs, digest selection, random bit source and CSR block.
The bins are measured in the simulation by sha_inter_cov.sv (IBIN lines of the suite log). An exclusion is written with the
clause of the specification that makes the combination impossible or illegal. Run: python block_bins.py LOG... lists open bins.
"""
import itertools
import re
import sys

CMDS = ['init', 'final', 'abort', 'clear']
CLS = ['sha256', 'sha512', 'keccak']
SEQ = ['assemble', 'queued', 'run']
BUR = ['write_open', 'read_open']
MOV = ['moving', 'stalled']
HS = ['hash', 'shake']
BOTH = ['inter_blk64', 'inter_blkm32']
MSK = ['inter_blkm32']
CSRS = ['inter_blk64', 'inter_blkm32', 'inter_csr_async']
OO = ['own', 'other']

# (block of the simulation, operations, states, relations, variants, suites)
MATRICES = [
    ('seq', CMDS + ['push', 'pop'], SEQ, OO, CLS, BOTH),
    ('seq', ['soft_reset'], SEQ, ['all'], CLS, BOTH),
    ('seq', ['seed'], SEQ, ['other'], CLS, MSK),
    ('seq', ['init'], ['sweep'], ['own'], CLS, BOTH),
    ('axi_sub', CMDS, BUR, OO, MOV, BOTH),
    ('axi_sub', ['soft_reset'], BUR, ['all'], MOV, BOTH),
    ('axi_sub', ['push'], ['read_open'], OO, MOV, BOTH),
    ('axi_sub', ['pop'], ['write_open'], OO, MOV, BOTH),
    ('in_fifo', ['push', 'pop', 'push_pop', 'clear'], ['empty', 'partial', 'full', 'clearing'], ['own'], ['any'], BOTH),
    ('in_fifo', ['push', 'pop', 'push_pop', 'clear'], ['partial', 'full'], ['other'], ['any'], BOTH),
    ('out_fifo', ['push', 'pop', 'push_pop', 'clear'], ['empty', 'partial', 'full', 'clearing'], ['own'], ['any'], BOTH),
    ('out_fifo', ['push', 'pop', 'push_pop', 'clear'], ['partial', 'full'], ['other'], ['any'], BOTH),
    ('outp', CMDS + ['pop'], ['pushing', 'blocked'], OO, HS, BOTH),
    ('outp', ['digest'], ['pushing', 'blocked'], OO, ['shake'], BOTH),
    ('outp', ['digest'], ['pushing'], ['other'], ['hash'], BOTH),
    # 32-bit words: the clear ends before the shortest block can end
    ('outp', ['digest'], ['clearing'], ['own'], HS, ['inter_blk64']),
    ('outp', ['soft_reset'], ['pushing', 'blocked'], ['all'], HS, BOTH),
    ('prng', ['seed', 'soft_reset', 'block_request'], ['unseeded', 'warming', 'ready', 'masking'], ['all'], ['any'], MSK),
    ('csr', CMDS + ['soft_reset'], ['command_alone', 'command_with_others'], ['all'], ['any'], BOTH),
    ('csr', ['irq_clear'], ['event_set', 'no_event'], ['all'], ['one', 'cdone'], BOTH),
]
OWNER = {'in_fifo': 'ctx_fifo', 'out_fifo': 'ctx_fifo'}          # both are instances of m_vlsit_sha_ctx_fifo


def excluded(b, o, s, r, v):
    if b == 'seq' and o == 'pop' and r == 'own':
        if v != 'keccak':
            return 'the digest of a hash exists only after the last block of its message (10.1), so no block of this context is left'
    if b == 'axi_sub' and o == 'pop' and r == 'own' and v == 'stalled':
        return 'words for a context that gives output are dropped at once with SLVERR (ERR-001); they never wait'
    if b in ('in_fifo', 'out_fifo') and r == 'own':
        if o in ('push', 'push_pop') and s == 'full':
            return 'a full FIFO takes no word (10.4)'
        if o in ('pop', 'push_pop') and s == 'empty':
            return 'an empty FIFO gives no word (10.4)'
        if o != 'clear' and s == 'clearing':
            return 'the FIFO is full and empty for its users while it is cleared (10.4, DEC-021)'
    if b == 'outp' and s == 'blocked' and v == 'hash':
        return 'the longest digest is 512 bits, 16 words of 32 bits, and the FIFO of 32 words is empty before it (10.1)'
    if b == 'outp' and o == 'pop' and r == 'own' and s == 'pushing' and v == 'hash':
        return 'the digest is read after sha_sts.ready, when all its words are in the FIFO (11.2 S09)'
    if b == 'outp' and o == 'digest' and r == 'own' and s != 'clearing':
        return 'the next SHAKE block is squeezed after all words of the block before are in the FIFO (OP-005, WF-009)'
    if b == 'outp' and o == 'digest' and s == 'pushing' and r == 'other' and v == 'hash':
        return ('the digest is pushed before the next block can end (10.4): beside one read of SHAKE output it needs at most 16 cycles '
                'with 64-bit words and 32 with 32-bit words, and the next block needs 26, or 50 in the masked core')
    if b == 'prng' and o == 'block_request' and s == 'unseeded':
        return 'a masked message is not opened without a seed, so no masked block exists before it (DEC-064)'
    return ''


def bins():
    for b, ops, sts, rels, vs, suites in MATRICES:
        for p in itertools.product(ops, sts, rels, vs):
            yield (b,) + p, suites, excluded(b, *p)


def read(path):
    """{(block, operation, state, relation, variant): (seen, checked)}"""
    return {m.group(1, 2, 3, 4, 5): (int(m.group(6)), int(m.group(7)))
            for m in re.finditer(r'^IBIN (\w+) (\w+) (\w+) (\w+) (\w+) (\d+) (\d+)', open(path, encoding='utf-8', errors='replace').read(), re.M)}


def main():
    total = 0
    for path in sys.argv[1:]:
        suite, got = re.split(r'[\\/]', path)[-1][:-4], read(path)
        want = [(k, why) for k, suites, why in bins() if suite in suites]
        opened = [k for k, why in want if not why and got.get(k, (0, 0))[1] == 0]
        wrong = [k for k, why in want if why and got.get(k, (0, 0))[0]]
        total += len(opened) + len(wrong)
        print('%s: %d bins, %d open, %d excluded, %d excluded but seen' % (suite, sum(not w for _, w in want), len(opened), sum(bool(w) for _, w in want), len(wrong)))
        for k in opened:
            print('  OPEN', ' '.join(k), 'seen', got.get(k, (0, 0))[0])
        for k in wrong:
            print('  EXCLUDED BUT SEEN', ' '.join(k), got[k])
    return 1 if total else 0


if __name__ == '__main__':
    sys.exit(main())
