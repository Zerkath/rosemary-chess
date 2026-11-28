-- Allocation sites ranked by bytes allocated, from an async-profiler allocation
-- profile (`just jmh-alloc`, i.e. -prof async:event=alloc -> jfrconv --alloc --total).
--
-- Two things differ from a CPU profile:
--   * the sample value is *bytes*, not CPU samples, so `pct` is a share of bytes;
--   * the leaf frame is the allocated *class* (byte[], BoardState, ...), so the code
--     doing the allocating is the deepest rosemary/* ancestor below it.
--
-- `caller` is the next rosemary/* frame up: the code responsible for invoking the
-- allocating method (e.g. the move loop that triggers a board copy). Samples with no
-- application frame (JVM/GC internals, JDK machinery outside the engine) are skipped.
--
-- Run with:
--   trace_processor query /tmp/rosemary-alloc-profile.pb.gz -f scripts/hottestAllocations.sql
WITH totals AS (SELECT sum(value) AS total FROM __intrinsic_aggregate_sample),
attributed AS (
    SELECT
        s.value,
        (SELECT f.name
         FROM __intrinsic_stack_profile_callsite c
         JOIN __intrinsic_stack_profile_frame f ON f.id = c.frame_id
         WHERE c.id = s.callsite_id) AS allocated_class,
        (SELECT f.name
         FROM experimental_ancestor_stack_profile_callsite(s.callsite_id) a
         JOIN __intrinsic_stack_profile_frame f ON f.id = a.frame_id
         WHERE f.name LIKE 'rosemary/%'
         ORDER BY a.depth DESC
         LIMIT 1) AS method,
        (SELECT f.name
         FROM experimental_ancestor_stack_profile_callsite(s.callsite_id) a
         JOIN __intrinsic_stack_profile_frame f ON f.id = a.frame_id
         WHERE f.name LIKE 'rosemary/%'
         ORDER BY a.depth DESC
         LIMIT 1 OFFSET 1) AS caller
    FROM __intrinsic_aggregate_sample s
)
SELECT
    allocated_class,
    method,
    caller,
    CAST(sum(value) AS INTEGER) AS bytes,
    round(100.0 * sum(value) / (SELECT total FROM totals), 2) AS pct
FROM attributed
WHERE method IS NOT NULL
GROUP BY allocated_class, method, caller
ORDER BY bytes DESC
LIMIT 40;
