default:
    @just --list

# Scratch directory for benchmark CSVs and throwaway worktrees
bench_dir := "/tmp/rosemary-bench"

# JVM flags used for every profile-able benchmark run:
#  * the first two silence JDK 25 warnings from JMH internals (Unsafe, async-profiler)
#  * DebugNonSafepoints preserves frame (and line) info for inlined code, without which
#    profiler samples get charged to the caller instead of the inlined method
# JMH passes the launcher's JVM args on to its forked benchmark JVMs, so this covers both.
jmh_java_opts := "--enable-native-access=ALL-UNNAMED --sun-misc-unsafe-memory-access=allow -XX:+UnlockDiagnosticVMOptions -XX:+DebugNonSafepoints"

# Print JVM and object shapes with JOL (edit scripts/shape.sc to inspect more objects)
shape:
  ./gradlew -q publishToMavenLocal
  scala-cli run scripts/shape.worksheet.sc --server=false --ttl 0s \
    --java-opt -Djdk.attach.allowAttachSelf=true \
    --java-opt -XX:+EnableDynamicAgentLoading

bencher:
  mkdir -p {{quote(bench_dir)}}
  bencher run \
    --adapter java_jmh \
    --project rosemary-chess-b7bd4eb-47ri4zy3q0zn3 \
    --file {{quote(bench_dir)}}/result.json "java {{jmh_java_opts}} -jar build/libs/rosemary-chess-jmh.jar -rf json -rff {{quote(bench_dir)}}/result.json"

# Usage: just summarize [profile] [sql] (defaults to the last `just jmh` profile)
summarize profile="/tmp/rosemary-profile.pb.gz" sql="scripts/hottestMethods.sql":
  #!/usr/bin/env bash
  set -euo pipefail

  echo "==> Hottest methods ({{profile}})"
  trace_processor --quiet --no-progress query --format csv \
    {{quote(profile)}} -f {{quote(sql)}} \
    | bat --plain --language csv

jmh:
  #!/usr/bin/env bash
  set -euo pipefail

  jfr_dir=/tmp/jfr
  profile=/tmp/rosemary-profile.pb.gz

  # Avoid aggregating profiles left over from earlier runs.
  find "$jfr_dir" -mindepth 1 -delete 2>/dev/null || true

  # Sample every 1ms (1,000,000 ns) instead of async-profiler's 10ms default for finer
  # resolution. JMH parses this as a bare nanosecond count, so no unit suffix.
  # Lower further (e.g. 500000 for 500us) for short benchmarks, at the cost of more overhead.
  java {{jmh_java_opts}} -jar build/libs/rosemary-chess-jmh.jar \
    -rf csv -rff /tmp/rosemary-results.csv \
    -prof gc \
    -prof "async:output=jfr;dir=$jfr_dir;event=cpu;interval=1000000"

  # Aggregate every benchmark/fork profile into one pprof trace.
  # `-prof gc` above reports gc.alloc.rate.norm (bytes allocated per op) next to the
  # timings; this profile answers where that CPU time goes.
  jfrconv -o pprof "$jfr_dir"/*/jfr-cpu.jfr "$profile"

  # Report on the profile; re-run without benchmarking via `just summarize [profile]`.
  just summarize "$profile"

# Allocation profile: where the bytes go (uses scripts/hottestAllocations.sql)
jmh-alloc:
  #!/usr/bin/env bash
  set -euo pipefail

  jfr_dir=/tmp/jfr-alloc
  profile=/tmp/rosemary-alloc-profile.pb.gz

  find "$jfr_dir" -mindepth 1 -delete 2>/dev/null || true

  # event=alloc samples TLAB refills, i.e. roughly one sample per allocation site per
  # TLAB (~512k bytes here), so a short measurement is already plenty of samples.
  java {{jmh_java_opts}} -jar build/libs/rosemary-chess-jmh.jar \
    -rf csv -rff /tmp/rosemary-alloc-results.csv \
    -prof gc \
    -prof "async:output=jfr;dir=$jfr_dir;event=alloc"

  # --alloc selects the allocation events; --total weights each sample by the full TLAB
  # size instead of just the object that triggered the refill, so the profile values are
  # total bytes allocated at that site rather than an allocation-size-biased sample count.
  jfrconv -o pprof --alloc --total "$jfr_dir"/*/jfr-alloc.jfr "$profile"

  just summarize "$profile" scripts/hottestAllocations.sql

# Ad-hoc JMH run for scripts/QuickBench.scala; args after the file go to JMH
jmh-quick *args:
  ./gradlew --quiet publishToMavenLocal
  scala-cli --power run scripts/QuickBench.scala --jmh -- {{args}}

# Run the perft benchmark for a git ref in an isolated worktree, writing $bench_dir/<name>.csv
bench ref name:
    #!/usr/bin/env bash
    set -euo pipefail

    ref={{quote(ref)}}
    name={{quote(name)}}
    bench_dir={{quote(bench_dir)}}

    csv="$bench_dir/$name.csv"
    slug=$(printf '%s' "$ref" | sed 's#[/: ]#-#g; s#[^A-Za-z0-9._-]##g')
    worktree="$bench_dir/worktrees/$slug-$$"

    mkdir -p "$bench_dir/worktrees"
    trap 'git worktree remove --force "$worktree" >/dev/null 2>&1 || true' EXIT

    echo "==> Benchmarking $ref in $worktree"
    git worktree add --detach "$worktree" "$ref"
    (cd "$worktree" && ./gradlew --quiet jmhJar)
    java {{jmh_java_opts}} -jar -Xmx4G -Xms2G "$worktree/build/libs/rosemary-chess-jmh.jar" \
        .Perft -rf csv -rff "$csv"
    echo "==> Wrote $csv"

# Usage: just compare <base-ref> <head-ref> [output-name]
compare base head output="comparison": (bench base "base") (bench head "head")
    uv run scripts/comparePerft.py \
        --output {{quote(output + ".png")}} \
        --label {{quote("base=" + base)}} \
        --label {{quote("head=" + head)}} \
        {{quote(bench_dir + "/base.csv")}} \
        {{quote(bench_dir + "/head.csv")}}

# Remove benchmark CSVs and any leftover worktrees
bench-clean:
    rm -rf {{quote(bench_dir)}}
