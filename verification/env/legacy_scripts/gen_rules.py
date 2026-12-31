"""Tests of the interface rules that the designer decided on 2026-12-30 (TEST-055 to TEST-060, DEC-063 to DEC-067).

Every expected value comes from the specification (section or decision in the tag) or from hashlib, never from the RTL.
Run: python gen_rules.py
"""
import os
import random

import vec_lib as V
from gen_directed import T, ctrl, CTRL, CMD, LEN, DMAC, SEC, STS, LVL, DVLD, ERR, RAW, INIT, FINAL, ABORT, CLEAR, SRST
from gen_fault import sec, recover, FLT
from gen_mask import seed_cmd

OUT = os.path.join(V.VER, 'vec')
OVF, AXI, CFG, ENT = 1 << 16, 1 << 18, 1 << 19, 1 << 21
OUTLVL = 0xFFFF0000


def fresh(v, code=1, ctx=0, init=True):
    v.srst()
    v.add('wait 100')
    v.clear_irq()
    v.sel(code, ctx)
    if init:
        v.cmd(INIT)
        v.add('poll 060 f00 100 2000')


def put(v, ctx, ws):
    v.add('axiw %d %d %s' % (ctx, len(ws), ' '.join(v.hx(w) for w in ws)))


def pattern(v, n):
    """Bytes of the words that the testbench commands axiwx and axiwbg write (function f_pat, seed 7)."""
    return b''.join(((i * 0x9E3779B1 + j * 0x85EBCA6B + 7) & 0xFFFFFFFF).to_bytes(4, 'little')
                    for i in range(n) for j in range(v.wb // 4))


def digest_of(v, code, ctx, msg, tag):
    """final, then the whole digest equals the reference."""
    v.finish(code, ctx, len(msg))
    v.add('rclr')
    v.collect(code, ctx, V.digest(code, msg), tag)


def strobe(v, rng):
    """TEST-055: one beat with a partial strobe, at each position of the burst (DEC-063, WF-002)."""
    full = (1 << v.wb) - 1
    for n, k in ((2, 0), (2, 1), (3, 1), (8, 0), (8, 3), (8, 7)):
        for st in (0, 1, full >> 1, full ^ 1):
            t = 'R055_strobe_%x_beat_%d_of_%d' % (st, k, n)
            m = V.rnd_msg(rng, n * v.wb)
            ws = V.words(m, v.wb)
            fresh(v)
            v.add('tag ' + t)
            v.add('strbl %x' % st)
            v.add('strbk %d' % k)
            put(v, 0, ws)
            v.add('strblo')
            v.add('expb 2')
            v.chk(ERR, 0xF00, 0x400, t + '_kind_4')
            v.chk(RAW, AXI | OVF, AXI, t + '_axi_event')
            v.chk(LVL, 0xFFFF, n - 1, t + '_good_beats_stored')
            # the stored beats are the good ones, in order: the digest is that of the message without the bad beat
            digest_of(v, 1, 0, m[:k * v.wb] + m[(k + 1) * v.wb:], t + '_digest_without_the_bad_beat')
    # recovery of section 12: abort, then the whole message again
    m = V.rnd_msg(rng, 5 * v.wb)
    fresh(v)
    v.add('strbl 1')
    v.add('strbk 2')
    put(v, 0, V.words(m, v.wb))
    v.add('strblo')
    v.sel(1, 0)
    v.cmd(ABORT)
    v.add('poll 060 f00 0 2000')
    v.hash(1, m, 0, 0, 'R055_whole_message_again_after_abort')


def offsets(v, rng):
    """TEST-055: the start address alone selects context and direction (6.3)."""
    for off, n in ((0x7F0, 4), (0x800 - v.wb, 2), (0, 16), (0x400, 256 // (v.wb // 4)), (0x7F8, 32)):
        t = 'R055_burst_from_%03x_%d_beats' % (off, n)
        m = V.rnd_msg(rng, n * v.wb)
        fresh(v)
        v.sel(1, 1)
        v.cmd(INIT)
        v.add('poll 060 f00 100 2000')
        v.add('woff %x' % off)
        v.add('tag ' + t)
        put(v, 0, V.words(m, v.wb))
        v.add('woff 0')
        v.add('expb 0')
        v.chk(RAW, AXI | OVF, 0, t + '_no_error')
        v.chk(LVL, 0xFFFF, 0, t + '_other_context_empty')
        digest_of(v, 1, 0, m, t + '_digest')


def open_burst(v, rng, ind):
    """TEST-056: abort, clear and soft reset while a write burst waits for room; init before the burst has ended (DEC-063)."""
    for name, c in (('abort', ABORT), ('clear', CLEAR), ('srst', SRST)):
        t = 'R056_%s_in_open_burst' % name
        fresh(v)
        stop(v)
        v.add('axiwx 0 %d' % (ind - 4))
        v.add('axiwbg 0 32')
        v.add('wait 60')
        v.add('tag ' + t)
        v.add('chkbg 1')
        v.chk(LVL, 0xFFFF, ind, t + '_fifo_full')
        v.cmd(c)
        v.add('waitbg')
        v.add('chkbgb 2')
        v.sel(1, 0)
        v.chk(LVL, 0xFFFF, 0, t + '_nothing_stored')
        v.chk(STS, 0xF00, 0, t + '_context_free')
        v.chk(RAW, OVF, OVF, t + '_ovf_event')
        v.chk(ERR, 0xF00, 0x100, t + '_kind_1')
        v.add('wait 200')
        v.hash(1, V.rnd_msg(rng, 90), 0, 0, t + '_next_message')
    # init while beats of the old burst are still coming: none of them enters the new message
    for name, c in (('abort', ABORT), ('clear', CLEAR)):
        for both in (1, 0):
            t = 'R056_%s_%s_init_in_open_burst' % (name, 'with' if both else 'then')
            m = V.rnd_msg(rng, 11 * v.wb + 3)
            fresh(v)
            stop(v)
            v.add('axiwx 0 %d' % (ind - 4))
            v.add('axiwbg 0 250')
            v.add('wait 60')
            v.add('tag ' + t)
            v.add('chkbg 1')
            if both:
                v.cmd(c | INIT)
            else:
                v.cmd(c)
                v.cmd(INIT)
            v.add('poll 060 f00 100 2000')
            v.add('chkbg 1')                                 # the old burst is still open
            v.add('waitbg')
            v.add('chkbgb 2')
            v.chk(LVL, 0xFFFF, 0, t + '_no_old_word_in_the_new_message')
            v.sel(1, 0)
            put(v, 0, V.words(m, v.wb))
            v.add('expb 0')
            digest_of(v, 1, 0, m, t + '_digest_of_the_new_message')


def stop(v):
    """Core disabled (sha_ctrl.en = 0) with context 0 selected: it takes words but does not process them."""
    v.add('apbw %03x %08x' % (CTRL, ctrl(1, 0, 0, 0)))


def waiting(v, rng, ind):
    """TEST-057: a masked message is not opened before the seed (DEC-064); a full FIFO holds the write channel only while
    software stops the core or for the short time of a new seed."""
    m1 = V.rnd_msg(rng, 70)
    m2 = V.rnd_msg(rng, 300)
    t = 'R057_masked_init_without_seed'
    fresh(v, 1, 0, init=False)
    v.chk(STS, 0x20, 0, t + '_not_seeded')
    v.mask = 1
    v.sel(9, 0)
    v.cmd(INIT)
    v.add('wait 20')
    v.chk(RAW, CFG | ENT, CFG | ENT, t + '_cfg_and_ent_event')
    v.chk(STS, 0xF00, 0, t + '_context_stays_free')
    v.add('tag ' + t + '_words_rejected_at_once')
    put(v, 0, [1, 2, 3])
    v.add('expb 2')
    v.mask = 0
    v.clear_irq()
    v.hash(1, m1, 1, 0, t + '_other_context_works')
    v.hash(9, m2, 0, 0, t + '_unmasked_message_needs_no_seed')
    v.mask = 1
    v.hash(1, m1, 0, 0, t + '_mask_bit_is_ignored_for_sha2')
    v.chk(RAW, CFG | ENT, 0, t + '_no_event_for_legal_messages')
    seed_cmd(v, random.Random(4))
    v.hash(9, m2, 0, 0, t + '_accepted_after_the_seed')
    # a new seed during a masked message: the write channel waits for a limited time and no word is lost
    t = 'R057_new_seed_in_masked_message'
    v.sel(9, 0)
    v.cmd(INIT)
    v.add('poll 060 f00 100 2000')
    v.add('axiwbg 0 250')
    for i in range(8):
        v.add('apbw %03x %08x' % (0x20 + 4 * i, rng.getrandbits(32)))
    v.cmd(1 << 5)
    v.add('tag ' + t)
    v.add('waitbg')
    v.add('chkbgb 0')
    digest_of(v, 9, 0, pattern(v, 250), t + '_digest')
    v.mask = 0
    # software stops the core: the full FIFO holds the write channel until abort or enable
    for how in ('abort', 'enable'):
        t = 'R057_core_disabled_released_by_%s' % how
        fresh(v)
        stop(v)
        v.add('axiwx 0 %d' % (ind - 4))
        v.add('axiwbg 0 32')
        v.add('wait 400')
        v.add('tag ' + t)
        v.add('chkbg 1')
        v.chk(LVL, 0xFFFF, ind, t + '_fifo_full')
        if how == 'abort':
            v.cmd(ABORT)
            v.add('waitbg')
            v.add('chkbgb 2')
        else:
            v.sel(1, 0)
            v.add('waitbg')
            v.add('chkbgb 0')
            digest_of(v, 1, 0, pattern(v, ind - 4) + pattern(v, 32), t + '_digest')
        v.sel(1, 1)
        v.hash(1, m1, 1, 0, t + '_other_context_writes_again')
    # a free context rejects at once, also while its FIFO is overwritten; after init the beat waits and is taken (10.4)
    fresh(v)
    stop(v)
    v.add('axiwx 0 %d' % (ind - 4))
    v.cmd(ABORT)
    v.add('tag R057_free_context_rejects_during_overwrite')
    put(v, 0, [5])
    v.add('expb 2')
    v.chk(ERR, 0xF00, 0x100)
    v.clear_irq()
    m = V.rnd_msg(rng, 3 * v.wb)
    fresh(v)
    stop(v)
    v.add('axiwx 0 %d' % (ind - 4))
    v.cmd(ABORT)
    v.sel(1, 0)
    v.cmd(INIT)
    v.add('tag R057_init_during_overwrite')
    put(v, 0, V.words(m, v.wb))
    v.add('expb 0')
    v.chk(RAW, OVF | AXI, 0)
    digest_of(v, 1, 0, m, 'R057_init_during_overwrite_digest')


def limits(v, rng, ind, outd):
    """TEST-058: burst sizes 1 to the smaller of 256 and PARA_IN_DEPTH for the input channel, 1 to 256 for the output
    channel (DEC-065)."""
    v.add('dmaman 1')
    top = min(256, ind)
    for b in (0, 1, top - 1, top, top + 1, 257, 511):
        ok = 1 <= b <= top
        t = 'R058_burst_%d_depth_%d' % (b, ind)
        fresh(v)
        v.add('apbw %03x %08x' % (DMAC, b))
        v.add('wait 5')
        v.chk(RAW, CFG, 0, t + '_no_event_without_dmaen')
        v.sel(1, 0, 1)
        v.add('wait 10')
        v.add('tag ' + t)
        v.add('chkreq %d 0' % ok)
        v.chk(RAW, CFG, 0 if ok else CFG, t + '_event')
        v.sel(1, 0, 0)
        v.add('wait 10')
    # a size above the input FIFO is an error only while the selected context takes message words
    if top < 256:
        t = 'R058_burst_%d_input_depth_%d' % (top + 1, ind)
        fresh(v, init=False)
        v.add('apbw %03x %08x' % (DMAC, top + 1))
        v.sel(1, 0, 1)
        v.add('wait 10')
        v.chk(RAW, CFG, 0, t + '_no_event_in_a_free_context')
        v.cmd(INIT)
        v.add('poll 060 f00 100 2000')
        v.add('wait 10')
        v.chk(RAW, CFG, CFG, t + '_event_after_init')
        v.sel(1, 0, 0)
        v.add('wait 10')
    # output channel: a digest waits and the timer runs; 1 to 256 words are legal, whatever the depth of the input FIFO is
    nd = 32 // v.wb
    for b in (nd, top, top + 1, 255, 256, 257):
        ok = b <= 256
        t = 'R058_output_burst_%d_depth_%d_%d' % (b, ind, outd)
        m = V.rnd_msg(rng, 40)
        fresh(v)
        v.feed(0, m)
        v.finish(1, 0, len(m))
        v.add('poll 060 4 4 20000')
        v.add('apbw %03x %08x' % (DMAC, (20 << 16) | b))
        v.sel(1, 0, 1)
        v.add('wait 60')
        v.add('tag ' + t)
        v.add('chkreq 0 %d' % ok)
        v.chk(RAW, CFG, 0 if ok else CFG, t + '_event')
        if ok:                                               # the digest, then zero words up to the burst size
            ws = V.words(V.digest(1, m), v.wb) + [0] * (b - nd)
            v.add('waitout')
            v.add('rclr')
            v.add('axir 0 %d' % b)
            v.add('expr 0')
            v.add('expect %d %d %s' % (b * v.wb, b, ' '.join(v.hx(w) for w in ws)))
        v.sel(1, 0, 0)
        v.add('wait 10')
    v.add('apbw %03x 10' % DMAC)
    v.add('dmaman 0')


def empty(v, codes):
    """TEST-059: final without a word needs a tail of 0; any other tail is rejected and the context stays open (DEC-066)."""
    for c in codes:
        for tail in list(range(1, v.wb)) + [v.wb, 255]:
            t = 'R059_%s_no_word_tail_%d' % (V.ALGNAME[c], tail)
            fresh(v, c)
            v.add('apbw %03x %x' % (LEN, tail))
            v.cmd(FINAL)
            v.add('wait 300')
            v.chk(RAW, CFG, CFG, t + '_cfg_event')
            v.chk(STS, 0xF04, 0x100, t + '_still_absorbing')
            v.clear_irq()
            if tail % 2:                                     # the lost words are written now, or the message is really empty
                m = V.rnd_msg(random.Random(tail), v.wb + min(tail, v.wb - 1))
                put(v, 0, V.words(m, v.wb))
            else:
                m = b''
            digest_of(v, c, 0, m, t + '_then_%s' % ('written' if m else 'empty'))
            v.chk(RAW, CFG | AXI | OVF, 0, t + '_no_event_after')
        # the word and the final command one after the other: one word with a partial tail is legal
        for tail in range(1, v.wb):
            m = V.rnd_msg(random.Random(tail), tail)
            fresh(v, c)
            v.add('apbw %03x %x' % (LEN, tail))
            put(v, 0, V.words(m, v.wb))
            digest_of(v, c, 0, m, 'R059_%s_one_word_tail_%d' % (V.ALGNAME[c], tail))
    v.add('apbw %03x 0' % LEN)


def rules_file(dw, name):
    v = T(dw)
    rng = random.Random(1230 + dw)
    v.add('rstb 6')
    v.add('static 0 1')
    strobe(v, rng)
    offsets(v, rng)
    open_burst(v, rng, 64)
    waiting(v, rng, 64)
    limits(v, rng, 64, 32)
    empty(v, (1, 9))
    v.add('end')
    v.save(os.path.join(OUT, name))


def depth_file(dw, ind, outd, name):
    v = T(dw)
    v.add('rstb 6')
    v.add('static 0 1')
    limits(v, random.Random(1231), ind, outd)
    v.add('end')
    v.save(os.path.join(OUT, name))


def output_file(dw, name):
    """TEST-060: a permanent fault of the read data or read response output at level 2 (DEC-053, DEC-067)."""
    v = T(dw)
    rng = random.Random(1232 + dw)
    v.add('rstb 6')
    v.add('static 0 1')
    for code in (1, 3):
        nw = len(V.digest(code, b'')) // v.wb
        for tgt, nm, extra in ((32, 'data_bit_stuck', 0), (33, 'response_stuck_okay', 4)):
            while True:                                      # bit 9 of the first word is 0, so the first beat is wrong
                m = V.rnd_msg(rng, 50)
                ws = V.words(V.digest(code, m), v.wb)
                if not (ws[0] >> 9) & 1:
                    break
            t = 'F_R060_%s_%s' % (nm, V.ALGNAME[code])
            v.srst()
            v.add('wait 100')
            v.clear_irq()
            v.add('apbw %03x %08x' % (SEC, sec(11, 1, 1, 0)))
            v.sel(code, 0)
            v.cmd(INIT)
            v.add('poll 060 f00 100 2000')
            v.feed(0, m)
            v.finish(code, 0, len(m))
            v.add('waitlvl %d 20000' % nw)
            v.add('rclr')
            v.add('inj %d 0 0' % tgt)
            v.add('tag ' + t)
            v.add('axir 0 %d' % (nw + extra))
            v.add('wait 20')
            v.add('chkinj_inc')
            v.add('chkok %d %d %s' % (1 if tgt == 32 else 0, nw, ' '.join(v.hx(w) for w in ws)))
            if tgt == 32:
                v.add('chkokn 1 1')                          # every beat after the first one is SLVERR
            else:
                v.add('chkokn %d %d' % (nw + extra, nw + extra))   # SLVERR is lost: only the event below protects the digest
            v.add('chklat 3')
            v.chk(RAW, FLT, FLT, t + '_event_after_the_last_beat')
            v.chk(STS, 0x8, 0x8, t + '_locked')
            recover(v, t[2:], code, m)
    v.add('end')
    v.save(os.path.join(OUT, name))


if __name__ == '__main__':
    os.makedirs(OUT, exist_ok=True)
    for d in (64, 32):
        rules_file(d, 'rules_dw%d.vec' % d)
        output_file(d, 'rules_out_dw%d.vec' % d)
    depth_file(64, 16, 32, 'rules_in16_dw64.vec')
