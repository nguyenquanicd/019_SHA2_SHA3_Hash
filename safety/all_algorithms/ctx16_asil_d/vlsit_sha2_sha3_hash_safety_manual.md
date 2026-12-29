# VLSIT_SHA2_SHA3_HASH Safety Manual

For the integrator of this element. The analysis behind it is in the safety specification and the FMEDA workbook.

| Item | Value |
|---|---|
| Version / date | 0.4 / 2026-12-29 |
| Capability | ASIL D |
| Development | Safety Element out of Context (SEooC) |
| Configuration | CFG-2 As built, PARA_ASIL_TARGET = 2 |
| Result | PASS (estimate, not for sign-off) |
| PMHF of the weakest goal | 0.5639 FIT |
| Share of the item target used as budget | 10.00 % |
| Operating hours | 10000 |
| Multiple-point fault detection interval | NOT STATED |

## 1. Safety goals and safe states

| Goal | Text | ASIL | Status | Safe state | FTTI (ms) |
|---|---|---|---|---|---|
| SG-01 | The IP shall not return a wrong digest without an indication. | D | assumed | digest read blocked (SLVERR, data 0), IP locked, o_alarm = 1 | 10 |
| SG-02 | The IP shall not lose or delay a result without an indication. | D | assumed | fault reported, lock until soft reset | 10 |

## 2. What the integrator must do

The capability above is valid only when every row is confirmed for the target system.

| ID | Topic | Assumption of Use | How to confirm it | Status |
|---|---|---|---|---|
| AOU-01 | Goals | Goals SG-01 and SG-02, FTTI 10 ms and the 10 % share approved by the user on 2026-12-26 as assumptions; the integrator confirms them against the item HARA. | NOT STATED | confirmed |
| AOU-02 | Timeout | Software stops waiting for a digest after at most 5 ms (90 % coverage assumed). | NOT STATED | open |
| AOU-03 | Clock, reset | The SoC monitors clock and reset of the IP within 0.1 ms with at least 90 % coverage and tests the monitors at power-up. | NOT STATED | open |
| AOU-04 | Read-back | Software reads back the configuration after the write and before the digest is used. | NOT STATED | open |
| AOU-05 | Self-test | Software runs the self-test of all sha_ftst bits at every power-up. | NOT STATED | open |
| AOU-06 | Build | PARA_ASIL_TARGET is 2; synthesis does not merge the duplicates. | NOT STATED | open |
| AOU-07 | Bus | The bus outside the IP protects WDATA and RDATA on the way to and from the IP. | NOT STATED | open |
| AOU-08 | Use of the digest | Software uses a digest only after it has read sha_irq_raw.flt = 0 after the last beat (decision D-1 of the user, 2026-12-26). | NOT STATED | confirmed |
| AOU-09 | Layout of the stored bits | Layout rule for the storage of both FIFOs and of the context memory (flip-flops): two flip-flops of the same code word (32 data bits with their 7 check bits) are not placed as direct neighbours, side by side in one row or facing each other in the next row. The integrator checks it on the placed netlist. An SRAM macro (PARA_CTX_MEM = 1) is not covered by this analysis. Approved by the user on 2026-12-29 together with 99.9 % coverage of SM-19 for upsets of stored bits. | NOT STATED | open |

These mechanisms are outside the element, but the result counts them. Without them the element has the result FAIL.

| ID | Mechanism to provide | Coverage needed | Detection and reaction (ms) | Assumption of Use |
|---|---|---|---|---|
| SM-11 | Result timeout | 90.00 % | 6 | AOU-02 |
| SM-12 | Clock monitor | 90.00 % | 1.1 | AOU-03 |
| SM-13 | Reset monitor | 90.00 % | 1.1 | AOU-03 |
| SM-14 | Register read-back | 90.00 % | 6 | AOU-04 |

## 3. Alarms and reaction

Collector: u_fault, u_fault_b. Output: o_alarm, sha_irq_raw.flt, SLVERR. Reaction: register the fault, lock, block the digest, set the alarm. SM-11 to SM-14 are collected by software or the system fault manager, not by this block

| ID | Mechanism | Alarm | Detection (ms) | Reaction (ms) | Corrected error visible through |
|---|---|---|---|---|---|
| SM-01 | Duplicate hash cores | lock, gate, o_alarm | 0.001 | 0.001 | - |
| SM-02 | Duplicate sequencer | lock, gate, o_alarm | 0.001 | 0.001 | - |
| SM-03 | Core register parity | lock, gate, o_alarm | 0.001 | 0.001 | - |
| SM-04 | Sequencer parity | lock, gate, o_alarm | 0.001 | 0.001 | - |
| SM-08 | Fault reaction | o_alarm, sha_irq_raw.flt, SLVERR | 0.001 | 0.001 | - |
| SM-09 | Second fault logic | lock, gate, o_alarm | 0.001 | 0.001 | - |
| SM-10 | Self-test of the checkers | missing event found by software | 0 | 0 | - |
| SM-11 | Result timeout | software error | 5 | 1 | - |
| SM-12 | Clock monitor | system fault manager | 0.1 | 1 | - |
| SM-13 | Reset monitor | system fault manager | 0.1 | 1 | - |
| SM-14 | Register read-back | software error | 5 | 1 | - |
| SM-15 | Duplicate digest selection | lock, gate, o_alarm | 0.001 | 0.001 | - |
| SM-16 | FIFO control check | lock, gate, o_alarm | 0.001 | 0.001 | - |
| SM-17 | Duplicate AXI subordinate | lock, gate, o_alarm | 0.001 | 0.001 | - |
| SM-19 | Error detecting code | lock, gate, o_alarm | 0.001 | 0.001 | - |

## 4. Tests that software runs

| ID | Mechanism | Runs | Longest interval (h) | Error injection | Expected reaction | Return to normal | Guard |
|---|---|---|---|---|---|---|---|
| SM-01 | Duplicate hash cores | - | - | sha_ftst.sel bit 0 (first), 1 (second fault logic) | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset | control of the self-test: register sha_ftst, reset value 0; a set bit raises the fault event itself, so an unintended injection is always reported |
| SM-02 | Duplicate sequencer | - | - | sha_ftst.sel bit 2 (first), 3 (second fault logic) | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset | control of the self-test: register sha_ftst, reset value 0; a set bit raises the fault event itself, so an unintended injection is always reported |
| SM-03 | Core register parity | - | - | sha_ftst.sel bit 5 | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset | control of the self-test: register sha_ftst, reset value 0; a set bit raises the fault event itself, so an unintended injection is always reported |
| SM-04 | Sequencer parity | - | - | sha_ftst.sel bit 9, 10, 11 | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset | control of the self-test: register sha_ftst, reset value 0; a set bit raises the fault event itself, so an unintended injection is always reported |
| SM-08 | Fault reaction | - | - | - | - | - | - |
| SM-09 | Second fault logic | - | - | sha_ftst.sel bit 1, 3 | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset | control of the self-test: register sha_ftst, reset value 0; a set bit raises the fault event itself, so an unintended injection is always reported |
| SM-10 | Self-test of the checkers | - | - | - | - | - | - |
| SM-15 | Duplicate digest selection | - | - | sha_ftst.sel bit 12 (first), 13 (second fault logic) | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset | control of the self-test: register sha_ftst, reset value 0; a set bit raises the fault event itself, so an unintended injection is always reported |
| SM-16 | FIFO control check | - | - | sha_ftst.sel bit 16 (input), 17 (output) | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset | control of the self-test: register sha_ftst, reset value 0; a set bit raises the fault event itself, so an unintended injection is always reported |
| SM-17 | Duplicate AXI subordinate | - | - | sha_ftst.sel bit 14 (first), 15 (second fault logic) | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset | control of the self-test: register sha_ftst, reset value 0; a set bit raises the fault event itself, so an unintended injection is always reported |
| SM-19 | Error detecting code | - | - | sha_ftst.sel bit 6 (context memory), 7 (input FIFO), 8 (output FIFO) | sha_irq_raw.flt, sha_sts.locked, o_alarm, digest read returns SLVERR | write 0 to sha_ftst, then soft reset | control of the self-test: register sha_ftst, reset value 0; a set bit raises the fault event itself, so an unintended injection is always reported |

For each row with an error injection: bring the element into the state that the guard requires, clear the status, activate the control, wait for the expected reaction, return to normal and check that no alarm is left. Treat a missing reaction as a failure of the mechanism.

## 5. Configurations

| Config | Mechanisms | Result | Area | PMHF (FIT) | Note |
|---|---|---|---|---|---|
| CFG-0 | none | FAIL | 0.00 % | 275.9990 | reference point |
| CFG-1 | SM-01, SM-02, SM-03, SM-04, SM-08, SM-09, SM-10, SM-05, SM-06, SM-07, SM-11, SM-12, SM-13, SM-14 | FAIL | 13.09 % | 30.9826 | reference: the safety build before this change, recompute used |
| CFG-2 (this manual) | SM-01, SM-02, SM-03, SM-04, SM-08, SM-09, SM-10, SM-19, SM-15, SM-16, SM-17, SM-11, SM-12, SM-13, SM-14 | PASS | 16.10 % | 0.5639 | recompute not used |
| CFG-3 | SM-01, SM-02, SM-03, SM-04, SM-08, SM-09, SM-10, SM-19, SM-15, SM-16, SM-17, SM-07, SM-11, SM-12, SM-13, SM-14 | PASS | 16.10 % | 0.5639 | also PARA_FAULT_REDO = 1 and sha_sec.fredo = 1 |
| CFG-4 | SM-01, SM-02, SM-03, SM-04, SM-08, SM-09, SM-10, SM-19, SM-15, SM-16, SM-17, SM-11, SM-12, SM-13, SM-14, SM-18, SM-20 | PASS | 16.17 % | 0.5594 | register copy and watchdog, not in the RTL |

## 6. Failure modes at the boundary

NOT STATED.

## 7. Failure rate assumptions

| Item | Value and source |
|---|---|
| Method | published values: reliability handbook model for permanent faults, beam measurements for soft errors |
| Technology | 45 nm bulk CMOS assumed (free library); the flip-flop measurement is 65 nm |
| Mission profile | motor control profile of ISO 26262-11, Figure 16; rate for each operating hour |
| Junction temperature (C) | 58.27, 86.27 and 111.27 (ambient temperature of the profile plus 26.27) |
| Confidence level | not stated by the sources; expected values |
| Soft error conditions | ground level, 1.2 V class core supply, standard package materials; no derating for altitude or voltage |
| Package | not included; belongs to the integrator |
| Scaling to the target conditions | no scaling from 65 nm to 45 nm; FIT/Mbit is counted with 2^20 bits |
| Transients of combinational logic | In the processor of Ebrahimi et al. (DATE 2014, 45 nm) combinational logic gave well below 1 % of all soft errors; no published rate for each gate was found |
| logic_permanent_per_mgate = 3.313 FIT | ISO 26262-11:2018, 4.6.2.1.1 and Table 2 (former IEC TR 62380): 3.4e-6 FIT for each transistor, 4 transistors for each gate, 10 years after 1998, 1.7 FIT for the process; motor control profile, operating hours only (factor 2.91). The process term is charged to this IP in full (upper bound). (literature) |
| memory_permanent_per_mbit = 14.76 FIT | Same model; the storage is built from flip-flops of 4.25 gates (literature) |
| flop_transient_per_mflop = 1966 FIT | R. Yamamoto et al., IEEE Trans. Nucl. Sci., Dec. 2011: 1031 FIT/Mbit, 65 nm bulk D flip-flop, neutron beam, scaled to ground level; doubled for alpha particles after M. Ebrahimi et al., DATE 2014, 45 nm: neutron and alpha rates of similar magnitude (literature) |
| memory_transient_per_mbit = 2062 FIT | R. Yamamoto et al., IEEE Trans. Nucl. Sci., Dec. 2011: 1031 FIT/Mbit, 65 nm bulk D flip-flop, neutron beam, scaled to ground level; doubled for alpha particles after M. Ebrahimi et al., DATE 2014, 45 nm: neutron and alpha rates of similar magnitude. The storage is built from flip-flops. (literature) |
| Rate from the die model | 3.3129 FIT for logic_permanent_per_mgate |

The integrator scales the rates when the mission profile, the package or the technology differs.

## 8. Responsibilities

NOT STATED.

Not part of this configuration: SM-05 Context memory parity, SM-06 FIFO word parity, SM-07 Recompute of each block, SM-18 Register copy, SM-20 Result watchdog.
