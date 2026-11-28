#!/bin/bash
# Build and test all configurations for Linux

PRESETS=(
  "linux-clang-debug"
  "linux-clang-release"
  "linux-gcc-debug"
  "linux-gcc-release"
)

RESULTS=()
ctest_log=""
trap 'if [[ -n "$ctest_log" ]]; then rm -f -- "$ctest_log"; fi' EXIT
any_failed=0

for preset in "${PRESETS[@]}"; do
  start_time=$(date +%s%N)
  build_start_time=$start_time
  build_time="n/a"
  test_time="n/a"
  test_executable_size="n/a"
  tests=0
  assertions=0
  status="passed"

  echo "========================================"
  echo "=== Building $preset ==="
  echo "========================================"
  
  # Build everything (all test executables, examples, etc.)
  if ! cmake --build "build/$preset" -j "$(nproc)"; then
    build_elapsed_ns=$(($(date +%s%N) - build_start_time))
    build_time=$(printf '%d.%03d s' "$((build_elapsed_ns / 1000000000))" "$(((build_elapsed_ns % 1000000000) / 1000000))")
    status="build failed"
    any_failed=1
  else
    build_elapsed_ns=$(($(date +%s%N) - build_start_time))
    build_time=$(printf '%d.%03d s' "$((build_elapsed_ns / 1000000000))" "$(((build_elapsed_ns % 1000000000) / 1000000))")
    test_executable_size=$(find "build/$preset/tests" -type f -executable -printf '%s\n' |
      awk '{ total += $1; count++ } END { if (count == 0) exit 1; printf "%.2f MiB", total / 1048576 }') || test_executable_size=""
    if [[ -z "$test_executable_size" ]]; then
      if [[ "$status" == "passed" ]]; then
        status="test executables unavailable"
      fi
      any_failed=1
      echo "Could not determine test executable sizes for $preset." >&2
    fi
    echo ""
    echo "========================================"
    echo "=== Running all tests for $preset ==="
    echo "========================================"
  
    # Keep verbose Catch2 summaries for assertion counts without flooding the console.
    ctest_log=$(mktemp)
    if ctest --test-dir "build/$preset" --output-on-failure --verbose >"$ctest_log" 2>&1; then
      grep -E 'tests passed|tests failed out of|Total Test time' "$ctest_log" || true
    else
      status="tests failed"
      any_failed=1
      cat "$ctest_log"
    fi

    test_time=$(grep -Eo 'Total Test time( \(real\))? =[[:space:]]*[0-9]+(\.[0-9]+)? sec' "$ctest_log" |
      sed -E 's/.* = //' |
      tail -n 1)
    if [[ -z "$test_time" ]]; then
      test_time="n/a"
      if [[ "$status" == "passed" ]]; then
        status="test time unavailable"
      fi
      any_failed=1
      echo "Could not read CTest total test time for $preset." >&2
    fi

    tests=$(grep -Ec '^[[:space:]]*[0-9]+/[0-9]+ Test #[0-9]+:' "$ctest_log" || true)
    assertions=$(grep -Eo 'All tests passed \([0-9]+ assertions? in|assertions: [0-9]+' "$ctest_log" |
      grep -Eo '[0-9]+' |
      awk '{ total += $1 } END { print total + 0 }')
    rm -f -- "$ctest_log"
    ctest_log=""
  fi

  elapsed_ns=$(($(date +%s%N) - start_time))
  total_time=$(printf '%d.%03d s' "$((elapsed_ns / 1000000000))" "$(((elapsed_ns % 1000000000) / 1000000))")
  RESULTS+=("$preset|$tests|$assertions|$test_executable_size|$build_time|$test_time|$total_time|$status")
  if [[ "$status" == "passed" ]]; then
    echo "✓ $preset $status"
  else
    echo "✗ $preset $status"
  fi
  echo ""
done

echo "========================================"
echo "Test results by preset"
echo "========================================"
printf '%-24s %10s %14s %16s %12s %12s %14s  %s\n' "Preset" "Tests" "Assertions" "Test exe size" "Build time" "Test time" "Total elapsed" "Status"
for result in "${RESULTS[@]}"; do
  IFS='|' read -r preset tests assertions test_executable_size build_time test_time total_time status <<< "$result"
  printf '%-24s %10s %14s %16s %12s %12s %14s  %s\n' "$preset" "$tests" "$assertions" "$test_executable_size" "$build_time" "$test_time" "$total_time" "$status"
done

if (( any_failed )); then
  echo "One or more presets failed."
  exit 1
fi

echo "All builds and tests passed!"
