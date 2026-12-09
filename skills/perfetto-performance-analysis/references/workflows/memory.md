# Memory and GC

## Purpose

Explain memory growth, pressure, GC impact, heap retention candidates, LMK, DMA-BUF, RSS, and native allocation.

## Inputs

Require a trace, target process, time range, and the requested memory symptom.

## Availability gate

Resolve the target UPID, including which process lifetime the question covers.
For a system trace, check the embedded recording config when available and look
for matching counters, GC slices, LMK events or DMA-BUF records. An enabled
source can still fail to produce usable samples. On older traces without a
config, record which tracks have samples on the target and leave unobserved
sources unknown.

RSS and swap counters can locate a change in time. To explain which objects
remain live, look for a managed heap graph at a known snapshot time. To
attribute native allocations to call stacks, check for heapprofd samples.
Compare before/after snapshots by selecting a process and time on each side.
A growing class is a retention candidate until a retaining path and the
expected object lifetime support the claim.

## Evidence sequence

Build trends with [memory analysis](../generated/skills/memory_analysis.md),
separating Java, native, graphics, file, swap, and system pressure. Inspect pause
and churn with [GC analysis](../generated/skills/gc_analysis.md); branch to
[LMK attribution](../generated/skills/lmk_analysis.md), DMA-BUF, heap graph,
native allocation, or RSS evidence only when its source is available.

## Interpretation boundaries

Do not call growth a leak without retention evidence. Separate unreleased retention, allocation churn, cache growth, pressure, and missing sources.

## Deep dives

Use heap graph, native allocation, process RSS/swap, bitmap, DMA-BUF, and LMK branches only when their data sources exist.

## Report requirements

Report component trends, GC/pressure overlap, retention or churn evidence, confidence, and unavailable memory sources.
