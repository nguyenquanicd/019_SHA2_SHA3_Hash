"""Interaction tests of the sequencer, the AXI subordinate, the FIFOs, the digest selection, the random bit source and the CSR
block (TEST-046 to TEST-050). The model below is written from sections 6.3, 10 to 12 of the specification: it keeps the message
bytes of every context and takes the digests from hashlib; the RTL is not read. The testbench module sha_inter_cov.sv measures
in the simulation which operation met which state, and counts it only when a later digest of the context of that state is right.
Run: python gen_blocks.py
"""
import json
import os
import random
import sys

import vec_lib as V
from gen_directed import T, CTRL, CMD, LEN, DMAC, SEC, RAW, EN, INJ, ISTS, INIT, FINAL, ABORT, CLEAR, SRST
from gen_mask import seed_cmd, SEED

OUT = os.path.join(V.VER, 'vec')
CFG, OVF = 1 << 19, 1 << 16
OUTD, IND = 32, 64


def pattern(i, wb, seed=7):
    """Word i of the background write bursts of the testbench (f_pat)."""
    return b''.join(((i * 0x9E3779B1 + j * 0x85EBCA6B + seed) & 0xFFFFFFFF).to_bytes(4, 'little') for j in range(wb // 4))


class Sys:
    def __init__(self, dw, ctxn, seed, masked):
        self.v, self.rng = T(dw), random.Random(seed)
        self.wb, self.n, self.masked, self.k = dw // 8, ctxn, masked, 0
        self.st = ['free'] * ctxn          # free, abs (takes words), rdy (final given)
        self.code, self.msg, self.pos, self.mk = [1] * ctxn, [b''] * ctxn, [0] * ctxn, [0] * ctxn
        self.cur, self.en = 0, 1
        self.v.add('rstb 6')
        self.v.add('static 0 1')
        self.reseed()

    # ---- helpers ---------------------------------------------------------------------------------------------------
    def reseed(self):
        if self.masked:
            seed_cmd(self.v, self.rng)

    def tag(self, s):
        self.k += 1
        self.v.add('tag B%d_%s' % (self.k, s))

    def sel(self, c, en=1):
        self.v.add('apbw %03x %08x' % (CTRL, en | (self.code[c] << 8) | (c << 16) | (self.mk[c] << 24)))
        self.cur, self.en = c, en

    def wait(self, k):
        if k:
            self.v.add('wait %d' % k)

    def rejected(self, what):
        self.tag('%s_rejected_with_the_configuration_event' % what)
        self.wait(6)
        self.v.add('chka %03x %08x %08x' % (RAW, CFG, CFG))
        self.v.add('apbw %03x %08x' % (RAW, CFG))

    def pick(self, code=None, mask=None):
        code = code or self.rng.choice((1, 3, 9, 12))
        m = int(self.masked and code >= 8 and (self.rng.random() < 0.8 if mask is None else mask))
        return code, m

    # ---- operations ------------------------------------------------------------------------------------------------
    def init(self, c, code=None, combo=0, mask=None, quick=0):
        """init alone, or in one register write with abort or clear: they run in the order of DEC-023."""
        legal = self.st[c] == 'free' or combo
        old = (self.code[c], self.mk[c])
        if self.st[c] == 'free' and not combo and not quick:
            self.sel(c, self.en)
            self.v.add('poll 060 f00 0 2000')
        if not quick:                                    # quick: the control register holds the algorithm already
            self.code[c], self.mk[c] = self.pick(code, mask)
            self.sel(c, self.en)
        self.v.cmd(INIT | combo)
        if legal:
            self.v.add('poll 060 f00 100 2000')
            self.st[c], self.msg[c], self.pos[c] = 'abs', b'', 0
        else:
            self.code[c], self.mk[c] = old
            self.rejected('init')

    def push(self, c, n):
        ws = [V.rnd_msg(self.rng, self.wb) for _ in range(n)]
        self.v.add('axiw %d %d %s' % (c, n, ' '.join(self.v.hx(int.from_bytes(w, 'little')) for w in ws)))
        self.msg[c] += b''.join(ws)

    def final(self, c, sel=1, tail=None):
        if sel:
            self.sel(c, self.en)
        if self.st[c] != 'abs':
            self.v.cmd(FINAL)
            self.rejected('final')
            return
        t = self.rng.randrange(self.wb) if tail is None else tail
        t = t if self.msg[c] else 0
        self.v.add('apbw %03x %x' % (LEN, t))
        self.v.cmd(FINAL)
        if t:
            self.msg[c] = self.msg[c][:len(self.msg[c]) - self.wb + t]
        self.st[c] = 'rdy'

    def drop(self, c):
        self.st[c], self.msg[c], self.pos[c] = 'free', b'', 0

    def kill(self, c, cmd, sel=1):
        if sel and cmd != SRST:
            self.sel(c, self.en)
        self.v.cmd(cmd)
        if cmd == SRST:
            for k in range(self.n):
                self.drop(k)
        else:
            self.drop(c)

    def words(self, c):
        """Digest words that are not read yet; an open output of SHAKE has no end."""
        d = V.digest(self.code[c], self.msg[c], self.pos[c] + 300 * self.wb if self.code[c] == 12 else 0)
        return d[self.pos[c]:]

    def expect(self, c, d):
        nw = (len(d) + self.wb - 1) // self.wb
        self.v.add('expr 0')
        self.v.add('expect %d %d %s' % (len(d), nw, ' '.join(self.v.hx(w) for w in V.words(d, self.wb))))
        self.pos[c] += len(d)
        if self.code[c] != 12:
            self.drop(c)

    def level(self, c, n):
        self.sel(c, self.en)
        self.v.add('poll 060 4 4 200000')
        self.v.add('waitlvl %d 200000' % n)

    def read(self, c, n=None, pieces=1):
        """All words of a hash, or n words of SHAKE."""
        d = self.words(c)
        if self.code[c] == 12:
            d = d[:(n or self.rng.randint(1, OUTD)) * self.wb]
        nw = (len(d) + self.wb - 1) // self.wb
        self.tag('digest_of_context_%d' % c)
        self.level(c, nw)
        self.v.add('rclr')
        cut = self.rng.randint(1, nw) if pieces > 1 else nw
        self.v.add('axir %d %d' % (c, cut))
        if nw > cut:
            self.v.add('axir %d %d' % (c, nw - cut))
        self.expect(c, d)

    def message(self, c, code=None, nw=None, mask=None, final=1):
        if self.st[c] != 'free':
            self.init(c, code, ABORT, mask)
        else:
            self.init(c, code, 0, mask)
        if nw is None:
            nw = self.rng.randint(1, 60)
        if nw:
            self.push(c, nw)
        if final:
            self.final(c)

    def drain(self, c):
        """End the message of a context with its digest checked, so that what was seen before is judged."""
        if self.st[c] == 'free':
            self.message(c, nw=self.rng.randint(0, 6))
        if self.st[c] == 'abs':
            self.final(c)
        self.read(c)
        if self.code[c] == 12:
            self.kill(c, ABORT)

    def drain_all(self):
        for c in range(self.n):
            self.drain(c)

    def finish(self):
        self.drain_all()
        self.wait(200)
        self.v.chk(RAW, CFG | (1 << 17), 0, 'B_no_configuration_and_no_underflow_event')
        self.v.add('end')
        return self.v


CMDS = {'abort': ABORT, 'clear': CLEAR, 'soft_reset': SRST}


def command(s, op, c):
    """One command on the context that is selected already."""
    if op == 'init':
        if s.st[c] == 'free':
            s.init(c, quick=1)
        else:
            s.v.cmd(INIT)
            s.rejected('init')
    elif op == 'final':
        s.final(c, sel=0)
    else:
        s.kill(c, CMDS[op], sel=0)
        if op == 'soft_reset':
            s.reseed()


def random_file(dw, ctxn, seed, steps, masked):
    """TEST-046: random commands, words and reads in two to four contexts while blocks run; the checks are the digests."""
    s = Sys(dw, ctxn, seed, masked)
    rng = s.rng
    for i in range(steps):
        c, x = rng.randrange(ctxn), rng.random()
        s.wait(rng.choice((0, 0, 0, 1, 2, 3, 5, 9, rng.randint(0, 90))))
        if x < 0.30:
            if s.st[c] == 'abs':
                s.push(c, rng.choice((1, 2, 5, 9, 17, 18, 40, 64)))
            elif s.st[c] == 'free':
                s.init(c)
            else:
                s.read(c, pieces=rng.randint(1, 2))
        elif x < 0.42:
            s.init(c, combo=rng.choice((0, 0, ABORT, CLEAR)))
        elif x < 0.56:
            s.final(c)
        elif x < 0.62:
            s.kill(c, ABORT)
            if rng.random() < 0.3:
                s.kill(c, rng.choice((ABORT, CLEAR)), sel=0)         # while the FIFOs are still being cleared
        elif x < 0.67:
            s.kill(c, CLEAR)
        elif x < 0.68:
            s.kill(c, SRST)
            s.reseed()
        elif x < 0.72 and masked:
            for k in range(8):
                s.v.add('apbw %03x %08x' % (0x20 + 4 * k, rng.getrandbits(32)))
            s.v.cmd(SEED)
            s.v.add('poll %03x 20 0 400' % CMD)
        else:
            ready = [k for k in range(ctxn) if s.st[k] == 'rdy']
            if ready:
                s.read(rng.choice(ready), pieces=rng.randint(1, 2))
            else:
                s.message(c)
    return s.finish()


def directed_file(dw, ctxn, masked):
    """TEST-047 (sequencer), TEST-048 (AXI), TEST-049 (FIFO and digest selection): the states are set up, then one operation."""
    s = Sys(dw, ctxn, 21, masked)
    rng, v = s.rng, s.v
    classes = (1, 3, 9)
    # TEST-047: a long message keeps the assembly, the slot and the core busy. The command trig waits until the wanted state of
    # context 0 begins; the operation comes some cycles later, because an APB write takes a few cycles.
    for code, mk in [(c, 1) for c in classes] + [(9, 0)] * masked:            # an unmasked block does not hold a seed command
        for st in (0, 1, 2):
            for op in ('seed',) if not mk else ('init', 'final', 'abort', 'clear', 'soft_reset', 'push', 'read') + (('seed',) if masked else ()):
                for rel in (0, 1):
                    if (op in ('soft_reset', 'seed') and rel) or (op == 'read' and rel == 0):
                        continue
                    for dly in ((0, 3) if op in CMDS else (0,)):
                        if op == 'read':
                            s.message(1, 12, 2)
                            s.level(1, 20)
                        elif op == 'init' and rel:
                            if s.st[1] != 'free':
                                s.kill(1, ABORT)
                        else:
                            s.message(1, 1, 3, final=0)
                        s.message(0, code, 0, mk, final=0)
                        s.sel(0, 0)
                        s.push(0, 64)
                        if op == 'seed':
                            for k in range(8):
                                v.add('apbw %03x %08x' % (0x20 + 4 * k, rng.getrandbits(32)))
                        s.sel(rel, 1)
                        s.push(0, 40)
                        s.tag('%s_context_%d_state_%d_delay_%d' % (op, rel, st, dly))
                        v.add('trig %d 0 %d' % (st, dly))
                        if op == 'push':
                            s.push(rel, 1)
                        elif op == 'seed':
                            v.cmd(SEED)
                            v.add('poll %03x 20 0 400' % CMD)
                        elif op == 'read':
                            d = s.words(1)[:4 * s.wb]
                            v.add('rclr')
                            v.add('axir 1 4')
                            s.expect(1, d)
                        else:
                            command(s, op, rel)
                        s.drain(0)
    # init of the context whose block ran last meets the start of a block of another context: it is free, so init is accepted (10.1)
    for dly in range(0, 34):
        s.drain(0)
        s.sel(1, 0)
        s.message(1, 9, 1, 0)
        s.code[0], s.mk[0] = 1, 0
        s.sel(0, 1)
        s.tag('init_meets_the_block_start_of_context_1_delay_%d' % dly)
        s.wait(dly)
        s.init(0, quick=1)
        s.drain(1)
    if masked:                                           # the same, and the other block waits for the seed (ERR-006)
        s.drain(0)
        s.kill(0, SRST)
        s.message(0, 1, 1)
        s.drain(0)
        s.message(1, 9, 1, 1)
        s.wait(60)
        s.code[0], s.mk[0] = 1, 0
        s.sel(0)
        s.tag('init_while_a_masked_block_waits_for_the_seed')
        s.init(0, quick=1)
        s.reseed()
        s.drain(1)
        s.drain(0)
    if masked:                                           # a new seed after the block was chosen: it waits at its start, and init of the context that ran last is still legal
        s.reseed()
        for d in range(0, 28, 4):
            for w in range(0, 32, 4):
                s.drain(0)
                s.message(1, 9, 1, 1, final=0)
                s.code[0], s.mk[0] = 1, 0
                s.final(1)
                s.sel(0)
                s.tag('init_while_a_chosen_block_waits_for_the_new_seed_%d_%d' % (d, w))
                s.wait(d)
                s.v.cmd(SEED)
                s.wait(w)
                s.init(0, quick=1)
                s.drain(1)
    if masked:                                           # the random source in each of its states (OP-009, ERR-006)
        for case in ('two_soft_resets', 'request_without_seed', 'two_seeds', 'soft_reset_after_seed'):
            s.tag(case)
            s.kill(0, SRST)
            s.wait(12)
            if case == 'two_soft_resets':
                s.kill(0, SRST)
                s.wait(12)
            elif case == 'request_without_seed':
                s.message(0, 9, 40, 1)                   # waits for the seed, its FIFO stays occupied
                s.wait(100)
            else:
                for k in range(8):
                    v.add('apbw %03x %08x' % (0x20 + 4 * k, rng.getrandbits(32)))
                v.cmd(SEED)
                if case == 'two_seeds':
                    v.add('apbw 020 %08x' % rng.getrandbits(32))
                    v.cmd(SEED)
                else:
                    s.kill(0, SRST)
                    s.wait(12)
            if case != 'two_seeds':
                s.reseed()
            if s.st[0] == 'free':
                s.message(0, 9, 40, 1)
            s.drain(0)
    # commands together in one write, right after a soft reset and while a FIFO is cleared (DEC-023, DEC-021)
    for combo in (ABORT, CLEAR):
        for full in (0, 1):
            s.message(0, 1, 40 if full else 0, final=0)
            s.init(0, combo=combo)
            s.push(0, 5)
            s.drain(0)
    for c in range(ctxn):
        for combo in (0, SRST):
            s.drain(c)
            s.code[c], s.mk[c] = classes[c % 3], 0
            s.sel(c)
            s.tag('init_with_or_after_a_soft_reset')
            if combo:
                v.cmd(SRST | INIT)
            else:
                v.cmd(SRST)
                v.cmd(INIT)
            for k in range(ctxn):
                s.drop(k)
            v.add('poll 060 f00 100 2000')
            s.st[c] = 'abs'
            s.push(c, 9)
            s.reseed()
            s.drain(c)
    for combo, first in ((ABORT | CLEAR, 'abs'), (INIT | FINAL, 'free'), (ABORT | FINAL, 'abs'), (CLEAR | FINAL, 'abs'), (SRST | ABORT, 'abs')):
        s.drain(0)
        if first == 'abs':
            s.message(0, 9, 20, 1, final=0)
        else:
            s.code[0], s.mk[0] = 9, 0
            s.sel(0)
            v.add('apbw %03x 0' % LEN)
        s.tag('commands_%x_in_one_write' % combo)
        v.cmd(combo)
        if combo & FINAL and combo & (ABORT | CLEAR):
            s.drop(0)
            s.rejected('final_after_abort')              # final finds a free context
        elif combo & SRST:
            for k in range(ctxn):
                s.drop(k)
            s.reseed()
        elif combo & INIT:
            s.st[0], s.msg[0], s.pos[0] = 'rdy', b'', 0
        else:
            s.drop(0)
        s.drain(0)
    # TEST-048: write burst of context 0 that waits (IP disabled, FIFO full) or runs, one operation meanwhile
    for stall in (1, 0):
        for op in ('init', 'final', 'abort', 'clear', 'soft_reset', 'read'):
            for rel in (0, 1):
                if (op in ('read', 'final') and rel == 0) or (op == 'soft_reset' and rel):
                    continue                             # see the exclusions of gen_interaction_json.py
                for dly in (80,) if stall else (1, 25):       # 25: the FIFO clear of the message before has ended
                    s.message(1, 12 if op == 'read' else 1, 3, final=0)
                    if op == 'read':
                        s.final(1)
                        s.level(1, 20)
                    if op == 'init' and rel:
                        s.kill(1, ABORT)
                    s.message(0, 1, 0, final=0)
                    s.sel(rel, 0 if stall else 1)
                    n = 100 if stall else 60
                    s.tag('write_burst_%s_%s_context_%d' % ('waits' if stall else 'runs', op, rel))
                    v.add('axiwbg 0 %d' % n)
                    s.wait(dly)
                    if stall:
                        v.add('chkbg 1')
                    if op == 'read':
                        d = s.words(1)[:20 * s.wb]
                        v.add('rclr')
                        v.add('axir 1 20')
                        s.expect(1, d)
                    else:
                        command(s, op, rel)
                    if stall:
                        s.sel(s.cur, 1)
                    v.add('waitbg')
                    if s.st[0] == 'abs':
                        v.add('chkbgb 0')
                        s.msg[0] = b''.join(pattern(i, s.wb) for i in range(n))
                    elif stall:
                        v.add('chkbgb 2')                    # the words after the end of the message are dropped (ERR-001)
                    s.wait(4)
                    v.add('apbw %03x %08x' % (RAW, OVF))
                    s.drain(0)
                    s.drain(1)
    # read burst of context 0 that waits for RREADY or runs, one operation meanwhile
    for stall in (1, 0):
        for op in ('init', 'final', 'abort', 'clear', 'soft_reset', 'push'):
            for rel in (0, 1):
                if (op == 'push' and rel == 0) or (op == 'soft_reset' and rel):
                    continue
                s.message(1, 1, 3, final=0)
                if op == 'init' and rel:
                    s.kill(1, ABORT)
                s.message(0, 12, 5, 1)
                s.level(0, OUTD)
                s.sel(rel)
                s.tag('read_burst_%s_%s_context_%d' % ('waits' if stall else 'runs', op, rel))
                d = s.words(0)[:OUTD * s.wb]
                v.add('rclr')
                v.add('rhold %d' % stall)
                s.wait(3)
                v.add('axirbg 0 %d' % OUTD)
                s.wait(12 if stall else 1)
                if op == 'push':
                    s.push(1, 12)
                else:
                    command(s, op, rel)
                v.add('rhold 0')
                v.add('waitbg')
                v.add('chkunst')
                if s.st[0] == 'rdy':
                    s.expect(0, d)
                else:
                    v.add('rclr')
                s.wait(4)
                v.add('apbw %03x %08x' % (RAW, 1 << 17))
                s.drain(0)
                s.drain(1)
    # an open burst and an operation of the same context: the beats that the state of the context forbids are errors (ERR-001, ERR-002)
    for code in (3, 9):
        s.message(0, code, 7, 1)
        s.level(0, 1)
        d = s.words(0)
        s.tag('write_burst_of_dropped_words_meets_final_and_read')
        v.add('axiwbg 0 256')
        s.wait(2)
        v.cmd(FINAL)                                     # rejected: the message is ended already
        v.add('rclr')
        v.add('axir 0 %d' % ((len(d) + s.wb - 1) // s.wb))
        s.expect(0, d)
        v.add('waitbg')
        v.add('chkbgb 2')
        s.rejected('second_final')
        v.add('apbw %03x %08x' % (RAW, OVF))
        s.drain(0)
    s.message(0, 1, 0, final=0)
    s.sel(0, 0)
    s.tag('final_while_the_full_fifo_holds_the_write_burst')
    v.add('axiwbg 0 100')
    s.wait(80)
    v.add('chkbg 1')
    s.msg[0] = b''.join(pattern(i, s.wb) for i in range(IND))        # the FIFO holds PARA_IN_DEPTH words (10.4)
    s.final(0, tail=0)
    s.sel(0, 1)
    v.add('waitbg')
    v.add('chkbgb 2')
    v.add('apbw %03x %08x' % (RAW, OVF))
    s.drain(0)
    for stall in (0, 1):
        s.message(0, 1, 0, final=0)
        s.tag('read_burst_of_an_empty_fifo_meets_words')
        v.add('rhold %d' % stall)
        s.wait(3)
        v.add('axirbg 0 256')
        s.wait(4)
        s.push(0, 20)
        v.add('rhold 0')
        v.add('waitbg')
        v.add('rclr')
        v.add('apbw %03x %08x' % (RAW, 1 << 17))
        s.drain(0)
    # a context with a full input FIFO waits while words of the other one are pushed and popped in the same cycles
    for a, b in ((0, 1), (1, 0)):
        for c in (a, b):
            s.message(c, 3, 0, final=0)
        s.sel(a, 0)
        s.push(a, IND)
        s.tag('full_input_fifo_of_context_%d_waits' % a)
        v.add('axiwbg %d 100' % b)
        s.wait(80)
        s.sel(a, 1)
        v.add('waitbg')
        v.add('chkbgb 0')
        s.msg[b] = b''.join(pattern(i, s.wb) for i in range(100))
        s.drain(a)
        s.drain(b)
    # TEST-049: the end of the last block of context 0 (trig 2) and its waiting digest words (trig 3) meet one operation
    kec = 48 if masked else 24
    for code, run in ((3, 80), (9, kec), (12, kec)):
        points = [(3, n) for n in range(0, 8)] + [(2, n) for n in range(run - 8, run + 5, 2)]
        for op in ('abort', 'clear', 'soft_reset', 'init', 'final', 'read'):
            for rel in (0, 1):
                if (op == 'read' and rel == 0) or (op == 'soft_reset' and rel) or (code == 9 and op in ('init', 'final')):
                    continue
                for st, dly in points:
                    if op == 'read':
                        s.message(1, 12, 1)
                        s.level(1, OUTD)
                        d = s.words(1)[:OUTD * s.wb]
                    elif op == 'init' and rel:
                        if s.st[1] != 'free':
                            s.kill(1, ABORT)
                    elif rel:
                        s.message(1, 1, 1, final=0)
                    s.message(0, code, 1, 1, final=0)
                    s.final(0)
                    if rel:
                        s.sel(1)
                    s.tag('digest_words_%s_context_%d_state_%d_delay_%d' % (op, rel, st, dly))
                    v.add('trig %d 0 %d' % (st, dly))
                    if op == 'read':
                        v.add('rclr')
                        v.add('axir 1 %d' % OUTD)
                        s.expect(1, d)
                    else:
                        command(s, op, rel)
                    s.drain(0)
    # a digest is ready while the output FIFO of its context is still cleared from the SHAKE output before (10.4)
    for code in (9, 12):
        for _ in range(2):
            s.message(0, 12, 3, 0)
            s.level(0, OUTD)
            s.code[0], s.mk[0] = code, 0
            s.sel(0)
            v.add('apbw %03x 0' % LEN)
            s.tag('digest_ready_while_the_output_fifo_is_cleared')
            v.cmd(ABORT | INIT | FINAL)
            s.st[0], s.msg[0], s.pos[0] = 'rdy', b'', 0
            s.wait(100)
            s.drain(0)
    # context 1 ends a block while the digest of context 0 shares the push port with the SHAKE output of context 2
    for dly in range(60, 84, 2):
        s.message(2, 12, 1, 0)
        s.level(2, OUTD)
        s.wait(80)
        s.sel(2, 0)
        s.message(0, 3, 1, 0)
        s.message(1, 9, 1, 0)
        s.sel(0, 1)
        s.tag('blocks_end_while_two_contexts_push_delay_%d' % dly)
        v.add('trig 2 0 %d' % dly)
        d = s.words(2)[:OUTD * s.wb]
        v.add('rclr')
        v.add('axir 2 %d' % OUTD)
        s.expect(2, d)
        s.drain(0)
        s.drain(1)
    # a full output FIFO of SHAKE (context 0) and a full input FIFO of context 0, one operation in the other context or in it
    for op in ('init', 'final', 'abort', 'clear', 'soft_reset', 'read'):
        for rel in (0, 1):
            if op == 'soft_reset' and rel:
                continue
            s.message(1, 1, 2, final=0)
            if op == 'read':
                s.final(1)
            if op == 'init' and rel:
                s.kill(1, ABORT)
            s.message(0, 12, 3, 1)
            s.level(0, OUTD)
            s.wait(60)
            s.sel(rel)
            s.tag('full_output_fifo_%s_context_%d' % (op, rel))
            if op == 'read':
                s.read(rel, OUTD)
            else:
                command(s, op, rel)
            s.drain(0)
            s.drain(1)
    return s.finish()


def event_file(dw, ctxn, masked):
    """TEST-050: a write 1 to clear sweeps over the done event and over overflow events (11.3, DEC-023)."""
    s = Sys(dw, ctxn, 33, masked)
    v = s.v
    for dly in range(0, 60):
        s.message(0, 9, 1, 0)
        s.wait(dly)
        s.tag('clear_meets_the_done_event_delay_%d' % dly)
        for _ in range(6):
            v.add('apbw %03x 0000ffff' % RAW)
        s.drain(0)
    s.kill(0, ABORT)
    for dly in range(8):
        s.tag('clear_meets_overflow_events')
        v.add('apbw %03x %08x' % (RAW, OVF))
        v.add('axiwbg 0 %d' % 60)                        # the context is free: every beat is an overflow event (ERR-001)
        s.wait(dly)
        for _ in range(5):
            v.add('apbw %03x %08x' % (RAW, OVF))
        v.add('waitbg')
        v.add('chkbgb 2')
        s.wait(4)
        v.add('chka %03x %08x %08x' % (RAW, OVF, OVF))
        v.add('apbw %03x %08x' % (RAW, OVF))
        v.add('chka %03x %08x 0' % (RAW, OVF))
    return s.finish()


def csr_file(name, seed, steps):
    """TEST-050: random register accesses against a model from the register workbook (csr/sha_regs.json) and from 11.3 and 11.4."""
    regs = json.load(open(os.path.join(V.VER, 'vec', 'sha_regs.json'), encoding='utf-8'))['registers']
    v, rng = T(64), random.Random(seed)
    val, rwm = {}, {}
    for x in regs:
        m = 0
        for f in x['fields']:
            b = [int(k) for k in f['bits'].strip('[]').split(':')]
            if f['type'] == 'rw':
                m |= ((1 << (b[0] - b[-1] + 1)) - 1) << b[-1]
                val[int(x['offset'], 16)] = val.get(int(x['offset'], 16), 0) | (int(f['reset'], 16) << b[-1])
        if m:
            rwm[int(x['offset'], 16)] = m
    for a in list(rwm):
        if a == 0x01C:
            del rwm[a]                                   # self-test of the fault checkers: its own tests
    raw = 0
    v.add('rstb 6')
    v.add('static 0 1')
    v.add('apbw %03x 0' % CTRL)
    val[CTRL] = 0
    for i in range(steps):
        a, x, d = rng.choice(sorted(rwm)), rng.random(), rng.getrandbits(32)
        if a == CTRL:
            d &= ~1                                      # the IP stays disabled: only the registers are tested
        v.add('tag C%d_register_%03x' % (i, a))
        if x < 0.45:
            v.add('apbwerr %03x %08x 0' % (a, d))
            if a == INJ:
                raw |= d & ~val[INJ] & rwm[INJ]          # a rising edge of an injection bit sets the event once (6.4)
            val[a] = d & rwm[a]
        elif x < 0.70:
            v.add('chka %03x ffffffff %08x' % (a, val[a]))
        elif x < 0.80:
            v.add('apbw %03x %08x' % (RAW, d))
            raw &= ~d
        elif x < 0.90:
            v.add('wait 4')
            v.add('chka %03x fff7ffff %08x' % (RAW, raw & ~CFG))      # cfg also follows illegal values (ERR-004)
            v.add('chka %03x fff7ffff %08x' % (ISTS, raw & val[EN] & ~CFG))
        elif x < 0.94:
            v.add('pstrbw %x' % rng.randrange(15))       # a partial write is an error and changes nothing (11.4)
            v.add('apbwerr %03x %08x 1' % (a, d))
            v.add('pstrbw f')
        elif x < 0.97:
            v.add('apbwerr %03x %08x 1' % (a + rng.randint(1, 3), d))
        else:
            v.add('static 1 1')
            v.add('pprot 2')
            v.add('apbwerr %03x %08x 1' % (a, d))        # a non-secure access is an error and changes nothing (11.4)
            v.add('pprot 0')
            v.add('static 0 1')
    v.add('rstb 6')
    v.add('static 0 1')
    v.add('end')
    v.save(os.path.join(OUT, name))


def strobe_file(name, seed, steps):
    """TEST-052: writes with every PSTRB value while i_slverr_en is 0 change only the selected byte lanes (11.4)."""
    regs = json.load(open(os.path.join(V.VER, 'vec', 'sha_regs.json'), encoding='utf-8'))['registers']
    v, rng = T(64), random.Random(seed)
    val, rwm = {}, {}
    for x in regs:
        a = int(x['offset'], 16)
        for f in x['fields']:
            b = [int(k) for k in f['bits'].strip('[]').split(':')]
            if f['type'] == 'rw' and a not in (0x01C, INJ):
                rwm[a] = rwm.get(a, 0) | (((1 << (b[0] - b[-1] + 1)) - 1) << b[-1])
                val[a] = val.get(a, 0) | (int(f['reset'], 16) << b[-1])
    v.add('rstb 6')
    v.add('static 0 0')
    v.add('apbw %03x 0' % CTRL)
    val[CTRL] = 0
    lanes = lambda s: sum(0xFF << (8 * k) for k in range(4) if s >> k & 1)
    todo = [(a, s) for a in sorted(rwm) for s in range(16)]
    todo += [(rng.choice(sorted(rwm)), rng.randrange(16)) for _ in range(steps)]
    for i, (a, s) in enumerate(todo):
        d = rng.getrandbits(32) & ~(1 if a == CTRL else 0)
        v.add('tag strobe_%d_register_%03x_pstrb_%x' % (i, a, s))
        v.add('pstrbw %x' % s)
        v.add('apbwerr %03x %08x 0' % (a, d))
        v.add('pstrbw f')
        val[a] = (val[a] & ~lanes(s) | d & lanes(s)) & rwm[a]
        v.add('chka %03x ffffffff %08x' % (a, val[a]))
    # write 1 to clear: a bit is cleared only when its byte lane is written
    v.add('apbw %03x ffffffff' % RAW)
    for bit in (16, 17, 18, 20, 21, 22, 23):
        for s in range(16):
            v.add('tag strobe_w1c_bit%d_pstrb_%x' % (bit, s))
            v.add('apbw %03x 0' % INJ); v.add('apbw %03x %08x' % (INJ, 1 << bit)); v.add('wait 3')
            v.add('chka %03x %08x %08x' % (RAW, 1 << bit, 1 << bit))
            v.add('pstrbw %x' % s); v.add('apbwerr %03x ffffffff 0' % RAW); v.add('pstrbw f')
            v.add('chka %03x %08x %08x' % (RAW, 1 << bit, 0 if s & 4 else 1 << bit))
            v.add('apbw %03x ffffffff' % RAW)
    # a command bit in a lane that is not written gives no command
    v.add('rstb 6')
    v.sel(1, 0)
    for s in range(16):
        v.add('tag strobe_command_pstrb_%x' % s)
        v.add('pstrbw %x' % s); v.add('apbwerr 00c 00000001 0'); v.add('pstrbw f'); v.add('wait 10')
        v.add('chka 060 f00 %x' % (0x100 if s & 1 else 0))
        v.cmd(4); v.add('wait 10')
    # limit of sha_len.tail: 0 to W - 1 accepted, W and above rejected (ERR-004)
    v.add('static 0 1')
    for tail in (0, 1, 7, 8, 9, 0x40, 0xFF):
        v.add('tag tail_limit_%d' % tail)
        v.cmd(8); v.add('wait 30'); v.add('apbw %03x ffffffff' % RAW)
        v.sel(1, 0); v.cmd(1); v.add('poll 060 f00 100 2000'); v.feed(0, bytes(range(8)))
        v.add('apbw 010 %x' % tail); v.cmd(2); v.add('wait 300')
        v.add('chka %03x %08x %08x' % (RAW, CFG, 0 if tail < 8 else CFG))
        v.add('chka 060 f00 %x' % (0x300 if tail < 8 else 0x100))
        if tail < 8:
            v.collect(1, 0, V.digest(1, bytes(range(tail or 8))), 'tail_limit_%d_digest' % tail)
    v.add('rstb 6')
    v.add('end')
    v.save(os.path.join(OUT, name))


def late_ack_file(name):
    """TEST-053: an acknowledge that comes after its request was withdrawn opens no burst (DEC-031)."""
    v = T(64)
    msg = bytes(range(64))
    for how in ('abort', 'clear', 'final', 'soft_reset', 'disable', 'select', 'reset'):
        for ch in ('in', 'out'):
            if ch == 'out' and how == 'final':
                continue
            t = 'late_ack_%s_%s' % (ch, how)
            hi, lo, rq = ('ackraw 1 0', 'ackraw 0 0', 'chkreq 1 0') if ch == 'in' else ('ackraw 0 1', 'ackraw 0 0', 'chkreq 0 1')
            for c in ('tag ' + t, 'dmaman 2', lo, 'rstb 6', 'apbw 014 %x' % (16 if ch == 'in' else 4)):
                v.add(c)
            if ch == 'in':
                v.sel(1, 0, 1); v.cmd(1); v.add('wait 20')
            else:
                v.sel(1, 0, 0); v.cmd(1); v.add('poll 060 f00 100 2000'); v.feed(0, msg); v.finish(1, 0, 64); v.sel(1, 0, 1); v.add('wait 20')
            v.add('tag %s_request' % t); v.add(rq)
            if how in ('abort', 'clear', 'final', 'soft_reset'):
                v.cmd({'abort': 4, 'clear': 16, 'final': 2, 'soft_reset': 8}[how])
            elif how == 'disable':
                v.sel(1, 0, 0)
            elif how == 'select':
                v.sel(1, 1, 1)
            else:
                v.add('rstb 6')
            v.add('wait 10'); v.add('tag %s_withdrawn' % t); v.add('chkreq 0 0')
            if how in ('disable', 'select') and ch == 'out':
                v.sel(1, 0, 0); v.cmd(4); v.add('wait 20')
            v.add(hi)                                        # the late acknowledge rises and stays
            if how == 'reset':
                v.add('apbw 014 %x' % (16 if ch == 'in' else 4))
            if ch == 'in':
                v.sel(1, 1, 1); v.cmd(1); v.add('wait 40')
            else:
                v.sel(1, 1, 0); v.cmd(1); v.add('poll 060 f00 100 2000'); v.feed(1, msg); v.finish(1, 1, 64); v.sel(1, 1, 1); v.add('wait 40')
            v.add('tag %s_no_request_while_the_acknowledge_is_high' % t); v.add('chkreq 0 0')
            v.add(lo); v.add('wait 10')
            v.add('tag %s_no_burst_counted' % t)
            for _ in range(4 if ch == 'in' else 1):          # 64 words of room are 4 bursts of 16; one digest is 1 burst of 4
                for c in (rq, hi, 'wait 6', 'chkreq 0 0', lo, 'wait 10'):
                    v.add(c)
            v.add('chkreq 0 0')
            if ch == 'out':
                v.add('rwin 1'); v.add('rclr'); v.add('axir 1 4'); v.add('expr 0')
                v.add('expect 32 4 ' + ' '.join(v.hx(w) for w in V.words(V.digest(1, msg), 8)))
    # RDATA of a stalled beat while its FIFO is emptied (formal property PRP-AXI-001-06, scenario 1)
    for how, c in (('abort', 4), ('clear', 16), ('soft_reset', 8)):
        t = 'stalled_beat_%s' % how
        for x in ('tag ' + t, 'dmaman 0', 'rstb 6'):
            v.add(x)
        v.sel(1, 0, 0); v.cmd(1); v.add('poll 060 f00 100 2000'); v.feed(0, msg); v.finish(1, 0, 64)
        for x in ('rwin 1', 'rclr', 'rhold 1', 'wait 3', 'axirbg 0 1', 'wait 10'):
            v.add(x)
        v.cmd(c)
        for x in ('wait 30', 'tag ' + t + '_data_kept', 'chkunst', 'rhold 0', 'waitbg', 'expr 0'):
            v.add(x)
        v.add('expect 8 1 ' + v.hx(V.words(V.digest(1, msg), 8)[0]))
    v.add('rstb 6')
    v.add('end')
    v.save(os.path.join(OUT, name))


def main():
    strobe_file('blk_strb.vec', 52, 400)
    late_ack_file('blk_lateack.vec')
    for dw, n, m in ((64, 4, 0), (32, 3, 1)):
        directed_file(dw, n, m).save(os.path.join(OUT, 'blk_dir_dw%d.vec' % dw))
        event_file(dw, n, m).save(os.path.join(OUT, 'blk_evt_dw%d.vec' % dw))
        for sd in (1, 2):
            random_file(dw, n, sd, 700, m).save(os.path.join(OUT, 'blk_rnd_dw%d_s%d.vec' % (dw, sd)))
    for sd in (1, 2, 3):
        csr_file('blk_csr_s%d.vec' % sd, sd, 1500)
    print('block interaction vectors written')
    return 0


if __name__ == '__main__':
    sys.exit(main())
