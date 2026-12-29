"""Interaction tests: commands and context changes while a DMA burst is open or a masked block runs (TEST-039 to TEST-045).

The expected DMA behaviour comes from the class Ref below. It is written from section 6.3 of the specification and keeps the
open bursts as a list for each context; the RTL is not read. The script asks the reference for the expected state of both
request pins after every step, so a request that is missing is found as well as one that is too much.
Interaction coverage COV-007 (operation x state of the DMA channel x own or other context, for the output channel also x hash or
SHAKE) is counted while the scripts are built and written to interact_cov.json, for each suite alone. A bin is credited only when
its consequence is checked: the request pins right after the operation, the data of a read, and for an operation on another
context the request pins of the context of the open burst before that burst ends (F-010). An empty bin is an error.
Run: python gen_interact.py
"""
import json
import os
import random
import sys

import vec_lib as V
from gen_directed import T, ctrl, CTRL, CMD, LEN, DMAC, DVLD, RAW, INIT, FINAL, ABORT, CLEAR, SRST
from gen_mask import seed_cmd, SEED

OUT = os.path.join(V.VER, 'vec')
IN_DEPTH = 64
OUT_DEPTH = 32
COVER = {}


class Ref:
    """Reference of one build: contexts, their words and their open bursts (section 6.3, DEC-055, DEC-057)."""

    def __init__(self, dw, ctxn):
        self.wb = dw // 8
        self.n = ctxn
        self.reset()
        self.sel, self.en, self.burst, self.tmo = 0, 0, 8, 0

    def reset(self):
        self.st = ['free'] * self.n              # free, abs (takes message words), rdy (digest to read)
        self.msg = [b''] * self.n
        self.sent = [0] * self.n                 # message words written
        self.code = [1] * self.n
        self.dig = [[] for _ in range(self.n)]   # digest words not read yet
        self.ob = [[] for _ in range(self.n)]    # open output bursts: [beats left, valid words left]
        self.ib = [0] * self.n                   # words of open input bursts that are not written yet

    def level(self, c):
        """Message words that stay in the input FIFO: the last block is held until final."""
        bw = V.BLK[self.code[c]] // self.wb
        return self.sent[c] - bw * ((self.sent[c] - 1) // bw) if self.sent[c] else 0

    def left(self, c):
        n = len(self.dig[c])
        if self.code[c] == 12:                   # SHAKE: the output FIFO is filled again as long as words are read
            n = min(n, OUT_DEPTH)
        return n - sum(b[1] for b in self.ob[c])

    def want_in(self):
        c = self.sel
        return int(bool(self.en and self.st[c] == 'abs' and self.burst <= IN_DEPTH
                        and not any(self.ib[k] for k in range(self.n) if k != c)
                        and IN_DEPTH - self.level(c) - self.ib[c] >= self.burst))

    def want_out(self):
        """0 no request, 1 full burst, 2 short burst after the timer."""
        c = self.sel
        if not self.en or self.st[c] != 'rdy' or any(self.ob[k] for k in range(self.n) if k != c):
            return 0
        if any(b[0] > b[1] for b in self.ob[c]):
            return 0                             # no request until a short burst is read (DEC-059)
        if self.left(c) >= self.burst:
            return 1
        return 2 if self.tmo and self.left(c) > 0 else 0

    def drop(self, c):
        self.st[c], self.dig[c], self.ob[c], self.ib[c], self.sent[c] = 'free', [], [], 0, 0


class Script:
    """Builds the command script and moves the reference in step with it."""

    def __init__(self, dw, ctxn, seed):
        self.v, self.r, self.rng = T(dw), Ref(dw, ctxn), random.Random(seed)
        self.dw, self.k = dw, 0
        self.busy = True
        self.now, self.back = [], []
        v = self.v
        v.add('rstb 6')
        v.add('static 0 1')
        v.add('dmaman 1')
        v.add('rwin 1')
        self.regs(0, 0, 0, 8, 0)

    def tag(self, s):
        self.k += 1
        self.v.add('tag I%d_%s' % (self.k, s))

    def cover(self, op, c=None):
        """COV-007: the bins of an operation wait here until a check observes them."""
        r = self.r
        self.now = []
        for ch in ('in', 'out'):
            own = [k for k in range(r.n) if (r.ib[k] if ch == 'in' else r.ob[k])]
            if ch == 'out' and own:
                b = r.ob[own[0]]
                st = 'two' if len(b) > 1 else ('padded' if b[0][0] > b[0][1] else 'full')
            elif own:
                st = 'open'
            elif r.want_in() if ch == 'in' else r.want_out():
                st, own = 'request', [r.sel]
            else:
                st, own = 'idle', []
            rel = 'none' if not own else ('all' if c is None else ('own' if c in own else 'other'))
            var = 'any' if ch == 'in' or not own else ('shake' if r.code[own[0]] == 12 else 'hash')
            key = (op, ch, st, rel, var)
            if rel == 'other' and st not in ('idle', 'request') and op not in ('select', 'disable'):
                self.back.append((own[0], ch, key))
            else:
                self.now.append(key)

    def credit(self, key):
        COVER[key] = COVER.get(key, 0) + 1

    def still_open(self):
        """Drop the waiting bins whose burst has ended before the request pins of its context were checked."""
        r = self.r
        self.back = [x for x in self.back if (r.ib if x[1] == 'in' else r.ob)[x[0]]]

    def regs(self, sel, code, en, burst=None, tmo=None):
        r, v = self.r, self.v
        if burst is not None:                    # the DMA setup is changed only while the DMA is disabled
            v.add('apbw %03x %08x' % (CTRL, ctrl(code, sel)))
            v.add('apbw %03x %08x' % (DMAC, (tmo << 16) | burst))
            r.burst, r.tmo = burst, tmo
        v.add('apbw %03x %08x' % (CTRL, ctrl(code, sel, dmaen=en)))
        r.sel, r.en = sel, en

    def settle(self):
        self.v.add('wait %d' % ((700 if self.busy else 30) + self.r.tmo))
        self.busy = False

    def check(self, what):
        self.settle()
        self.tag('requests_after_%s' % what)
        self.v.add('chkreq %d %d' % (self.r.want_in(), int(self.r.want_out() != 0)))
        self.still_open()
        for key in self.now + [x[2] for x in self.back if x[0] == self.r.sel and self.r.en]:
            self.credit(key)
        self.now, self.back = [], [x for x in self.back if x[0] != self.r.sel or not self.r.en]

    # ---- operations ------------------------------------------------------------------------------------------------
    def op_select(self, c, en=1):
        self.cover('select' if en else 'disable', c)
        self.regs(c, self.r.code[c], en)

    def op_init(self, c, code=None):
        r, v = self.r, self.v
        if r.st[c] != 'free' or r.ob[c]:
            return False
        self.cover('init', c)
        r.code[c] = code or self.rng.choice((1, 3, 9, 12))
        bw = V.BLK[r.code[c]] // r.wb
        r.msg[c] = V.rnd_msg(self.rng, r.wb * self.rng.choice((1, 2, 5, bw - 1, bw, bw + 1, 2 * bw, 3 * bw + 2, 70)))
        self.regs(c, r.code[c], self.rng.choice((0, 1, 1)))
        v.cmd(INIT)
        v.add('poll 060 f00 100 2000')
        r.st[c], r.sent[c] = 'abs', 0
        return True

    def op_push(self, c, whole=False):
        r, v = self.r, self.v
        ws = V.words(r.msg[c], r.wb)[r.sent[c]:]
        room = IN_DEPTH - r.level(c)
        if r.st[c] != 'abs' or not ws or room == 0:
            return False
        self.settle()
        self.cover('push', c)
        n = min(len(ws), room) if whole else self.rng.randint(1, min(len(ws), room, 24))
        v.add('axiw %d %d %s' % (c, n, ' '.join(v.hx(w) for w in ws[:n])))
        r.sent[c] += n
        r.ib[c] = max(0, r.ib[c] - n)
        self.busy = True
        return True

    def op_final(self, c):
        r, v = self.r, self.v
        if r.st[c] != 'abs':
            return False
        while self.op_push(c, True):
            pass
        self.cover('final', c)
        self.regs(c, r.code[c], r.en)
        v.add('apbw %03x 0' % LEN)
        v.cmd(FINAL)
        v.add('poll 060 4 4 20000')
        r.st[c], r.ib[c] = 'rdy', 0
        r.dig[c] = V.words(V.digest(r.code[c], r.msg[c], 32768 if r.code[c] == 12 else 0), r.wb)
        self.busy = True
        return True

    def op_kill(self, c, cmd):
        r, v = self.r, self.v
        nm = {ABORT: 'abort', CLEAR: 'clear', SRST: 'soft_reset'}[cmd]
        if r.sel != c and cmd != SRST:
            self.op_select(c, r.en)
        if self.rng.random() < 0.5:
            self.settle()
        self.cover(nm, None if cmd == SRST else c)
        v.cmd(cmd)
        if cmd == SRST:
            r.reset()
            v.add('wait 40')
            self.regs(c, 1, 0, r.burst, r.tmo)
        else:
            r.drop(c)
            v.add('poll 060 f00 0 2000')
        self.busy = True
        return nm

    def ack(self, ch):
        """The DMA controller takes the request that is up."""
        r, v = self.r, self.v
        self.settle()
        c = r.sel
        if ch == 'in':
            if not r.want_in():
                return False
            self.tag('input_request')
            v.add('dmadly %d' % self.rng.randint(0, 5))
            v.add('waitin')
            r.ib[c] += r.burst
        else:
            m = r.want_out()
            if not m:
                return False
            self.tag('output_request')
            v.add('dmadly %d' % self.rng.randint(0, 5))
            v.add('waitout')
            n = r.burst if m == 1 else min(r.burst, r.left(c))
            r.ob[c].append([r.burst, n])
            if m == 2:
                v.chk(DVLD, 0x1FF, n, 'I%d_valid_words' % self.k)
        return True

    def op_read(self, c):
        """The DMA controller reads the oldest open burst of a context, whole or in two AXI4 bursts."""
        r, v = self.r, self.v
        if not r.ob[c]:
            return False
        self.cover('read', c)
        beats, valid = r.ob[c].pop(0)
        ws = r.dig[c][:valid] + [0] * (beats - valid)
        r.dig[c] = r.dig[c][valid:]
        cut = self.rng.randint(1, beats)
        self.tag('burst_of_context_%d' % c)
        v.add('rclr')
        for n in (cut, beats - cut):
            if n:
                v.add('axir %d %d' % (c, n))
        v.add('expr 0')
        v.add('expect %d %d %s' % (beats * r.wb, beats, ' '.join(v.hx(w) for w in ws)))
        for key in [x for x in self.now if x[1] == 'out']:
            self.credit(key)
        self.now = [x for x in self.now if x[1] == 'in']
        if not r.dig[c] and not r.ob[c]:
            r.st[c], r.sent[c] = 'free', 0       # the context frees itself after its last digest word
        self.busy = True
        return True

    def finish(self):
        r, v = self.r, self.v
        for c in range(r.n):
            while self.op_read(c):
                pass
        self.check('all_reads')
        v.chk(RAW, 1 << 17, 0, 'I_no_underflow_event')
        v.add('end')
        return v


def random_file(dw, ctxn, seed, steps):
    """TEST-043: random operations on two to four contexts, checked after every step."""
    s = Script(dw, ctxn, seed)
    rng, r = s.rng, s.r
    pool = sorted(rng.sample(range(ctxn), min(ctxn, 3)))
    for _ in range(steps):
        c = rng.choice(pool)
        x = rng.random()
        if x < 0.04:
            s.regs(r.sel, r.code[r.sel], 0, rng.choice((1, 2, 3, 4, 5, 8, 16, 32, 64)), rng.choice((0, 40, 40, 60)))
            s.regs(r.sel, r.code[r.sel], 1)
            what = 'dma_setup'
        elif x < 0.16:
            s.op_select(c, int(rng.random() < 0.85))
            what = 'select'
        elif x < 0.26 and s.op_init(c):
            what = 'init'
        elif x < 0.40 and s.op_push(c):
            what = 'push'
        elif x < 0.52 and s.op_final(c):
            what = 'final'
        elif x < 0.60:
            what = s.op_kill(c, rng.choice((ABORT, CLEAR)))
        elif x < 0.61:
            what = s.op_kill(c, SRST)
        elif x < 0.70 and s.ack('in'):
            what = 'input_acknowledge'
        elif x < 0.88 and s.ack('out'):
            what = 'output_acknowledge'
        elif any(r.ob[k] for k in pool):
            s.op_read(rng.choice([k for k in pool if r.ob[k]]))
            what = 'read'
        else:
            s.op_select(c)
            what = 'select'
        s.check(what)
    return s.finish()


def ready(s, c, dma=0, code=None):
    s.op_init(c, code)
    s.op_final(c)
    s.op_select(c, dma)


def directed_file(dw, ctxn):
    """TEST-039 to TEST-041: every bin of COV-007 that a random run can miss, with the reported orders first."""
    s = Script(dw, ctxn, 1)
    r = s.r
    s.regs(0, 1, 0, 2, 40)
    # TEST-039: abort, clear and soft reset with an open output burst (full, padded, two bursts), an open input burst and
    # a waiting request; for the context of the burst and for another one
    for cmd in (ABORT, CLEAR, SRST):
        for tgt in (0, 1):
            # full, padded, two bursts, only a request, and one burst that holds the whole digest
            for burst, nack in ((2, 1), (16, 1), (3, 2), (2, 0), (256 // dw, 1)):
                s.op_kill(0, SRST)
                s.regs(0, 1, 0, burst, 40)
                ready(s, 0, 1, 1)
                for _ in range(nack):
                    s.ack('out')
                nm = s.op_kill(tgt, cmd)
                s.check(nm)
                if tgt and cmd != SRST:          # the open burst of context 0 must still count (F-010)
                    s.op_select(0)
                    s.check('back_before_the_read')
                for c in (0, 1):
                    while s.op_read(c):
                        pass
                if r.st[tgt] == 'free':
                    ready(s, tgt, 1)
                s.check('next_message')
                s.ack('out')
                while s.op_read(r.sel):
                    pass
            for nack in (0, 1):
                s.op_kill(0, SRST)
                s.regs(0, 1, 0, 16, 40)
                s.op_init(0)
                s.op_select(0)
                if nack:
                    s.ack('in')
                nm = s.op_kill(tgt, cmd)
                s.check(nm)
                if r.st[tgt] == 'free':
                    s.op_init(tgt)
                s.op_select(tgt)
                s.check('next_init')
    # disable of the DMA with an open burst, selecting the context of the burst or another one
    for burst, nack in ((2, 1), (16, 1), (3, 2)):
        for tgt in (0, 1):
            s.op_kill(0, SRST)
            s.regs(0, 1, 0, burst, 40)
            ready(s, 0, 1, 1)
            for _ in range(nack):
                s.ack('out')
            s.op_select(tgt, 0)
            s.check('disable_with_open_output_burst')
            s.op_select(tgt)
            s.check('enable_with_open_output_burst')
            while s.op_read(0):
                pass
            s.op_kill(0, SRST)
            s.regs(0, 1, 0, 16, 40)
            s.op_init(0)
            s.op_select(0)
            s.ack('in')
            s.op_select(tgt, 0)
            s.check('disable_with_open_input_burst')
    # TEST-040: two contexts with a digest, the second one selected before the burst of the first one is read; then two open
    # bursts of one context, the second one padded
    for burst in (2, 3, 16):
        s.op_kill(0, SRST)
        s.regs(0, 1, 0, burst, 40)
        ready(s, 0)
        ready(s, 1)
        s.op_select(0)
        s.ack('out')
        s.op_select(1)
        s.check('select_with_open_burst')
        s.op_read(0)
        s.check('read_of_the_first_context')
        while s.ack('out'):
            pass
        s.check('two_open_bursts')
        s.op_select(0, 0)
        s.check('disable_with_open_bursts')
        s.op_init(2 % ctxn)
        s.op_push(2 % ctxn)
        s.op_final(2 % ctxn)
        while s.op_read(1):
            pass
        s.op_select(0)
        s.check('back_to_context_0')
    # TEST-040: a whole message of context 1 (init, words, final) while context 0 has one or two open bursts, then disable
    # and the end of context 0; hash and SHAKE
    for alg in (1, 12):
        for nack in (1, 2):
            for end in (None, ABORT, CLEAR, SRST):
                s.op_kill(0, SRST)
                s.regs(0, alg, 0, 2, 40)
                ready(s, 0, 1, alg)
                for _ in range(nack):
                    s.ack('out')
                s.op_init(1, 1)
                s.check('init_beside_an_open_burst')
                s.op_push(1)
                s.check('push_beside_an_open_burst')
                s.op_final(1)
                s.check('final_beside_an_open_burst')
                s.op_select(0, 0)
                s.check('disable_beside_a_message')
                s.op_select(0)
                s.check('back_to_the_open_burst')
                if end:
                    s.op_kill(0, end)
                    s.check('end_of_the_open_burst')
                while s.op_read(0):
                    s.check('read_of_the_open_burst')
    # TEST-040: disable while a request waits; read of context 1 while context 0 has an open input burst
    for tgt in (0, 1):
        s.op_kill(0, SRST)
        s.regs(0, 1, 0, 2, 40)
        s.op_init(0, 1)
        s.op_select(0)
        s.check('input_request')
        s.op_select(tgt, 0)
        s.check('disable_with_input_request')
        s.op_final(0)
        s.op_select(0)
        s.check('output_request')
        s.op_select(tgt, 0)
        s.check('disable_with_output_request')
        s.op_select(0)
        s.check('enable_again')
    s.op_kill(0, SRST)
    s.regs(0, 1, 0, 16, 40)
    ready(s, 1, 1, 1)
    s.ack('out')
    s.op_init(0, 1)
    s.op_select(0)
    s.ack('in')
    s.op_read(1)
    s.check('read_beside_an_open_input_burst')
    # TEST-044: short bursts of SHAKE. New words come to the FIFO while the short burst is read, and they stay there for the
    # next burst (DEC-059); alone, after full bursts, with a second context that waits, and ended by abort and clear
    for burst in (5, 30, 64):
        for end in (None, ABORT, CLEAR, SRST):
            s.op_kill(0, SRST)
            s.regs(0, 12, 0, burst, 40)
            ready(s, 1, 0, 1)
            ready(s, 0, 1, 12)
            for _ in range(2):
                while s.ack('out'):
                    pass
                s.check('short_burst_of_shake')
                if end is None:
                    s.op_select(1)
                    s.check('other_context_waits')
                    s.op_select(0)
                    while s.op_read(0):
                        s.check('read_of_shake')
            if end:
                s.op_select(0, 0)
                s.check('disable_with_short_burst')
                s.op_select(0)
                if burst == 5:
                    s.op_read(0)
                s.check('read_of_shake')
                s.op_kill(0, end)
                s.check('end_of_shake')
                ready(s, 0, 1, 12)
                s.ack('out')
                s.op_read(0)
            if r.st[1] == 'free':
                ready(s, 1, 0, 1)
            s.op_select(1)
            s.check('other_context_served')
    # TEST-041: input burst of context 0, context 1 selected before the words are written; a short last burst ends with final
    for whole in (0, 1):
        s.op_kill(0, SRST)
        s.regs(0, 1, 0, 64, 40)
        s.op_init(1)
        s.op_init(0)
        s.op_select(0)
        s.ack('in')
        s.op_select(1)
        s.check('select_with_open_input_burst')
        s.op_push(1)
        s.check('push_to_the_other_context')
        if whole:
            s.op_final(0)
            s.op_select(1)
        else:
            s.op_kill(0, ABORT)
            s.op_select(1)
        s.check('end_of_the_input_burst')
        s.ack('in')
        s.op_select(1, 0)
        s.op_final(1)
        s.check('final_of_the_other_context')
    systematic(s, dw)
    return s.finish()


def systematic(s, dw):
    """TEST-045: one case for each bin of COV-007 that the cases above left open, built from the bin itself."""
    r = s.r
    other_ops = ('select', 'disable', 'init', 'push', 'final', 'abort', 'clear')

    def operate(op, c):
        if op == 'select':
            s.op_select(c)
        elif op == 'disable':
            s.op_select(c, 0)
        elif op == 'init':
            s.op_init(c, 1)
        elif op == 'push':
            s.op_push(c)
        elif op == 'final':
            s.op_final(c)
        elif op == 'read':
            s.op_read(c)
        else:
            s.op_kill(c, {'abort': ABORT, 'clear': CLEAR, 'soft_reset': SRST}[op])
        s.check('systematic_%s' % op)

    def case(ch, st, var, op, rel):
        if excluded(op, ch, st, rel) or COVER.get((op, ch, st, rel, var)):
            return
        s.op_kill(0, SRST)
        alg = 12 if var == 'shake' else 1
        burst = 16 if ch == 'in' else {'request': 2, 'full': 2, 'two': 2, 'padded': 64 if alg == 12 else 16}[st]
        s.regs(0, alg, 0, burst, 40)
        if ch == 'in' and op == 'read':
            ready(s, 1, 1, 1)
            s.ack('out')
        elif op in ('push', 'final'):
            s.op_init(1, 1)
        if ch == 'in':
            s.op_init(0, 1)
            s.op_select(0)
            if st == 'open':
                s.ack('in')
        else:
            ready(s, 0, 1, alg)
            for _ in range({'request': 0, 'full': 1, 'padded': 1, 'two': 2}[st]):
                s.ack('out')
        s.check('systematic_state')
        operate(op, 0 if rel in ('own', 'all') else 1)
        if op != 'soft_reset':
            s.op_select(0)                       # the context of the burst or request again, before its burst ends
            s.check('systematic_back')
        for c in (0, 1):
            while s.op_read(c):
                s.check('systematic_read')

    for ch, sts, variants in (('in', ('request', 'open'), ('any',)), ('out', ('request', 'full', 'padded', 'two'), ('hash', 'shake'))):
        for st in sts:
            for var in variants:
                for op in other_ops + ('read',):
                    for rel in ('own', 'other'):
                        case(ch, st, var, op, rel)
                case(ch, st, var, 'soft_reset', 'all')


def seed_file(dw, name):
    """TEST-042: the seed command in every cycle of a masked block and as a burst of commands."""
    v = T(dw)
    rng = random.Random(5)
    v.add('rstb 6')
    v.add('static 0 1')
    v.mask = 1
    seed_cmd(v, rng)
    code, r = 9, V.BLK[9]
    nw = r // v.wb
    for k in list(range(0, 64)) + ['storm']:
        v.start(code, 0)
        for i in range(8):
            v.add('apbw %03x %08x' % (0x20 + 4 * i, rng.getrandbits(32)))
        msg = V.rnd_msg(rng, 4 * r + 5)
        ws = V.words(msg, v.wb)
        # two blocks and one word: the core runs two masked blocks one after the other
        v.add('axiw 0 %d %s' % (2 * nw + 1, ' '.join(v.hx(w) for w in ws[:2 * nw + 1])) if 2 * nw + 1 <= 64 else
              'axiw 0 64 %s' % ' '.join(v.hx(w) for w in ws[:64]))
        done = min(2 * nw + 1, 64)
        for _ in range(12 if k == 'storm' else 1):
            if k != 'storm' and k:
                v.add('wait %d' % k)
            v.add('tag SEED_command_%s' % k)
            v.cmd(SEED)
            v.add('poll %03x 20 0 200' % CMD)        # the command ends in a limited time (DEC-056)
        v.add('poll 060 20 20 200')
        for i in range(done, len(ws), 16):
            ch = ws[i:i + 16]
            v.add('axiw 0 %d %s' % (len(ch), ' '.join(v.hx(w) for w in ch)))
        v.finish(code, 0, len(msg))
        v.collect(code, 0, V.digest(code, msg), 'SEED_digest_%s' % k)
        v.add('apbw 008 %08x' % 1)
        v.cmd(ABORT)
        v.add('poll 060 3 2 20000')
    v.chk(RAW, 1 << 19, 0, 'SEED_no_configuration_event')
    v.add('end')
    v.save(os.path.join(OUT, name))


# bins that the specification or the test method excludes, with the reason
def excluded(op, ch, st, rel):
    if op in ('abort', 'clear') and st == 'request' and rel == 'other':
        return 'a request and a command both belong to the selected context'
    if op == 'init' and ch == 'out' and rel == 'own':
        return 'init needs a free context whose burst has been read'
    if op == 'read' and ch == 'out' and st in ('idle', 'request'):
        return 'no open burst to read'
    if op == 'read' and rel == 'other' and ch == 'out':
        return 'only one context has open output bursts (DEC-057)'
    if op in ('push', 'final', 'init') and ch == 'out' and rel == 'own':
        return 'a context with a digest takes no message'
    if op == 'init' and ch == 'in' and rel == 'own':
        return 'a context that takes a message is not free'
    if op == 'read' and ch == 'in' and rel == 'own':
        return 'a context that takes a message has no digest'
    return None


def report(suite):
    """One row for each bin of the suite; returns the rows and the number of empty bins."""
    ops = ('select', 'disable', 'init', 'push', 'final', 'abort', 'clear', 'soft_reset', 'read')
    rows, empty = [], []
    for op in ops:
        for ch, sts in (('in', ('idle', 'request', 'open')), ('out', ('idle', 'request', 'full', 'padded', 'two'))):
            for st in sts:
                for rel in (('none',) if st == 'idle' else (('all',) if op == 'soft_reset' else ('own', 'other'))):
                    for var in (('any',) if ch == 'in' or st == 'idle' else ('hash', 'shake')):
                        n = COVER.pop((op, ch, st, rel, var), 0)
                        why = excluded(op, ch, st, rel)
                        rows.append(dict(op=op, channel=ch, state=st, context=rel, variant=var, hits=n, excluded=why))
                        if (n == 0) == (why is None):
                            empty.append(('EMPTY ' if why is None else 'HIT BUT EXCLUDED ') + ' '.join((op, ch, st, rel, var)))
    empty += ['UNKNOWN BIN %s' % (key,) for key in COVER]
    need = [x for x in rows if x['excluded'] is None]
    print('%s COV-007: %d of %d bins hit and checked, %d excluded' % (suite, sum(x['hits'] > 0 for x in need), len(need), len(rows) - len(need)))
    for e in empty:
        print(e)
    return rows, len(empty)


def main():
    os.makedirs(OUT, exist_ok=True)
    bad, cov = 0, {}
    for dw, n, seeds in ((64, 4, (1, 2)), (32, 2, (3,))):
        COVER.clear()
        directed_file(dw, n).save(os.path.join(OUT, 'inter_dir_dw%d.vec' % dw))
        for sd in seeds:
            random_file(dw, n, sd, 700).save(os.path.join(OUT, 'inter_rnd_dw%d_s%d.vec' % (dw, sd)))
        cov['inter_dma%d' % dw], k = report('inter_dma%d' % dw)
        bad += k
        seed_file(dw, 'inter_seed_dw%d.vec' % dw)
    random_file(64, 16, 4, 700).save(os.path.join(OUT, 'inter_rnd_dw64_s4.vec'))     # 16 contexts, not counted
    json.dump(cov, open(os.path.join(OUT, 'interact_cov.json'), 'w'), indent=1)
    print('interaction vectors written')
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
