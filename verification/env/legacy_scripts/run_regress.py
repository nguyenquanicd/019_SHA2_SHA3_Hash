"""Regression runner of the SHA2/SHA3 testbench.
Usage: python run_regress.py [suite ...]     (no argument: every default suite)
Suites are listed in SUITES. For each suite the testbench is built once for its configuration and the
vector files are run by one simulator invocation (the suite script uses the `include` command), so
the assertion table of the log is the table of the whole suite (R-025). Logs go to logs/, coverage
data to coverage/data/, a summary table to reports/regress_summary.md.
"""
import json
import os
import re
import shutil
import sys
import time

import simlib as S
import vec_lib as V

VER = S.VER
VEC = VER + '/vec'
LOGS = VER + '/logs'
COVD = VER + '/coverage/data'
REP = VER + '/reports'
ALL = V.ALL_ALGS
SHA2 = [0, 1, 2, 3, 4, 5]

CL_DEFAULT = 0x0F7          # classes 0-2, 4-7 (+3): everything except class 8 (open findings) ; DMA class 5 included only where DMA = 1
CL_NO_DMA = 0x0DF           # without class 5 (DMA)
CL_DMA = 0x0FF & ~0x100


def vf(*names):
    return [VEC + '/' + n for n in names]


def suite_cfg(dw, algs, ctxn=4, **kw):
    p = dict(DW=dw, CTXN=ctxn, ALG="12'h%03x" % V.algmask(algs))
    p.update({k: str(v) for k, v in kw.items()})
    return p


SUITES = {
    # name: (build params, files, classes, extra plusargs, synthesis branch)
    'main64': (suite_cfg(64, ALL), vf('nist_all_dw64.vec', 'edge_all_dw64.vec', 'bp_on.vec', 'rand_all_dw64.vec', 'bp_off.vec',
                                      'multi_all_dw64.vec', 'dir_apb_dw64.vec', 'dir_err_dw64.vec', 'dir_irq_dw64.vec',
                                      'dir_abort_dw64.vec', 'dir_tail_dw64.vec', 'dir_bp_dw64.vec'), CL_NO_DMA, [], False),
    'main32': (suite_cfg(32, ALL), vf('nist_all_dw32.vec', 'edge_all_dw32.vec', 'bp_on.vec', 'rand_all_dw32.vec', 'bp_off.vec',
                                      'multi_all_dw32.vec', 'dir_apb_dw32.vec', 'dir_err_dw32.vec', 'dir_irq_dw32.vec',
                                      'dir_abort_dw32.vec', 'dir_tail_dw32.vec', 'dir_bp_dw32.vec'), CL_NO_DMA, [], False),
    'main128': (suite_cfg(128, [0, 1, 2, 3, 4, 5, 8]),
                vf('nist_w128_dw128.vec', 'edge_w128_dw128.vec', 'bp_on.vec', 'rand_w128_dw128.vec', 'bp_off.vec',
                   'multi_w128_dw128.vec', 'dir_apb_dw128.vec', 'dir_err_dw128.vec', 'dir_irq_dw128.vec',
                   'dir_abort_dw128.vec', 'dir_tail_dw128.vec', 'dir_bp_dw128.vec'), CL_NO_DMA, [], False),
}


# ---- additional suites -----------------------------------------------------------------------------------------
MAIN64_FILES = vf('nist_all_dw64.vec', 'edge_all_dw64.vec', 'bp_on.vec', 'rand_all_dw64.vec', 'bp_off.vec', 'multi_all_dw64.vec',
                  'dir_apb_dw64.vec', 'dir_err_dw64.vec', 'dir_irq_dw64.vec', 'dir_abort_dw64.vec', 'dir_tail_dw64.vec', 'dir_bp_dw64.vec')
CL_ALL_NO_OPEN = 0x0FF
SUITES['dma64'] = (suite_cfg(64, ALL, DMA=1), vf('edge_all_dw64.vec', 'dir_apb_dw64.vec', 'dir_err_dw64.vec', 'dir_irq_dw64.vec',
                                                'dir_abort_dw64.vec', 'bp_on.vec', 'dir_bp_dw64.vec', 'bp_off.vec', 'dir_dma_dw64.vec'),
                   CL_ALL_NO_OPEN, [], False)
SUITES['strict4ph_dma64'] = (suite_cfg(64, ALL, DMA=1), vf('open_dma_dw64.vec'), 0x1FF, [], False)
SUITES['fault_dup64'] = (suite_cfg(64, ALL, FDUP=1, ALARM=1), vf('fault_dup_dw64.vec'), 0x280, [], False)
SUITES['fault_par64'] = (suite_cfg(64, ALL, FPAR=1, ALARM=1), vf('fault_par_dw64.vec'), 0x280, [], False)
SUITES['fault_redo64'] = (suite_cfg(64, ALL, FREDO=1, ALARM=1), vf('fault_redo_dw64.vec'), 0x280, [], False)
SUITES['fault_all64'] = (suite_cfg(64, ALL, FDUP=1, FPAR=1, FREDO=1, ALARM=1), vf('fault_all_dw64.vec'), 0x280, [], False)
SUITES['dma32'] = (suite_cfg(32, ALL, DMA=1), vf('dir_dma_dw32.vec'), 0x20, [], False)
SUITES['dma128'] = (suite_cfg(128, [0, 1, 2, 3, 4, 5, 8], DMA=1), vf('dir_dma_dw128.vec'), 0x20, [], False)
# CDC / clock ratios (TEST-013): APB half period in ns, core half period 5 ns
ASYNC_RATIOS = {'r1_1': '5.0', 'r1_3': '15.0', 'r7_2': '17.5', 'r2_7': '1.43'}
ASYNC_FILES = vf('edge_all_dw64.vec', 'bp_on.vec', 'rand_all_dw64.vec', 'bp_off.vec', 'multi_all_dw64.vec', 'dir_apb_dw64.vec',
                 'dir_err_dw64.vec', 'dir_irq_dw64.vec', 'dir_abort_dw64.vec', 'dir_bp_dw64.vec')
for _r, _h in ASYNC_RATIOS.items():
    SUITES['async_%s_synth' % _r] = (suite_cfg(64, ALL, ASYNC=1, APBH=_h), ASYNC_FILES, CL_NO_DMA, [], True)
    for _s in (1, 2, 3):
        SUITES['async_%s_seed%d' % (_r, _s)] = (suite_cfg(64, ALL, ASYNC=1, APBH=_h), ASYNC_FILES, CL_NO_DMA, ['+AFIFO_MSYNC_SEED=%d' % _s], False)
# performance (TEST-018)
for _u in (1, 2, 4):
    SUITES['perf_u%d' % _u] = (suite_cfg(64, [1, 3, 9, 11], 1, U256=_u, U512=_u, UKEC=_u), vf('perf_dw64.vec'), 0x00, [], False)
for _n in (1, 2, 16):
    SUITES['dirctx%d' % _n] = (suite_cfg(64, ALL, _n), vf('edge_all_dw64.vec', 'bp_on.vec', 'rand_all_dw64.vec', 'bp_off.vec', *(['dir_%s_c%d_dw64.vec' % (k, _n) for k in ('apb', 'err', 'irq', 'abort')] + ['dir_tail_dw64.vec', 'dir_bp_c%d_dw64.vec' % _n])), CL_NO_DMA, [], False)
for _n in (1, 2, 8, 16):
    SUITES['ctx%d' % _n] = (suite_cfg(64, ALL, _n), vf('edge_all_dw64.vec', 'bp_on.vec') + (vf('multi_c%d_dw64.vec' % _n) if _n > 1 else []), 0x00, [], False)
SUITES['limit64'] = (suite_cfg(64, ALL, 2), vf('dir_limit_dw64.vec'), 0x00, [], False)
SUITES['perf_mask'] = (suite_cfg(64, [9, 11], 1, MASK=1), vf('perf_mask_dw64.vec'), 0x00, [], False)
SUITES['perf_redo'] = (suite_cfg(64, [1, 3, 9, 11], 1, FREDO=1), vf('perf_redo_dw64.vec'), 0x00, [], False)
SUITES['boot'] = (suite_cfg(64, [0, 1, 2, 3], 1, U256=2, U512=2, DMA=1), vf('boot_sha256_dw64.vec', 'boot_sha384_dw64.vec'), 0x00, [], False)
# masked Keccak core (TEST-021, stage 2b): class 10 = masking assertions, class 7 = reset
CL_MASK = 0x480
SUITES['mask_reg64'] = (suite_cfg(64, ALL, 2, MASK=1), vf('mask_reg_dw64.vec', 'mask_err_dw64.vec'), CL_MASK, [], False)
SUITES['mask_reg32'] = (suite_cfg(32, ALL, 2, MASK=1), vf('mask_reg_dw32.vec', 'mask_err_dw32.vec'), CL_MASK, [], False)
SUITES['mask_ent64'] = (suite_cfg(64, ALL, 2, MASK=1, SEEDSRC=0), vf('mask_ent_dw64.vec'), 0x080, [], False)
SUITES['mask_stat64'] = (suite_cfg(64, ALL, 2, MASK=1), vf('mask_stat_dw64.vec'), 0x080, [], False)
SUITES['mask_statctl64'] = (suite_cfg(64, ALL, 2, MASK=1), vf('mask_statctl_dw64.vec'), 0x080, [], False)
SUITES['mask_fault64'] = (suite_cfg(64, ALL, 2, MASK=1, FDUP=1, FPAR=1, FREDO=1, ALARM=1), vf('mask_fault_dw64.vec'), 0x280, [], False)
# the whole functional set on a PARA_MASK = 1 build (messages without masking use the same core with zero random bits)
SUITES['main64_mask'] = (suite_cfg(64, ALL, MASK=1), MAIN64_FILES, CL_NO_DMA & ~0x0, [], False)

# the path before the core, the digest words on the bus, detection that is always on, self-test of the checkers (gen_fault.py)
_ON = dict(FDUP=1, FPAR=1, ALARM=1, FON=1)
SUITES['fsafe_par64'] = (suite_cfg(64, ALL, FPAR=1, ALARM=1), vf('fsafe_par_dw64.vec'), 0x280, [], False)
SUITES['fsafe_dup64'] = (suite_cfg(64, ALL, FDUP=1, ALARM=1), vf('fsafe_dup_dw64.vec'), 0x280, [], False)
SUITES['fsafe_on64'] = (suite_cfg(64, ALL, FREDO=1, **_ON), vf('fsafe_on_dw64.vec'), 0x280, [], False)
# no false fault: the functional suites on builds with the detection always on end with zero fault events
SUITES['fsafe_main64'] = (suite_cfg(64, ALL, **_ON), MAIN64_FILES + vf('fsafe_noflt.vec'), CL_NO_DMA, [], False)
SUITES['fsafe_dma64'] = (suite_cfg(64, ALL, DMA=1, **_ON), SUITES['dma64'][1] + vf('fsafe_noflt.vec'), CL_ALL_NO_OPEN, [], False)
SUITES['fsafe_dma32'] = (suite_cfg(32, ALL, DMA=1, **_ON), SUITES['dma32'][1] + vf('fsafe_noflt.vec'), 0x20, [], False)
SUITES['fsafe_ctx16'] = (suite_cfg(64, ALL, 16, **_ON), SUITES['dirctx16'][1] + vf('fsafe_noflt.vec'), CL_NO_DMA, [], False)
SUITES['fsafe_mask64'] = (suite_cfg(64, ALL, 2, MASK=1, **_ON), SUITES['mask_reg64'][1] + vf('fsafe_noflt.vec'), CL_MASK, [], False)
SUITES['fsafe_async64'] = (suite_cfg(64, ALL, ASYNC=1, APBH='17.5', **_ON), ASYNC_FILES + vf('fsafe_noflt.vec'), CL_NO_DMA, [], False)

# safety levels (DEC-049 to DEC-054): faults of each level, then the functional suites on level 1 and 2 without a false fault
SUITES['asil_rec07'] = (suite_cfg(64, ALL, FDUP=1, ALARM=1), vf('asil_rec07_dw64.vec'), 0x280, [], False)
for _l, _n in ((1, 'b'), (2, 'd')):
    SUITES['asil_%s64' % _n] = (suite_cfg(64, ALL, ASIL=_l, FREDO=1), vf('asil_%s_dw64.vec' % _n), 0x280, [], False)
    SUITES['asil_%s32' % _n] = (suite_cfg(32, ALL, ASIL=_l, FREDO=1), vf('asil_%s_dw32.vec' % _n), 0x280, [], False)
    SUITES['asil_%s_on64' % _n] = (suite_cfg(64, ALL, ASIL=_l, FREDO=1), vf('fsafe_on_dw64.vec', 'fsafe_dup_dw64.vec'), 0x280, [], False)
    for _s, _f in (('main64', 'main64'), ('main32', 'main32'), ('main128', 'main128'), ('dma64', 'dma64'), ('dma32', 'dma32'),
                   ('ctx16', 'dirctx16'), ('mask64', 'mask_reg64'), ('async64', 'async_r7_2_seed1')):
        _c = dict(SUITES[_f][0], ASIL=str(_l))
        SUITES['asil_%s_%s' % (_n, _s)] = (_c, SUITES[_f][1] + vf('fsafe_noflt.vec'), SUITES[_f][2], SUITES[_f][3], False)

# bug tests of review/vlsit_impl_2026-12-23.md (gen_review.py), each test after its own reset; +FOCUSED: only failures count
_RA = [1, 3, 9]
_RVF = ['+FOCUSED']
SUITES['review_dma64'] = (suite_cfg(64, _RA, 16, DMA=1, FDUP=1, ALARM=1), vf('review_dma64_dw64.vec'), 0x2FF, _RVF, False)
SUITES['review_dma32'] = (suite_cfg(32, _RA + [12], 2, U256=8, DMA=1), vf('review_dma32_dw32.vec'), 0x2FF, _RVF, False)
SUITES['review_redo64'] = (suite_cfg(64, _RA, 2, FDUP=1, FREDO=1), vf('review_redo64_dw64.vec'), 0x2FF, _RVF, False)
SUITES['review_min64'] = (suite_cfg(64, [1], 2, ZERO=0), vf('review_min64_dw64.vec'), 0x2FF, _RVF, False)
SUITES['review_mask64'] = (suite_cfg(64, [1, 7], 2, MASK=1), vf('review_mask64_dw64.vec'), 0x2FF, _RVF, False)
# run-time zeroing is off in this test, so the zeroing assertions (class 6) are off
SUITES['review_nozero64'] = (suite_cfg(64, _RA, 16, DMA=1, FDUP=1, ALARM=1), vf('review_nozero64_dw64.vec'), 0x2BF, _RVF, False)

# interaction tests (gen_interact.py): commands and context changes with an open DMA burst or a running masked block
_IA = [1, 3, 9, 12]
SUITES['inter_dma64'] = (suite_cfg(64, _IA, 4, DMA=1), vf('inter_dir_dw64.vec', 'inter_rnd_dw64_s1.vec', 'inter_rnd_dw64_s2.vec'), 0x20, [], False)
SUITES['inter_dma32'] = (suite_cfg(32, _IA, 2, DMA=1), vf('inter_dir_dw32.vec', 'inter_rnd_dw32_s3.vec'), 0x20, [], False)
SUITES['inter_dma16c'] = (suite_cfg(64, _IA, 16, DMA=1), vf('inter_rnd_dw64_s4.vec'), 0x20, [], False)
SUITES['inter_seed64'] = (suite_cfg(64, [9], 2, MASK=1), vf('inter_seed_dw64.vec'), 0x400, ['+FOCUSED'], False)
SUITES['inter_seed32'] = (suite_cfg(32, [9], 2, MASK=1), vf('inter_seed_dw32.vec'), 0x400, ['+FOCUSED'], False)
SUITES['asil_d_inter_dma'] = (suite_cfg(64, _IA, 4, DMA=1, ASIL=2), SUITES['inter_dma64'][1] + vf('fsafe_noflt.vec'), 0x20, [], False)
SUITES['asil_d_inter_seed'] = (suite_cfg(64, [9], 2, MASK=1, ASIL=2, FREDO=1), vf('inter_seed_dw64.vec', 'fsafe_noflt.vec'), 0x400, ['+FOCUSED'], False)

# interaction tests of the other blocks (gen_blocks.py): the bins are measured by sha_inter_cov.sv
_BLK = lambda dw: vf('blk_dir_dw%d.vec' % dw, 'blk_evt_dw%d.vec' % dw, 'blk_rnd_dw%d_s1.vec' % dw, 'blk_rnd_dw%d_s2.vec' % dw)
_CSR = vf('blk_csr_s1.vec', 'blk_csr_s2.vec', 'blk_csr_s3.vec')
SUITES['inter_blk64'] = (suite_cfg(64, _IA, 4), _BLK(64) + _CSR, 0x2FF & ~0x220, ['+FOCUSED'], False)
SUITES['inter_blkm32'] = (suite_cfg(32, _IA, 3, MASK=1), _BLK(32), 0x4DF, ['+FOCUSED'], False)
SUITES['inter_csr_async'] = (suite_cfg(64, [1, 9], 2, ASYNC=1, APBH='17.5'), _CSR, 0x0DF, ['+FOCUSED'], False)

# formal findings of 2026-12: done of the core and its duplicate in different cycles, byte strobes and tail limit, late acknowledge
SUITES['fault_skew64'] = (suite_cfg(64, [1, 3, 9], 2, FDUP=1, ALARM=1), vf('fault_skew_dw64.vec'), 0x280, ['+FOCUSED'], False)
SUITES['fault_skew_redo64'] = (suite_cfg(64, [1, 3, 9], 2, FDUP=1, FREDO=1, ALARM=1, ZERO=0), vf('fault_skew_dw64.vec'), 0x280, ['+FOCUSED'], False)
SUITES['fault_skew_mask64'] = (suite_cfg(64, [1, 3, 9], 2, FDUP=1, MASK=1, ALARM=1), vf('fault_skew_dw64.vec'), 0x280, ['+FOCUSED'], False)
SUITES['asil_d_skew64'] = (suite_cfg(64, [1, 3, 9], 2, ASIL=2, FREDO=1), vf('fault_skewd_dw64.vec'), 0x280, ['+FOCUSED'], False)
# gate and lock with a digest that waits in the output FIFO: a read of an empty FIFO would be rejected without them
SUITES['fault_gate64'] = (suite_cfg(64, [1, 3, 9], 2, FDUP=1, ALARM=1), vf('fault_gate_dw64.vec'), 0x280, ['+FOCUSED'], False)
SUITES['formal_if64'] = (suite_cfg(64, [1], 2, DMA=1), vf('blk_strb.vec', 'blk_lateack.vec'), 0x2DF, ['+FOCUSED'], False)

# rules confirmed by the designer on 2026-12-30 (gen_rules.py): per-beat strobe, open burst and abort, waiting context, burst limit
SUITES['axi_rules64'] = (suite_cfg(64, [1, 9], 2, DMA=1, MASK=1), vf('rules_dw64.vec'), 0x2FF, ['+FOCUSED'], False)
SUITES['axi_rules32'] = (suite_cfg(32, [1, 9], 2, DMA=1, MASK=1), vf('rules_dw32.vec'), 0x2FF, ['+FOCUSED'], False)
SUITES['axi_rules_in16'] = (suite_cfg(64, [1], 2, DMA=1, IND=16, OUTD=32), vf('rules_in16_dw64.vec'), 0x2FF, ['+FOCUSED'], False)
SUITES['asil_d_axi_out64'] = (suite_cfg(64, [1, 3], 2, ASIL=2), vf('rules_out_dw64.vec'), 0x280, ['+FOCUSED'], False)
SUITES['asil_d_axi_out32'] = (suite_cfg(32, [1, 3], 2, ASIL=2), vf('rules_out_dw32.vec'), 0x280, ['+FOCUSED'], False)
for _l, _n in ((1, 'b'), (2, 'd')):
    SUITES['asil_%s_ent64' % _n] = (dict(SUITES['mask_ent64'][0], ASIL=str(_l)), SUITES['mask_ent64'][1] + vf('fsafe_noflt.vec'), 0x080, [], False)


def write_suite(name, files):
    path = VEC + '/suite_%s.vec' % name
    with open(path, 'w', newline='\n') as f:
        for x in files:
            f.write('include %s\n' % os.path.basename(x))
        f.write('end\n')
    return path


def parse_asserts(out):
    res = {}
    for m in re.finditer(r'ASSERT (\d+)\s+hits=(\d+)\s+fails=(\d+)\s+(.*?)(?:\s+NEVER-EXERCISED)?$', out, re.M):
        res[int(m.group(1))] = (int(m.group(2)), int(m.group(3)), m.group(4).strip())
    return res


def run_suite(name, keep=False):
    params, files, cls, plus, synth = SUITES[name]
    os.makedirs(LOGS, exist_ok=True)
    os.makedirs(COVD, exist_ok=True)
    sfile = write_suite(name, files)
    t = time.time()
    exe = S.build('s_' + name, params, synth=synth, coverage=True, trace=False)
    if not exe:
        return dict(name=name, ok=False, note='compile failed')
    tb = time.time() - t
    t = time.time()
    rc, out = S.run(exe, name, sfile, ['+CLASSES=%x' % cls, '+VECDIR=' + VEC.replace(chr(92), '/')] + plus, logname=LOGS + '/%s.log' % name,
                    cov_out=COVD + '/%s.dat' % name, timeout=3000)
    r = S.summarize(out)
    if name.startswith('async_'):
        os.makedirs(LOGS + '/cdc', exist_ok=True)
        shutil.copy(LOGS + '/%s.log' % name, LOGS + '/cdc/%s.log' % name)
    r.update(name=name, rc=rc, build_s=round(tb), run_s=round(time.time() - t))
    if not keep:
        shutil.rmtree(os.path.join(S.WORK, 's_' + name), ignore_errors=True)
    return r


if __name__ == '__main__':
    os.makedirs(VEC, exist_ok=True)
    open(VEC + '/bp_on.vec', 'w').write('bp 1\n')
    open(VEC + '/bp_off.vec', 'w').write('bp 0\n')
    names = sys.argv[1:] or [n for n in SUITES if n != 'strict4ph_dma64']
    if names == ['all_async']:
        names = [n for n in SUITES if n.startswith('async_')]
    rows = []
    for n in names:
        r = run_suite(n, keep=bool(os.environ.get('KEEP')))
        print(n, r)
        rows.append(r)
    sys.exit(0 if all(r['ok'] for r in rows) else 1)
