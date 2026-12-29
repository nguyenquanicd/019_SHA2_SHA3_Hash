"""Fault-detection test scripts (TEST-020, REQ-SEC-002): a bit flip of a core register is injected by force, the
detection mechanism of the configuration shall raise the fault event, apply the responses of sha_sec.resp and keep the
digest of the faulty block from being returned (DEC-033 to DEC-035). Expected values come from section 6.4, 11, 12, 18.
Run: python gen_fault.py
"""
import os
import random

import vec_lib as V
from gen_directed import T, CTRL, CMD, LEN, STS, RAW, INIT, FINAL, ABORT, SRST, SEC, ctrl

OUT = os.path.join(V.VER, 'vec')
FLT = 1 << 20
CFG = 1 << 19
AXI, UDF = 1 << 18, 1 << 17


def sec(resp, dup=0, par=0, redo=0, fault=1):
    return (resp << 16) | (redo << 10) | (par << 9) | (dup << 8) | (fault << 4) | 1


def case(v, tag, code, tgt, resp, msg, mech, dly=10, bit=5, inject=True):
    """One injected fault with the responses `resp`; mech = (dup, par, redo)."""
    dup, par, redo = mech
    v.add('tag F_%s' % tag)
    v.add('apbw %03x %08x' % (CMD, SRST))
    v.add('wait 20')
    v.add('apbw %03x %08x' % (RAW, 0xFFFFFFFF))
    v.add('apbw %03x %08x' % (SEC, sec(resp, dup, par, redo)))
    v.sel(code, 0)
    v.cmd(INIT)
    v.add('poll 060 f00 100 2000')
    if inject:
        v.add('inj %d %d %d' % (tgt, dly, bit))
    v.feed(0, msg)
    v.add('apbw %03x %x' % (LEN, len(msg) % v.wb))
    v.cmd(FINAL)
    v.add('wait 3000')
    if inject:
        v.add('chkinj_inc')
    cst = 0 if resp & 4 else 0xF
    v.chk(RAW, FLT, FLT, 'F_%s_fault_event' % tag)
    v.chk(STS, 0xF00, cst << 8, 'F_%s_context_state' % tag)
    v.chk(STS, 0x8, 0x8 if resp & 2 else 0, 'F_%s_locked' % tag)
    v.add('chkalarm %d' % (1 if resp & 8 else 0))
    if resp & 2:
        v.add('tag F_%s_lock_rejects' % tag)
        v.cmd(INIT)
        v.add('wait 20')
        v.chk(RAW, CFG, CFG)
        v.add('win 0')
        v.add('axiw 0 1 %s' % v.hx(7))
        v.add('expb 2')
    if resp & 1:
        v.add('tag F_%s_gate_rejects_digest_read' % tag)
        v.add('rwin 1')
        v.add('rclr')
        v.add('axir 0 1')
        v.add('expr 2')
        v.add('expz 1')
    if resp == 0:
        v.cmd(ABORT)
        v.add('poll 060 3 2 20000')
        v.chk(STS, 0xF00, 0, 'F_%s_abort_frees_faulty_context' % tag)
    # recovery by the soft reset command, then a correct hash with the detection still on
    v.cmd(SRST)
    v.add('wait 20')
    v.chk(STS, 0x8, 0, 'F_%s_unlocked_by_soft_reset' % tag)
    v.add('chkalarm 0')
    v.add('apbw %03x %08x' % (RAW, 0xFFFFFFFF))
    v.hash(code, msg, 0, 25 if code >= 12 else 0, 'F_%s_digest_after_recovery' % tag)
    v.chk(RAW, FLT, 0, 'F_%s_no_false_fault_after_recovery' % tag)


def fault_file(dw, algs, mech, name):
    v = T(dw)
    rng = random.Random(77)
    dup, par, redo = mech
    msg = lambda n: V.rnd_msg(rng, n)
    # 1. detection on, no fault: digests are right and no event (no false positive)
    v.add('tag F_baseline_no_fault')
    v.add('apbw %03x %08x' % (SEC, sec(3, dup, par, redo)))
    for c in (1, 3, 9, 12):
        if c in algs:
            v.hash(c, msg(300), 0, 25 if c >= 12 else 0, 'F_baseline_%s' % V.ALGNAME[c])
    v.chk(RAW, FLT, 0, 'F_baseline_no_event')
    v.chk(STS, 0x8, 0, 'F_baseline_not_locked')
    v.add('chkalarm 0')
    # 2. detection off (sha_sec.fault = 0): the same bit flip is not detected
    v.add('tag F_detection_disabled')
    v.add('apbw %03x %08x' % (SEC, sec(3, dup, par, redo, fault=0)))
    v.sel(1, 0); v.cmd(INIT); v.add('poll 060 f00 100 2000')
    v.add('inj 0 10 5')
    v.feed(0, msg(200)); v.add('apbw %03x %x' % (LEN, 200 % v.wb)); v.cmd(FINAL)
    v.add('wait 1500')
    v.chk(RAW, FLT, 0, 'F_disabled_no_event')
    v.chk(STS, 0xF00, 0x300, 'F_disabled_context_ready')
    v.cmd(ABORT); v.add('poll 060 3 2 20000')
    return v, rng, msg


def case2(v, tag, code, tgt, resp, msg, mech, dly=10, bit=5, cst='F', late=False, out=False, afin=False):
    """Like case() with the options of the parity and recompute tests: cst = 'F' (the context goes to the fault state) or
    'any'; late = the fault is injected after the message words are in the FIFO and before final; out = the fault is injected
    into the output FIFO after the digest is ready and a digest word is read."""
    dup, par, redo = mech
    v.add('tag F_%s' % tag)
    v.add('apbw %03x %08x' % (CMD, SRST))
    v.add('wait 20')
    v.add('apbw %03x %08x' % (RAW, 0xFFFFFFFF))
    v.add('apbw %03x %08x' % (SEC, sec(resp, dup, par, redo)))
    if getattr(v, 'reseed', None):
        v.reseed()
    v.sel(code, 0)
    v.cmd(INIT)
    v.add('poll 060 f00 100 2000')
    if not late and not out and not afin:
        v.add('inj %d %d %d' % (tgt, dly, bit))
    v.feed(0, msg)
    if late:
        v.add('wait 10')
        v.add('inj %d %d %d' % (tgt, dly, bit))
        v.add('wait 10')
    v.add('apbw %03x %x' % (LEN, len(msg) % v.wb))
    v.cmd(FINAL)
    if afin:
        v.add('inj %d %d %d' % (tgt, dly, bit))
    if out:
        v.add('poll 060 4 4 20000')
        v.add('wait 30')
        v.add('inj %d %d %d' % (tgt, 0, bit))
        v.add('wait 10')
        v.add('rwin 1')
        v.add('rclr')
        v.add('axir 0 %d' % max(1, (32 // v.wb)))
    v.add('wait 3000')
    v.add('chkinj_inc')
    v.chk(RAW, FLT, FLT, 'F_%s_fault_event' % tag)
    lockchk = resp & 2
    if cst == 'F':
        v.chk(STS, 0xF00, (0 if resp & 4 else 0xF) << 8, 'F_%s_context_state' % tag)
    elif resp & 4:
        v.chk(STS, 0xF00, 0, 'F_%s_context_state_wiped' % tag)
    v.chk(STS, 0x8, 0x8 if resp & 2 else 0, 'F_%s_locked' % tag)
    v.add('chkalarm %d' % (1 if resp & 8 else 0))
    if lockchk:
        v.add('tag F_%s_lock_rejects' % tag)
        v.cmd(INIT)
        v.add('wait 20')
        v.chk(RAW, CFG, CFG)
        v.add('win 0')
        v.add('axiw 0 1 %s' % v.hx(7))
        v.add('expb 2')
    if resp & 1 and not out:
        v.add('tag F_%s_gate_rejects_digest_read' % tag)
        v.add('rwin 1')
        v.add('rclr')
        v.add('axir 0 1')
        v.add('expr 2')
        v.add('expz 1')
    v.cmd(SRST)
    v.add('wait 20')
    v.chk(STS, 0x8, 0, 'F_%s_unlocked_by_soft_reset' % tag)
    v.add('chkalarm 0')
    v.add('apbw %03x %08x' % (RAW, 0xFFFFFFFF))
    v.add('rclr')
    if getattr(v, 'reseed', None):
        v.reseed()
    v.hash(code, msg, 0, 25 if code >= 12 else 0, 'F_%s_digest_after_recovery' % tag)
    v.chk(RAW, FLT, 0, 'F_%s_no_false_fault_after_recovery' % tag)


def par_file(dw, algs, mech, name):
    v, rng, msg = fault_file(dw, algs, mech, name)
    for resp in (3, 0, 4, 8):
        case2(v, 'par_sha256_core_resp%x' % resp, 1, 0, resp, msg(200), mech, cst='any')
    case2(v, 'par_sha256_core_resp15', 1, 0, 15, msg(200), mech, cst='any')
    case2(v, 'par_sha256_window', 1, 6, 3, msg(200), mech, dly=20, bit=100, cst='any')
    case2(v, 'par_sha512_core', 3, 1, 3, msg(300), mech, cst='any')
    case2(v, 'par_sha512_window', 3, 7, 3, msg(300), mech, dly=20, bit=300, cst='any')
    case2(v, 'par_keccak_state', 9, 2, 3, msg(300), mech, dly=4, bit=700, cst='any')
    case2(v, 'par_context_memory', 1, 8, 3, msg(200), mech, dly=0, bit=9, cst='any')
    case2(v, 'par_context_memory_keccak', 9, 8, 3, msg(300), mech, dly=0, bit=1500, cst='any')
    if not mech[2]:      # with recompute the push window moves and the flip has to be timed again; not tested there
        case2(v, 'par_context_memory_digest_read', 11, 8, 3, msg(40), mech, dly=38, bit=7, cst='any', afin=True)
    case2(v, 'par_input_fifo', 1, 9, 3, msg(40), mech, dly=0, bit=2, cst='any', late=True)
    case2(v, 'par_output_fifo', 1, 10, 3, msg(40), mech, dly=0, bit=2, cst='any', out=True)
    v.add('end')
    v.save(os.path.join(OUT, name))


def redo_file(dw, algs, mech, name):
    v, rng, msg = fault_file(dw, algs, mech, name)
    # first pass (delay 10) and second pass (delay after the first pass ends) of each core
    for resp in (3, 0, 4):
        case2(v, 'redo_sha256_first_pass_resp%x' % resp, 1, 0, resp, msg(200), mech, dly=10)
    case2(v, 'redo_sha256_first_pass_resp15', 1, 0, 15, msg(200), mech, dly=10)
    case2(v, 'redo_sha256_second_pass', 1, 0, 3, msg(200), mech, dly=80, bit=7)
    case2(v, 'redo_sha512_first_pass', 3, 1, 3, msg(300), mech, dly=10)
    case2(v, 'redo_sha512_second_pass', 3, 1, 3, msg(300), mech, dly=100, bit=9)
    case2(v, 'redo_keccak_first_pass', 9, 2, 3, msg(300), mech, dly=4, bit=300)
    case2(v, 'redo_keccak_second_pass', 9, 2, 3, msg(300), mech, dly=30, bit=900)
    v.add('end')
    v.save(os.path.join(OUT, name))


def start_fault(v, tag, resp, mech, code, tgt, dly, bit, msg, regs=True):
    """Soft reset, detection by sha_sec (regs) or left at its reset value, one injected fault in a message."""
    v.add('tag F_%s' % tag)
    v.cmd(SRST)
    v.add('wait 20')
    v.add('apbw %03x %08x' % (RAW, 0xFFFFFFFF))
    if regs:
        v.add('apbw %03x %08x' % (SEC, sec(resp, *mech)))
    v.sel(code, 0)
    v.cmd(INIT)
    v.add('poll 060 f00 100 2000')
    v.add('inj %d %d %d' % (tgt, dly, bit))
    v.feed(0, msg)
    v.add('apbw %03x %x' % (LEN, len(msg) % v.wb))
    v.cmd(FINAL)
    v.add('wait 1500')
    v.add('chkinj_inc')


def blocked_read(v, tag, n):
    """No word of a digest read may be returned as good data: every beat is SLVERR with data 0."""
    v.add('tag F_%s_no_digest_word_returned' % tag)
    v.add('rwin 1')
    v.add('rclr')
    v.add('axir 0 %d' % n)
    v.add('expr 2')
    v.add('expz %d' % n)


def recover(v, tag, code, msg):
    v.cmd(SRST)
    v.add('wait 30')
    v.chk(STS, 0x8, 0, 'F_%s_unlocked_by_soft_reset' % tag)
    v.add('chkalarm 0')
    v.add('apbw %03x %08x' % (RAW, 0xFFFFFFFF))
    v.add('rclr')
    v.hash(code, msg, 0, 25 if code >= 12 else 0, 'F_%s_digest_after_recovery' % tag)
    v.chk(RAW, FLT, 0, 'F_%s_no_false_fault_after_recovery' % tag)


# target, name, algorithm, delay, bit, length: faults between the input FIFO and the core and in the parts of the core
# that had no parity before 2026-12-26
PATH = [(11, 'assembly_buffer', 1, 0, 40, 200), (11, 'assembly_buffer_last_block', 1, 0, 9, 24), (12, 'prefetch_slot', 1, 0, 77, 200),
        (12, 'prefetch_slot_length_field', 1, 0, 500, 24), (11, 'assembly_buffer_sha512', 3, 0, 900, 300),
        (12, 'prefetch_slot_sha3', 9, 0, 1000, 300), (13, 'byte_counter', 1, 60, 3, 200), (13, 'byte_counter_high_bit', 1, 60, 40, 200),
        (17, 'front_end_state', 1, 30, 0, 200), (18, 'early_digest_push', 1, 60, 0, 200)]
CORE = [(14, 'chaining_value', 1, 20, 33, 200), (15, 'done_cycle', 1, 0, 12, 200)]


def path_file(dw, mech, name):
    """The path before the core and the digest words on the bus (DEC-044, DEC-045)."""
    v = T(dw)
    rng = random.Random(261)
    dup, par, _ = mech
    msg = lambda n: V.rnd_msg(rng, n)
    todo = PATH + CORE + ([(16, 'duplicate_byte_counter', 1, 60, 3, 200), (3, 'duplicate_core', 1, 10, 5, 200)] if dup else [])
    for tgt, nm, code, dly, bit, n in todo:
        m = msg(n)
        start_fault(v, 'path_' + nm, 11, mech, code, tgt, dly, bit, m)
        v.chk(RAW, FLT, FLT, 'F_path_%s_fault_event' % nm)
        v.chk(STS, 0x8, 0x8, 'F_path_%s_locked' % nm)
        v.add('chkalarm 1')
        v.add('tag F_path_%s_lock_rejects_write' % nm)
        v.add('win 0')
        v.add('axiw 0 1 %s' % v.hx(7))
        v.add('expb 2')
        blocked_read(v, 'path_' + nm, 32 // v.wb)
        recover(v, 'path_' + nm, code, m)
    if par:
        # output FIFO: the corrupted word itself, first without and then with back pressure on the read channel
        for hold in (0, 1):
            t = 'bus_output_fifo_%s' % ('rready_low' if hold else 'plain')
            m = msg(40)
            v.add('tag F_' + t)
            v.cmd(SRST); v.add('wait 20'); v.add('apbw %03x ffffffff' % RAW)
            v.add('apbw %03x %08x' % (SEC, sec(3, *mech)))
            v.sel(1, 0); v.cmd(INIT); v.add('poll 060 f00 100 2000')
            v.feed(0, m); v.add('apbw %03x %x' % (LEN, len(m) % v.wb)); v.cmd(FINAL)
            v.add('poll 060 4 4 20000'); v.add('wait 30'); v.add('inj 10 0 2'); v.add('wait 10'); v.add('chkinj_inc')
            v.add('tag F_%s_no_corrupted_word_as_good_data' % t)
            v.add('rwin 1'); v.add('rclr')
            if hold:
                v.add('rhold 1'); v.add('axirbg 0 %d' % (32 // v.wb)); v.add('wait 20'); v.add('rhold 0'); v.add('waitbg')
            else:
                v.add('axir 0 %d' % (32 // v.wb))
            v.add('expr 2'); v.add('expz %d' % (32 // v.wb)); v.add('chkunst')
            v.chk(RAW, FLT, FLT, 'F_%s_fault_event' % t)
            recover(v, t, 1, m)
    v.add('end')
    v.save(os.path.join(OUT, name))


FTST = ['core_compare_a', 'core_compare_b', 'seq_compare_a', 'seq_compare_b', 'recompute_compare', 'core_parity', 'context_memory_parity',
        'input_fifo_parity', 'output_fifo_parity', 'context_table_parity', 'assembly_buffer_parity', 'prefetch_slot_parity',
        'digest_selection_compare_a', 'digest_selection_compare_b', 'axi_compare_a', 'axi_compare_b', 'input_fifo_control', 'output_fifo_control']


def ftst_run(v, code, b, sv):
    nm = 'selftest_%s_%s' % (FTST[b], V.ALGNAME[code])
    m = bytes(range(40))
    v.add('tag F_' + nm)
    v.cmd(SRST); v.add('wait 20'); v.add('apbw %03x ffffffff' % RAW); v.add('apbw %03x %08x' % (SEC, sv))
    v.chk(RAW, FLT, 0, 'F_%s_no_event_before' % nm)
    v.add('apbw 01c %08x' % (1 << b))
    v.sel(code, 0); v.cmd(INIT); v.add('wait 60')
    v.feed(0, m); v.add('apbw %03x %x' % (LEN, len(m) % v.wb)); v.cmd(FINAL); v.add('wait 400')
    blocked_read(v, nm, 2)
    v.chk(RAW, FLT, FLT, 'F_%s_checker_reports' % nm)
    v.add('chkalarm 1')
    v.add('apbw 01c 0')
    recover(v, nm, code, m)


def on_file(dw, mech, name):
    """PARA_FAULT_ON = 1 (DEC-046) and the self-test of every checker (DEC-047). sha_sec keeps its reset value, then holds 0."""
    v = T(dw)
    rng = random.Random(262)
    v.chk(0x004, 0x80000000, 0x80000000, 'F_on_capability_bit')
    for nm, regs in (('reset_value', None), ('sec_zero', 0)):
        for tgt, what, dly, bit in ((0, 'core', 10, 5), (12, 'slot', 0, 77)):
            m = V.rnd_msg(rng, 200)
            t = 'on_%s_%s' % (nm, what)
            if regs is not None:
                v.add('apbw %03x %08x' % (SEC, regs))
            start_fault(v, t, 0, mech, 1, tgt, dly, bit, m, regs=False)
            v.chk(RAW, FLT, FLT, 'F_%s_fault_event' % t)
            v.chk(STS, 0x8, 0x8, 'F_%s_locked' % t)
            v.add('chkalarm 1')
            blocked_read(v, t, 32 // v.wb)
            recover(v, t, 1, m)
    v.chk(0x01C, 0xFFFFFFFF, 0, 'F_selftest_register_reset_value')
    for b in range(12):
        ftst_run(v, 1, b, 0x00030001 | (0x400 if b == 4 else 0))
    for code in (3, 9):
        for b in (0, 1, 5):
            ftst_run(v, code, b, 0x00030001)
    v.add('end')
    v.save(os.path.join(OUT, name))


def asil_file(dw, level, name):
    """Safety levels (DEC-049 to DEC-054). level 0: REC-07 only; 1: error detecting code; 2: also the duplicates of the
    digest selection and of the AXI subordinate and the FIFO control check. The build needs PARA_FAULT_REDO = 1 for level > 0."""
    v = T(dw)
    rng = random.Random(263 + level)
    beats = 32 // v.wb
    if level:
        v.chk(0x000, 0x0C000000, level << 26, 'F_asil_capability_field')
        v.chk(0x004, 0x83000000, 0x83000000, 'F_asil_forced_options')

    def locked(t, alarm=1):
        v.chk(RAW, FLT, FLT, 'F_%s_fault_event' % t)
        v.chk(STS, 0x8, 0x8, 'F_%s_locked' % t)
        v.add('chkalarm %d' % alarm)

    # DEC-049: a stuck soft reset acknowledge of one sequencer is itself a fault and must not hide it
    t, m = 'srst_ack_stuck', V.rnd_msg(rng, 200)
    v.add('tag F_' + t)
    v.cmd(SRST); v.add('wait 20'); v.add('apbw %03x ffffffff' % RAW); v.add('apbw %03x %08x' % (SEC, sec(11, 1, 1 if level else 0, 0)))
    v.add('inj 19 20 5'); v.add('wait 60'); v.add('chkinj_inc')
    v.chk(RAW, FLT, FLT, 'F_%s_fault_event' % t)
    v.add('chkalarm 1'); v.chk(STS, 0x8, 0x8, 'F_%s_locked' % t)
    v.add('wait 600'); v.add('chkalarm 1')
    v.feed(0, m[:v.wb * 2])                          # refused while the IP is locked
    blocked_read(v, t, beats)
    recover(v, t, 1, m)
    if not level:
        v.add('end'); v.save(os.path.join(OUT, name)); return

    mech = (1, 1, 0)
    # DEC-050: 1, 2 and 3 flipped bits, in the data and in the check bits
    for msk, nb in ((1, 1), (3, 2), (7, 3), (0x49, 3)):
        v.add('injm %x' % msk)
        for bit, where in ((3, 'data'), (dw - 1, 'edge')):
            case2(v, 'edc_input_fifo_%s_flip%d_%x' % (where, nb, msk), 1, 9, 11, V.rnd_msg(rng, 40), mech, dly=0, bit=bit, cst='any', late=True)
            t = 'edc_output_fifo_%s_flip%d_%x' % (where, nb, msk)
            m = V.rnd_msg(rng, 40)
            v.add('tag F_' + t)
            v.cmd(SRST); v.add('wait 20'); v.add('apbw %03x ffffffff' % RAW); v.add('apbw %03x %08x' % (SEC, sec(11, *mech)))
            v.sel(1, 0); v.cmd(INIT); v.add('poll 060 f00 100 2000')
            v.feed(0, m); v.add('apbw %03x %x' % (LEN, len(m) % v.wb)); v.cmd(FINAL)
            v.add('poll 060 4 4 20000'); v.add('wait 30'); v.add('inj 10 0 %d' % bit); v.add('wait 10'); v.add('chkinj_inc')
            blocked_read(v, t, beats)
            locked(t)
            recover(v, t, 1, m)
        case2(v, 'edc_context_memory_flip%d_%x' % (nb, msk), 1, 8, 11, V.rnd_msg(rng, 200), mech, dly=0, bit=35, cst='any')
    v.add('injm 1')
    # word order and lost write: every word itself is intact
    for tgt, nm, dly, bit in ((20, 'input_fifo_word_lost', 1, 0), (20, 'input_fifo_word_repeated', 3, 1), (22, 'context_store_lost', 0, 0)):
        m = V.rnd_msg(rng, 200)
        start_fault(v, nm, 11, mech, 1, tgt, dly, bit, m)
        locked(nm)
        blocked_read(v, nm, beats)
        recover(v, nm, 1, m)
    for b in [x for x in range(18) if level == 2 or x < 12]:
        ftst_run(v, 1, b, 0x00030001 | (0x400 if b == 4 else 0))
    if level == 2:
        # DEC-051: digest selection
        for dly, bit, code in ((0, 0, 1), (1, 1, 1), (0, 1, 3), (2, 0, 9)):
            nm = 'digest_offset_%s_%d_%d' % (V.ALGNAME[code], dly, bit)
            m = V.rnd_msg(rng, 40)
            start_fault(v, nm, 11, mech, code, 23, dly, bit, m)
            locked(nm)
            blocked_read(v, nm, beats)
            recover(v, nm, code, m)
        # DEC-052: FIFO control
        for tgt, nm, dly, bit in ((24, 'output_level', 5, 0), (24, 'output_level_high_bit', 5, 3), (25, 'input_full_stuck', 3, 200),
                                  (26, 'input_empty_stuck', 3, 200), (27, 'clear_state', 5, 40)):
            m = V.rnd_msg(rng, 200)
            v.add('tag F_' + nm)
            v.cmd(SRST); v.add('wait 80'); v.add('apbw %03x ffffffff' % RAW); v.add('apbw %03x %08x' % (SEC, sec(11, *mech)))
            v.sel(1, 0); v.cmd(INIT); v.add('poll 060 f00 100 2000')
            v.add('inj %d %d %d' % (tgt, dly, bit))
            v.feed(0, m[:v.wb * 4]); v.add('wait 400'); v.add('chkinj_inc')
            locked(nm)
            v.cmd(SRST); v.add('wait 400')                  # both copies of the clear control come to rest
            recover(v, nm, 1, m)
        # DEC-053: AXI subordinate
        for tgt, nm, dly, bit, hold in ((28, 'axi_beat_counter', 0, 1, 0), (29, 'axi_held_word', 1, 7, 1), (30, 'axi_data_output', 0, 9, 1)):
            m = V.rnd_msg(rng, 40)
            v.add('tag F_' + nm)
            v.cmd(SRST); v.add('wait 80'); v.add('apbw %03x ffffffff' % RAW); v.add('apbw %03x %08x' % (SEC, sec(11, *mech)))
            v.sel(1, 0); v.cmd(INIT); v.add('poll 060 f00 100 2000')
            v.feed(0, m); v.add('apbw %03x %x' % (LEN, len(m) % v.wb)); v.cmd(FINAL)
            v.add('poll 060 4 4 20000'); v.add('wait 30'); v.add('rwin 1'); v.add('rclr')
            v.add('inj %d %d %d' % (tgt, dly, bit))
            v.add('rhold %d' % hold); v.add('axirbg 0 %d' % beats); v.add('wait 20'); v.add('rhold 0'); v.add('wait 40')
            v.add('chkinj_inc'); v.add('chklat 3')
            locked(nm)
            v.add('rstc 4')                                  # the bus burst itself may be broken: hardware reset
            v.add('wait 80'); v.add('apbw %03x ffffffff' % RAW); v.add('rclr')
            v.hash(1, m, 0, 0, 'F_%s_digest_after_reset' % nm)
            v.chk(RAW, FLT, 0, 'F_%s_no_false_fault_after_reset' % nm)
        nm, m = 'axi_write_context', V.rnd_msg(rng, 200)
        start_fault(v, nm, 11, mech, 1, 31, 0, 0, m)
        v.add('chklat 3')
        locked(nm)
        recover(v, nm, 1, m)
    v.add('end')
    v.save(os.path.join(OUT, name))


def dup_file(dw, algs, name):
    v, rng, msg = fault_file(dw, algs, (1, 0, 0), name)
    mech = (1, 0, 0)
    for resp in (3, 1, 0, 4, 8, 15):
        case(v, 'sha256_core_resp%x' % resp, 1, 0, resp, msg(200), mech)
    case(v, 'sha256_window_resp3', 1, 6, 3, msg(200), mech, dly=20, bit=100)
    case(v, 'sha512_core_resp3', 3, 1, 3, msg(300), mech)
    case(v, 'sha512_window_resp3', 3, 7, 3, msg(300), mech, dly=20, bit=300)
    case(v, 'sha3_256_core_resp3', 9, 2, 3, msg(300), mech, dly=4, bit=700)
    case(v, 'sha3_512_core_resp15', 11, 2, 15, msg(200), mech, dly=3, bit=1200)
    case(v, 'shake128_core_resp3', 12, 2, 3, msg(400), mech, dly=5, bit=17)
    v.add('end')
    v.save(os.path.join(OUT, name))


def skew_file(dw, codes, resps, mech, name, kinds=(0, 1, 2, 3, 4)):
    """DEC-061: the core and its duplicate report done in different cycles. Every kind of the targets 40 to 42 in the only
    block, in the first of several and with each response: the block is dropped, no digest and no done event follow."""
    v = T(dw)
    rng = random.Random(361)
    for code in codes:
        tgt = 40 if code < 2 else (41 if code < 6 else 42)
        for kind in kinds:
            nm = 'skew_%s_%s' % (V.ALGNAME[code], ('duplicate_flag_early', 'duplicate_ahead', 'duplicate_behind', 'first_flag_early', 'duplicate_pulse')[kind])
            for n in (24, 300):
                for resp in resps:
                    t = '%s_len%d_resp%x' % (nm, n, resp)
                    m = V.rnd_msg(rng, n)
                    v.add('tag F_' + t)
                    v.cmd(SRST); v.add('wait 20'); v.add('apbw %03x ffffffff' % RAW)
                    v.add('apbw %03x %08x' % (SEC, sec(resp, *mech)))
                    v.sel(code, 0); v.cmd(INIT); v.add('poll 060 f00 100 2000')
                    v.add('inj %d %d %d' % (tgt, 8 if tgt == 42 else 20, kind))
                    v.feed(0, m)
                    v.add('apbw %03x %x' % (LEN, n % v.wb)); v.cmd(FINAL)
                    v.add('wait 1500'); v.add('chkinj_inc')
                    v.chk(RAW, FLT | 1, FLT, 'F_%s_fault_event_and_no_done_event' % t)
                    v.chk(STS, 0xF00, 0 if resp & 4 else 0xF00, 'F_%s_context_state' % t)
                    v.chk(0x064, 0xFFFF0000, 0, 'F_%s_no_digest_word' % t)
                    blocked_read(v, t, 2)
                    if resp == 0:
                        # without gate and lock the other context goes on: the mismatch belongs to the dropped block only
                        v.add('rclr')
                        v.start(code, 1); v.feed(1, m); v.finish(code, 1, n)
                        v.collect(code, 1, V.digest(code, m, 0), 'F_%s_other_context_not_dropped' % t)
                        v.sel(code, 1); v.cmd(ABORT)
                        # the words of the dropped message stay in the input FIFO of context 0, so the IP is not idle
                        # until that context is freed; abort frees it because the IP is not locked
                        v.add('wait 200')
                        v.chk(STS, 3, 0 if n > 128 else 2, 'F_%s_idle_with_words_left' % t)
                        v.sel(code, 0); v.chk(STS, 0xF00, 0xF00, 'F_%s_state_kept' % t)
                        v.cmd(ABORT); v.add('poll 060 3 2 20000')
                        v.chk(STS, 0xF00, 0, 'F_%s_context_freed_by_abort' % t)
                    recover(v, t, code, m)
    v.add('end')
    v.save(os.path.join(OUT, name))


def gate_file(dw, codes, mech, name, resps=(0, 1, 2, 3, 8)):
    """The gate and the lock with digest words in the output FIFO. A read of an empty FIFO returns SLVERR and zero anyway, so only
    a digest that waits in the FIFO shows that the response itself stops the read: context 1 holds a good digest, a block of
    context 0 is faulty, then the digest of context 1 is read. No word leaves the FIFO with gate or lock; without them the digest
    is right. The rejected read is an AXI error, not an underflow."""
    v = T(dw)
    rng = random.Random(461)
    for code in codes:
        for resp in resps:
            for late in ((0, 1) if resp & 3 else (0,)):       # late: the burst is accepted before the fault, its first beat waits
                t = 'gate_%s_resp%x%s' % (V.ALGNAME[code], resp, '_during_burst' if late else '')
                m, bad = V.rnd_msg(rng, 40), V.rnd_msg(rng, 24)
                dg = V.digest(code, m, 0)
                n = len(dg) // v.wb
                v.add('tag F_' + t)
                v.cmd(SRST); v.add('wait 20'); v.add('apbw %03x ffffffff' % RAW)
                v.add('apbw %03x %08x' % (SEC, sec(resp, *mech)))
                v.start(code, 1); v.feed(1, m); v.finish(code, 1, len(m))
                v.sel(code, 1); v.add('poll 060 4 4 20000'); v.add('wait 60')
                v.chk(0x064, 0xFFFF0000, n << 16, 'F_%s_digest_waits_in_the_fifo' % t)
                if late:
                    v.add('rwin 1'); v.add('rclr'); v.add('rhold 1'); v.add('wait 3'); v.add('axirbg 1 %d' % n); v.add('wait 10')
                v.sel(1, 0); v.cmd(INIT); v.add('poll 060 f00 100 2000')
                v.add('inj 0 10 5')
                v.feed(0, bad)
                v.add('apbw %03x %x' % (LEN, len(bad) % v.wb)); v.cmd(FINAL)
                v.add('wait 400'); v.add('chkinj_inc')
                v.chk(RAW, FLT | AXI | UDF, FLT, 'F_%s_fault_event_only' % t)
                v.sel(code, 1)
                left = n - 1 if late else n                   # the first beat was decided before the fault
                v.chk(0x064, 0xFFFF0000, left << 16, 'F_%s_words_before_the_read' % t)
                if late:
                    v.add('tag F_%s_only_the_first_beat_is_good' % t)
                    v.add('rhold 0'); v.add('waitbg'); v.add('expr 2'); v.add('chknz 1'); v.add('chkunst')
                    v.chk(RAW, AXI | UDF, AXI, 'F_%s_axi_error' % t)
                    v.add('apbw %03x %08x' % (RAW, AXI))
                if resp & 3:
                    v.add('tag F_%s_no_digest_word_returned' % t)
                    v.add('rwin 1'); v.add('rclr'); v.add('axir 1 %d' % n); v.add('expr 2'); v.add('expz %d' % n)
                    v.chk(RAW, AXI | UDF, AXI, 'F_%s_axi_error_of_the_new_burst' % t)
                    v.chk(0x064, 0xFFFF0000, left << 16, 'F_%s_no_word_left_the_fifo' % t)
                else:
                    v.add('rclr')
                    v.collect(code, 1, dg, 'F_%s_digest_of_the_other_context' % t)
                recover(v, t, code, m)
    v.add('end')
    v.save(os.path.join(OUT, name))


if __name__ == '__main__':
    os.makedirs(OUT, exist_ok=True)
    dup_file(64, V.ALL_ALGS, 'fault_dup_dw64.vec')
    par_file(64, V.ALL_ALGS, (0, 1, 0), 'fault_par_dw64.vec')
    redo_file(64, V.ALL_ALGS, (0, 0, 1), 'fault_redo_dw64.vec')
    par_file(64, V.ALL_ALGS, (1, 1, 1), 'fault_all_dw64.vec')
    path_file(64, (0, 1, 0), 'fsafe_par_dw64.vec')
    path_file(64, (1, 0, 0), 'fsafe_dup_dw64.vec')
    on_file(64, (1, 1, 0), 'fsafe_on_dw64.vec')
    asil_file(64, 0, 'asil_rec07_dw64.vec')
    for _dw in (32, 64):
        for _l in (1, 2):
            asil_file(_dw, _l, 'asil_%s_dw%d.vec' % ('_bd'[_l], _dw))
    skew_file(64, (1, 3, 9), (0, 3, 4), (1, 0, 0), 'fault_skew_dw64.vec')
    skew_file(64, (1, 3, 9), (11, 15), (1, 0, 0), 'fault_skewd_dw64.vec')
    gate_file(64, (1, 3, 9), (1, 0, 0), 'fault_gate_dw64.vec')
    open(os.path.join(OUT, 'fsafe_noflt.vec'), 'w', newline='\n').write('tag F_no_false_fault_in_the_whole_suite\nchkflt 0\n')
    print('fault vectors written')
