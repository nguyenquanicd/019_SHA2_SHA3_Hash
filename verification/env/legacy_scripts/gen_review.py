"""Writes the vectors of the review bug tests (PB-01 to PB-17 of review/vlsit_impl_2026-12-23.md) and of
the early digest read (PB-03 of review/vlsit_spec_2026-12-23.md, DEC-043; tests DEC043_*, bug = before DEC-043)
and of the zeroing of the FIFO storage (tests DEC021_*, bug = before the change of DEC-021 on 2026-12-25).
Each test starts with a reset of both domains and is named PBnn_<kind>_<what>:
  bug  fails on the RTL before the fix (commit 28d9ed3) and passes after it
  ctl  control: the same flow without the trigger, passes on both
  nbr  neighbour of the fix, passes after it
Expected digests come from hashlib (vec_lib) or from sha256_block below, never from the RTL.
One vector file per suite of run_regress.py (review_*).
Run: python gen_review.py
"""
import hashlib
import os
import random

import vec_lib as V
from gen_directed import T, ctrl, CTRL, CMD, LEN, DMAC, SEC, STS, LVL, DVLD, ERR, RAW, INIT, FINAL, ABORT, SRST, CLEAR
from gen_fault import sec, FLT, CFG
from gen_mask import seed_cmd

OUT = os.path.join(V.VER, 'vec')
AXI_LEN_EV, ENT_EV, UDF = 1 << 23, 1 << 21, 1 << 17
ABC = b'abc'
READY = 'poll 060 f00 100 2000'          # the selected context absorbs
DONE = 'poll 060 4 4 20000'              # digest ready
SUITE_DW = {'review_dma64': 64, 'review_dma32': 32, 'review_redo64': 64, 'review_min64': 64, 'review_mask64': 64, 'review_nozero64': 64}
TESTS = []                               # (suite, name, commands)


def new(suite, name):
    v = T(SUITE_DW[suite])
    TESTS.append((suite, name, v))
    return v


def absorb(v, code, ctx, msg, tag):
    v.feed(ctx, msg)
    v.finish(code, ctx, len(msg))
    v.collect(code, ctx, V.digest(code, msg), tag)


def init(v, code, ctx, dmaen=0):
    v.sel(code, ctx, dmaen)
    v.cmd(INIT)
    v.add(READY)


def final(v, tail=0):
    v.add('apbw %03x %x' % (LEN, tail))
    v.cmd(FINAL)


def message(v, code, ctx, msg, extra=0):
    v.add('apbw %03x %08x' % (CTRL, ctrl(code, ctx) | extra))
    v.cmd(INIT)
    v.add(READY)
    v.feed(ctx, msg)
    final(v, len(msg) % v.wb)


def pb01():
    """Init right after a soft reset, while the zeroing sweep still runs."""
    for name, code, ctx, mode in (('PB01_bug_srst_init_same_write', 1, 0, 'one'), ('PB01_bug_init_next_write_ctx15', 1, 15, 'two'),
                                  ('PB01_ctl_init_after_40_cycles', 1, 15, 'late'), ('PB01_ctl_sha3_same_write', 9, 0, 'one')):
        v = new('review_dma64', name)
        v.sel(code, ctx)
        if mode == 'one':
            v.cmd(SRST | INIT)
        else:
            v.cmd(SRST)
            if mode == 'late':
                v.add('wait 40')
            v.cmd(INIT)
        v.add(READY)
        absorb(v, code, ctx, ABC, name)
        v.chk(RAW, CFG, 0, name + '_no_cfg_event')
    v = new('review_dma64', 'PB01_nbr_all_16_contexts_after_reset')
    for c in range(16):
        v.sel(1, c)
        v.cmd(INIT)
        v.feed(c, b'ABCDEFGH')
    v.cmd(SRST)
    for c in range(16):
        v.sel(1, c)
        v.cmd(INIT)
    for c in range(16):
        absorb(v, 1, c, ABC + bytes([c]), 'nbr_ctx%d' % c)


def pb02():
    """100 bytes are two SHA-256 blocks: the fault hits block 1 while the last block is queued."""
    for name, resp, n, inj in (('PB02_bug_fault_before_last_block_resp0', 0, 100, 1), ('PB02_bug_fault_before_last_block_resp3', 3, 100, 1),
                               ('PB02_ctl_fault_in_last_block', 0, 40, 1), ('PB02_ctl_no_fault', 0, 100, 0)):
        v = new('review_dma64', name)
        msg = bytes(range(n))
        v.add('apbw %03x %08x' % (SEC, sec(resp, dup=1)))
        init(v, 1, 0)
        if inj:
            v.add('inj 0 10 5')
        v.feed(0, msg)
        final(v, n % 8)
        v.add('wait 600')
        if not inj:
            v.collect(1, 0, V.digest(1, msg), name)
            v.chk(RAW, FLT, 0)
            continue
        v.add('chkinj_inc')
        v.chk(RAW, FLT, FLT, name + '_fault_event')
        v.chk(STS, 0xF00, 0xF00, name + '_state_stays_F')
        v.chk(RAW, 1, 0, name + '_no_done_event')
        v.chk(LVL, 0xFFFF0000, 0, name + '_no_digest_words')
        if resp == 0:
            v.add('tag %s_window_read' % name)
            for c in ('rwin 1', 'rclr', 'axir 0 4', 'expz 4'):
                v.add(c)
    v = new('review_redo64', 'PB02_nbr_recompute_fault_in_first_pass')
    v.add('apbw %03x %08x' % (SEC, sec(0, dup=1, redo=1)))
    init(v, 1, 0)
    v.add('inj 0 10 5')
    v.feed(0, ABC)
    final(v, 3)
    v.add('wait 600')
    v.add('chkinj_inc')
    v.chk(RAW, FLT, FLT, 'redo_fault_event')
    v.chk(STS, 0xF00, 0xF00, 'redo_state_stays_F')
    v.chk(RAW, 1, 0, 'redo_no_done_event')


def pb03():
    """RDATA of a waiting beat. A beat presented before the digest is zero with SLVERR (DEC-043) and stays so."""
    for name, early in (('PB03_bug_read_before_digest', 1), ('PB03_ctl_read_after_digest', 0)):
        v = new('review_dma64', name)
        v.start(1, 0)
        v.feed(0, ABC)
        v.add('rwin 1')
        v.add('rclr')
        if early:
            for c in ('rhold 1', 'wait 3', 'axirbg 0 4', 'wait 10'):
                v.add(c)
        v.finish(1, 0, 3)
        v.add('wait 40')
        if not early:
            for c in ('rhold 1', 'wait 3', 'axirbg 0 4', 'wait 60'):
                v.add(c)
        for c in ('tag ' + name, 'chkunst', 'rhold 0', 'waitbg', 'expr %d' % (2 if early else 0)):
            v.add(c)
        ws = V.words(V.digest(1, ABC), 8)
        v.add('expect 32 4 ' + ' '.join(v.hx(w) for w in ([0] + ws[:3] if early else ws)))


def pb04():
    """The gate rises while the first of 8 read beats waits."""
    for name, inj in (('PB04_bug_gate_during_read_burst', 1), ('PB04_ctl_no_fault', 0)):
        v = new('review_dma64', name)
        v.add('apbw %03x %08x' % (SEC, sec(1, dup=1)))
        message(v, 3, 1, ABC)
        for c in (DONE, 'wait 40', 'rwin 1', 'rclr', 'rhold 1', 'wait 3', 'axirbg 1 8', 'wait 10'):
            v.add(c)
        if inj:
            v.add('inj 0 10 5')
        message(v, 1, 0, ABC)
        v.add('wait 200')
        if inj:
            v.add('chkinj_inc')
        for c in ('tag ' + name, 'rhold 0', 'waitbg', 'expr %d' % (2 if inj else 0), 'chknz %d' % (1 if inj else 8), 'chkunst'):
            v.add(c)


def pb05():
    """The lock rises during a write burst that waits for FIFO space."""
    for name, inj in (('PB05_bug_lock_during_write_burst', 1), ('PB05_ctl_no_fault', 0)):
        v = new('review_dma64', name)
        v.add('apbw %03x %08x' % (SEC, sec(2, dup=1)))
        init(v, 1, 1)
        init(v, 1, 0)
        if inj:
            v.add('inj 0 10 5')
        v.feed(0, bytes(range(100)))
        for c in ('axiwbg 1 256', 'wait 6000', 'tag ' + name):
            v.add(c)
        if inj:
            v.add('chkinj_inc')
            v.chk(STS, 8, 8, name + '_locked')
        v.add('tag %s_burst_completes' % name)
        v.add('chkbg 0')
        v.add('chkbgb %d' % (2 if inj else 0))
        if inj:
            v.cmd(SRST)
            for c in ('wait 1000', 'tag %s_after_soft_reset' % name, 'chkbg 0'):
                v.add(c)


def pb06():
    """Eight messages by DMA; the last burst is shorter than the programmed one."""
    for name, nwords, ackshort in (('PB06_bug_17_words_short_burst_acked', 17, 1), ('PB06_ctl_16_words', 16, 1),
                                   ('PB06_ctl_17_words_short_not_acked', 17, 0)):
        v = new('review_dma64', name)
        v.add('dmaman 1')
        v.add('apbw %03x 00000010' % DMAC)
        v.sel(1, 0, 1)
        for m in range(8):
            msg = bytes((m * 7 + i) & 255 for i in range(nwords * 8))
            tag = '%s_msg%d' % (name, m + 1)
            v.add('tag ' + tag)
            init(v, 1, 0, 1)
            ws = V.words(msg, 8)
            for i in range(0, nwords, 16):
                ch = ws[i:i + 16]
                if len(ch) == 16 or ackshort:
                    v.add('waitin')
                v.add('axiw 0 %d %s' % (len(ch), ' '.join(v.hx(w) for w in ch)))
            final(v)
            v.add(DONE)
            v.collect(1, 0, V.digest(1, msg), tag)
            v.add('poll 060 f00 0 2000')


def pb07():
    """A request that is not acknowledged is withdrawn when its condition ends; the next message works."""
    for how in ('final', 'disable', 'select'):
        v = new('review_dma64', 'PB07_bug_withdraw_on_' + how)
        v.add('dmaman 1')
        v.add('apbw %03x 10' % DMAC)
        v.sel(1, 0, 1)
        v.cmd(INIT)
        for c in ('wait 20', 'tag PB07_request', 'chkreq 1 0'):
            v.add(c)
        if how == 'final':
            final(v)
        elif how == 'disable':
            v.sel(1, 0, 0)
        else:
            v.sel(1, 1, 1)
        for c in ('wait 10', 'tag PB07_withdrawn_' + how, 'chkreq 0 0'):
            v.add(c)
        v.sel(1, 2, 1)
        v.cmd(INIT)
        for c in ('wait 20', 'tag PB07_next_message', 'waitin', 'wait 10'):
            v.add(c)
    v = new('review_dma64', 'PB07_ctl_request_holds')
    v.add('dmaman 1')
    v.add('apbw %03x 10' % DMAC)
    v.sel(1, 0, 1)
    v.cmd(INIT)
    for c in ('wait 500', 'chkreq 1 0', 'waitin'):
        v.add(c)


def pb08():
    """An output burst above PARA_OUT_DEPTH can be served only with a timeout (DEC-040)."""
    for name, burst, tmo, cfg in (('PB08_bug_burst_above_output_depth', 64, 0, 1), ('PB08_ctl_with_timeout', 64, 50, 0),
                                  ('PB08_ctl_legal_burst', 16, 0, 0)):
        v = new('review_dma64', name)
        v.add('dmaman 1')
        v.add('apbw %03x %08x' % (DMAC, tmo << 16 | burst))
        v.sel(1, 0, 1)
        v.cmd(INIT)
        v.add('wait 20')
        v.chk(RAW, CFG, 0, name + '_input_burst_is_legal')
        v.add('waitin')
        final(v)
        v.add('wait 400')
        v.chk(RAW, CFG, CFG if cfg else 0, name + '_cfg_event')
        v.add('tag ' + name)
        if tmo:
            v.add('chkreq 0 1')


def pb09():
    """32-bit window: words arrive between the timeout request and its acknowledge."""
    for name, tmo in (('PB09_bug_words_after_request', 1), ('PB09_ctl_long_timeout', 60)):
        v = new('review_dma32', name)
        v.add('dmaman 1')
        v.add('apbw %03x %08x' % (DMAC, tmo << 16 | 32))
        init(v, 3, 0)
        init(v, 1, 1)
        v.sel(3, 0)
        final(v)
        v.sel(1, 1)
        v.cmd(FINAL)
        v.sel(3, 0, 1)
        v.add('wait 300')
        v.add('waitout')
        v.chk(DVLD, 0x1FF, 16, name + '_valid_words')


def pb10():
    """A write that clears bit 0 of sha_irq_raw at every offset around the done event of context 1."""
    for name, offs in (('PB10_bug_sweep_0_to_90', range(0, 91)), ('PB10_ctl_clear_long_after', (150, 200))):
        v = new('review_dma64', name)
        for n in offs:
            v.start(1, 0)
            v.finish(1, 0, 0)
            v.chk(RAW, 1, 1, '%s_off%d_ctx0_done' % (name, n))
            v.start(1, 1)
            final(v)
            v.add('wait %d' % n)
            v.add('apbw %03x 1' % RAW)
            v.add('wait 150')
            v.chk(RAW, 3, 2, '%s_off%d_bit0_cleared_bit1_set' % (name, n))
            for c in (0, 1):
                v.sel(1, c)
                v.cmd(ABORT)
                v.add('poll 060 3 2 20000')
            v.clear_irq()


def pb11():
    """Length error: kind 5, context and address 0. The testbench presets the byte counter."""
    v = new('review_dma64', 'PB11_bug_length_error_kind')
    init(v, 1, 0)
    v.add('ctot 0 %016x' % ((1 << 61) - 16))
    v.add('axiw 0 3 1 2 3')
    v.add('wait 80')
    v.chk(RAW, AXI_LEN_EV, AXI_LEN_EV, 'PB11_event')
    v.chk(ERR, 0xF1F, 0x500, 'PB11_kind_5_context_0')


def pb12():
    """Options that are not built: one configuration event each, no other effect (DEC-041)."""
    options = (('mask', CTRL, ctrl(1, 0) | 1 << 24), ('dma', CTRL, ctrl(1, 0, 1)), ('dup', SEC, sec(3, dup=1)), ('parity', SEC, sec(3, par=1)),
               ('recompute', SEC, sec(3, redo=1)), ('alarm', SEC, sec(11)), ('clear', CMD, CLEAR))
    built = ('dma', 'dup', 'alarm', 'clear')              # built in review_dma64
    for name, suite, exp in (('PB12_bug_unbuilt_options', 'review_min64', 1), ('PB12_ctl_built_options', 'review_dma64', 0)):
        v = new(suite, name)
        for tag, addr, data in options:
            if exp or tag in built:
                v.add('apbw %03x %08x' % (addr, data))
                v.add('wait 10')
                v.chk(RAW, CFG, CFG if exp else 0, name + '_' + tag)
                v.clear_irq()
                v.add('apbw %03x 00030001' % SEC)
                v.sel(1, 0)
        v.hash(1, ABC, 0, 0, name + '_digest')


def pb13():
    """No message data stays in the assembly buffer, the slot or the first recompute result (DEC-039)."""
    for name, suite, redo in (('PB13_bug_buffers_not_zeroed', 'review_dma64', 0), ('PB13_bug_with_recompute', 'review_redo64', 1)):
        v = new(suite, name)
        if redo:
            v.add('apbw %03x %08x' % (SEC, sec(3, redo=1)))
        m = bytes(range(1, 151))
        v.start(1, 0)
        absorb(v, 1, 0, m, name)
        for c in ('wait 60', 'tag %s_after_digest_read' % name, 'chkbuf'):
            v.add(c)
        for c, what in ((ABORT, 'abort'), (CLEAR, 'clear'), (SRST, 'soft_reset')):
            v.start(1, 0)
            v.feed(0, m[:140])
            v.cmd(c)
            for x in ('wait 60', 'tag %s_after_%s' % (name, what), 'chkbuf'):
                v.add(x)
    for name, suite, lens in (('PB13_ctl_digests_without_zeroing', 'review_nozero64', (0, 55, 56, 120, 200)),
                              ('PB13_nbr_digests_with_zeroing', 'review_dma64', (0, 55, 56, 64, 112, 128, 136, 200))):
        v = new(suite, name)
        if suite == 'review_nozero64':
            v.add('apbw %03x 00030000' % SEC)
        for code in (1, 3, 9):
            for n in lens:
                v.start(code, 0)
                absorb(v, code, 0, bytes(range(n)), name[:8])


def sha256_block(block):
    """SHA-256 compression of one block from the initial value (FIPS 180-4, 6.2.2); constants from the primes (4.2.2, 5.3.3)."""
    primes = []
    n = 2
    while len(primes) < 64:
        if all(n % p for p in primes):
            primes.append(n)
        n += 1

    def frac_root(p, e):                  # first 32 bits of the fractional part of the e-th root of p
        x, lo, hi = p << (32 * e), 0, 1 << 48
        while hi - lo > 1:
            mid = (lo + hi) // 2
            lo, hi = (mid, hi) if mid ** e <= x else (lo, mid)
        return lo & 0xffffffff

    m32 = 0xffffffff
    k = [frac_root(p, 3) for p in primes]
    h = [frac_root(p, 2) for p in primes[:8]]

    def rr(x, s):
        return ((x >> s) | (x << (32 - s))) & m32
    w = [int.from_bytes(block[i:i + 4], 'big') for i in range(0, 64, 4)]
    for i in range(16, 64):
        s0 = rr(w[i - 15], 7) ^ rr(w[i - 15], 18) ^ w[i - 15] >> 3
        s1 = rr(w[i - 2], 17) ^ rr(w[i - 2], 19) ^ w[i - 2] >> 10
        w.append((w[i - 16] + s0 + w[i - 7] + s1) & m32)
    a = h[:]
    for i in range(64):
        t1 = a[7] + (rr(a[4], 6) ^ rr(a[4], 11) ^ rr(a[4], 25)) + ((a[4] & a[5]) ^ (~a[4] & m32 & a[6])) + k[i] + w[i]
        t2 = (rr(a[0], 2) ^ rr(a[0], 13) ^ rr(a[0], 22)) + ((a[0] & a[1]) ^ (a[0] & a[2]) ^ (a[1] & a[2]))
        a = [(t1 + t2) & m32, a[0], a[1], a[2], (a[3] + t1) & m32, a[4], a[5], a[6]]
    return b''.join(((x + y) & m32).to_bytes(4, 'big') for x, y in zip(h, a))


def pb14():
    """Length 2^61 - 5 bytes in the last word is legal, 2^61 is not. The testbench presets the byte counter."""
    assert sha256_block(ABC + b'\x80' + bytes(52) + (24).to_bytes(8, 'big')) == hashlib.sha256(ABC).digest()
    for name, tail in (('PB14_bug_partial_word_at_limit', 3), ('PB14_ctl_full_word_above_limit', 0)):
        v = new('review_dma64', name)
        init(v, 1, 0)
        v.add('ctot 0 %016x' % ((1 << 61) - 8))
        v.feed(0, ABC + (b'' if tail else bytes(5)))
        v.add('wait 20')
        final(v, tail)
        v.add('wait 200')
        v.chk(RAW, AXI_LEN_EV, 0 if tail else AXI_LEN_EV, name + '_event')
        if tail:
            v.collect(1, 0, sha256_block(ABC + b'\x80' + bytes(52) + (((1 << 61) - 5) * 8).to_bytes(8, 'big')), name)


def pb15():
    """Reserved burst code 3 gives SLVERR; FIXED and INCR stay legal."""
    v = new('review_dma64', 'PB15_bug_reserved_burst_code')
    init(v, 1, 0)
    for c in ('burst 3', 'axiw 0 1 5', 'expb 2', 'burst 1'):
        v.add(c)
    v.chk(ERR, 0xF00, 0x400, 'PB15_write_kind')
    for c in ('rwin 1', 'rburst 3', 'axir 0 1', 'expr 2', 'rburst 1'):
        v.add(c)
    v = new('review_dma64', 'PB15_ctl_fixed_and_incr')
    init(v, 1, 0)
    for b in (0, 1):
        for c in ('burst %d' % b, 'axiw 0 1 5', 'expb 0', 'rwin 1', 'rburst %d' % b, 'axir 0 1', 'expr 2'):
            v.add(c)
        v.chk(ERR, 0xF00, 0x200, 'PB15_legal_burst_code_empty_fifo')


def pb16():
    """32-bit window: context 1 finishes while the digest of context 0 is pushed."""
    for name, both in (('PB16_bug_two_contexts_finish_together', 1), ('PB16_ctl_one_context', 0)):
        v = new('review_dma32', name)
        init(v, 3, 0)
        if both:
            init(v, 1, 1)
        v.sel(3, 0)
        for c in ('apbw %03x 0' % LEN, 'rwin 1', 'rclr'):
            v.add(c)
        v.cmd(FINAL)
        if both:
            v.sel(1, 1)
            v.cmd(FINAL)
        for c in ('axirbg 0 256', 'waitbg', 'tag ' + name, 'chknz 16'):
            v.add(c)


def pb17():
    """A masked message without a seed is rejected (DEC-064) and does not stop the other contexts."""
    v = new('review_mask64', 'PB17_bug_unseeded_mask_blocks_others')
    v.add('apbw %03x %08x' % (CTRL, ctrl(9, 0) | 1 << 24))
    v.cmd(INIT)
    v.add('wait 100')
    v.chk(RAW, ENT_EV | 1 << 19, ENT_EV | 1 << 19, 'PB17_ent_and_cfg_event')
    message(v, 1, 1, ABC)
    v.add('wait 400')
    v.chk(RAW, 2, 2, 'PB17_other_context_done')
    seed_cmd(v, random.Random(5))
    v.collect(1, 1, V.digest(1, ABC), 'PB17_other_digest')
    message(v, 9, 0, ABC, 1 << 24)
    v.add(DONE)
    v.collect(9, 0, V.digest(9, ABC), 'PB17_masked_digest')
    v = new('review_mask64', 'PB17_ctl_seeded_first')
    seed_cmd(v, random.Random(5))
    message(v, 9, 0, ABC, 1 << 24)
    message(v, 1, 1, ABC)
    v.collect(1, 1, V.digest(1, ABC), 'other_digest')
    v.sel(9, 0)
    v.add(DONE)
    v.collect(9, 0, V.digest(9, ABC), 'masked_digest')
    v.chk(RAW, ENT_EV, 0, 'PB17_no_ent')


def dec043():
    """A digest read without data gets SLVERR and zero, takes no word away and the digest that follows is complete."""
    for suite, codes in (('review_dma64', (1, 3, 9)), ('review_dma32', (1, 3)), ('review_nozero64', (1,)), ('review_min64', (1,))):
        for code in codes:
            name = 'DEC043_bug_early_read_%s_%s' % (V.ALGNAME[code], suite[7:])
            v = new(suite, name)
            init(v, code, 1)
            v.feed(1, ABC)
            for c in ('rwin 1', 'rclr', 'axir 1 4', 'expr 2', 'expz 4'):
                v.add(c)
            v.chk(ERR, 0xFFFFFFFF, 0x00400201, name + '_record')
            v.chk(RAW, UDF, UDF, name + '_event')
            v.chk(STS, 0xF04, 0x100, name + '_not_ready')
            v.add('rclr')
            final(v, 3)
            v.add(DONE)
            n = (V.DLEN[code] + v.wb - 1) // v.wb
            v.chk(LVL, 0xFFFF0000, n << 16, name + '_whole_digest_in_fifo')
            v.add('axir 1 %d' % n)
            v.add('expr 0')
            v.add('expect %d %d %s' % (V.DLEN[code], n, ' '.join(v.hx(w) for w in V.words(V.digest(code, ABC), v.wb))))
            v.add('rclr')
            v.add('axir 1 1')
            v.add('expr 2')
            v.add('expz 1')
            v.chk(STS, 4, 0, name + '_not_ready_after_last_word')
    v = new('review_dma32', 'DEC043_bug_shake_read_faster_than_squeeze')   # a block of 42 words fills the FIFO of 32
    message(v, 12, 0, ABC)
    for c in (DONE, 'rwin 1', 'rclr', 'axir 0 32', 'expr 0', 'axir 0 256', 'expr 2'):
        v.add(c)
    v.chk(RAW, UDF, UDF, 'DEC043_shake_event')
    v.cmd(ABORT)
    v.add('rclr')
    init(v, 1, 0)
    absorb(v, 1, 0, ABC, 'DEC043_next_message')


def dec021():
    """The used entries of both FIFOs are overwritten after the last digest read, abort, clear and soft reset."""
    for suite, codes in (('review_dma64', (1, 3, 9)), ('review_dma32', (1, 12)), ('review_redo64', (1,)), ('review_mask64', (9,))):
        for code in codes:
            name = 'DEC021_bug_fifo_words_kept_%s_%s' % (V.ALGNAME[code], suite[7:])
            v = new(suite, name)
            for n in (3, 1100):               # a short message, and one that wraps the input FIFO
                m = bytes(1 + i % 255 for i in range(n))
                init(v, code, 1)
                if code == 12:
                    v.feed(1, m)
                    final(v, n % v.wb)
                    for c in (DONE, 'rwin 1', 'rclr', 'axir 1 8', 'expr 0'):
                        v.add(c)
                    v.cmd(ABORT)              # a SHAKE context ends only by abort
                else:
                    absorb(v, code, 1, m, name)
                for c in ('wait 160', 'tag %s_after_%d_bytes' % (name, n), 'chkfz 1'):
                    v.add(c)
    v = new('review_dma64', 'DEC021_bug_abort_clear_soft_reset')
    m = bytes(range(1, 121))
    for c, what in ((ABORT, 'abort'), (CLEAR, 'clear'), (SRST, 'soft_reset')):
        for k in (0, 7, 15):
            init(v, 1, k)
            v.feed(k, m)
        for k in (0, 7, 15):
            if c != SRST:
                v.sel(1, k)
            if c != SRST or k == 0:
                v.cmd(c)
        v.add('wait 160')
        for k in (0, 7, 15):
            v.add('tag %s_ctx%d' % (what, k))
            v.add('chkfz %d' % k)
    v = new('review_dma64', 'DEC021_bug_words_of_before_a_reset')
    init(v, 1, 4)
    v.feed(4, m)
    v.add('rstb 6')
    v.add('wait 20')
    v.cmd(SRST)
    v.add('wait 160')
    v.add('chkfz 4')
    # the next message starts while the storage is being overwritten; the bus waits, no word is lost
    v = new('review_dma64', 'DEC021_nbr_next_message_at_once')
    for code in (1, 3, 9):
        for n in (0, 1, 8, 64, 200, 512, 700):
            v.sel(code, 2)
            v.cmd(INIT)
            absorb(v, code, 2, bytes((7 * i + n) % 256 for i in range(n)), 'len%d' % n)
    # two clears close together, then a message whose first word comes 0 to 11 cycles after the init
    for suite in ('review_dma64', 'review_min64'):
        v = new(suite, 'DEC021_nbr_two_clears_then_message_%s' % suite[7:])
        for used in (0, 1):
            for gap in range(12):
                if used:
                    init(v, 1, 0)
                    v.feed(0, m[:16])
                v.cmd(ABORT)
                v.cmd(ABORT)
                v.cmd(INIT)
                if gap:
                    v.add('wait %d' % gap)
                absorb(v, 1, 0, m[:24], 'used%d_gap%d' % (used, gap))
    # a clear during the overwrite of the same context, and another context that works meanwhile
    v = new('review_dma64', 'DEC021_nbr_clear_during_overwrite')
    init(v, 1, 3)
    for w in (0, 4, 9, 20, 40, 70):
        init(v, 3, 0)
        v.feed(0, m)
        v.cmd(ABORT)
        if w:
            v.add('wait %d' % w)
        v.cmd(ABORT)
        v.feed(3, m[:8])
        v.add('wait 160')
        v.add('tag wait%d' % w)
        v.add('chkfz 0')
        init(v, 3, 0)
        absorb(v, 3, 0, m, 'wait%d' % w)
    v.sel(1, 3)
    absorb_tail = m[:8] * 6
    v.finish(1, 3, len(absorb_tail))
    v.collect(1, 3, V.digest(1, absorb_tail), 'other_context')
    v = new('review_dma64', 'DEC021_nbr_soft_reset_all_contexts')
    for c in range(16):
        init(v, 1, c)
        v.feed(c, m[:8 * (c + 1) if c < 15 else 120])
    v.cmd(SRST)
    for c in range(16):
        v.sel(1, c)
        v.cmd(INIT)
    for c in range(16):
        absorb(v, 1, c, ABC + bytes([c]), 'ctx%d' % c)


def write_all():
    os.makedirs(OUT, exist_ok=True)
    for suite, dw in SUITE_DW.items():
        f = T(dw)
        for s, name, v in TESTS:
            if s != suite:
                continue
            # testbench state left by the test before, then a reset; every tag starts with the name of the test
            for c in ('dmaman 0', 'rhold 0', 'burst 1', 'rburst 1', 'rclr', 'static 0 1', 'rstb 6', 'wait 20', 'tag ' + name):
                f.add(c)
            for c in v.L:
                if c.startswith('tag ') and not c[4:].startswith(name):
                    c = 'tag %s:%s' % (name, c[4:])
                f.add(c)
        f.add('end')
        f.save(os.path.join(OUT, '%s_dw%d.vec' % (suite, dw)))


for _pb in (pb01, pb02, pb03, pb04, pb05, pb06, pb07, pb08, pb09, pb10, pb11, pb12, pb13, pb14, pb15, pb16, pb17, dec043, dec021):
    _pb()

if __name__ == '__main__':
    write_all()
    print('review vectors written: %d tests' % len(TESTS))
