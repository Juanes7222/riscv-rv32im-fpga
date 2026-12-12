# ADR 061. Synchronous exceptions and CSR result dependencies

Status accepted on 17 November 2026 for the corrected revision.

## Evidence

The previous campaign passed 37 programs of `rv32ui` and eight of `rv32um`
per architecture. The `rv32mi` wrappers recognized seven expected failures
in single-cycle and eight in pipeline. That recognition allowed
the suite to finish without unexpected failures, but it did not demonstrate
correctness of those behaviors.

The cases reproduced problems with illegal encodings, `EBREAK`,
alignment, and a data dependency on a CSR result in the
pipeline architecture. The last case required waiting for the value
that the CSR instruction delivers to the register file in WB. It was not enough
to describe it as a dependency between two CSR registers.

## Decision

A shared unit identifies unsupported encodings and the
implemented synchronous exceptions. It distinguishes the causes of misaligned
instruction address, illegal instruction, breakpoint,
call from machine mode, and misaligned load or store accesses.
The cause, instruction address, and associated value are retained until
`mcause`, `mepc`, and `mtval` are updated.

The environment implements machine mode exclusively. `mstatus.MPP` retains
that mode, consistent with the levels declared in `misa`. `MRET` restores
the enable bits provided by that environment. No user or supervisor support
is declared.

The instruction that causes the exception does not write the register file,
memory, or CSRs as an ordinary operation and does not increment the
retired-instruction counter. The cycle counter does include the
elapsed time. The pipeline confirms the exception in WB, discards
subsequent instructions, and prevents a younger write in MEM from
modifying memory or the VGA shadow in the same cycle. Redirection
takes priority over a younger division, which is cancelled.

CSR results are considered available in WB. Consumers are held
while the producing instruction remains in EX or MEM.
The `tohost` monitor applies the same validity as the effective memory
write in order to ignore a write discarded by redirection.

## Verification and limits

The 15 `rv32mi` programs must actually pass on each architecture.
Conditions that accepted their failures as an expected result
were removed. Nine directed tests per architecture check the cause,
`mepc`, `mtval`, the absence of undue effects, and conflicts of an
earlier exception with a later division or `tohost` write.
The full regression suites are also run.

Passing those programs does not demonstrate exhaustive compliance with the
privileged architecture. A complete check of permissions or the existence of
all CSRs is not implemented, nor are the architectural
counters expanded here. Tests for unavailable modes may
omit their sequences in accordance with `misa` and `mstatus`.

## Experimental consequences

The reports and readings from the previous revision are retained as historical
evidence. They do not validate the corrected RTL. The five
builds per architecture, the program counts, and the
physical observations must be regenerated before replacing the performance
comparison. Five physical implementation seeds and five repeated runs
on the board represent distinct sources of variation.
