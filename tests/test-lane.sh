#!/usr/bin/env bash
# Offline tests for scripts/lane.sh: every gcloud call is printed (LANE_DRY_RUN=1), nothing is created.
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LANE="${SCRIPT_DIR}/../scripts/lane.sh"
export LANE_DRY_RUN=1 PROJECT_ID=test-project LANE_SSH_USER=testuser LANE_CONFIG=/nonexistent/lane.env

TMP="$(mktemp -d "${TMPDIR:-/tmp}/lane-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
git init -q "$TMP/app"
git -C "$TMP/app" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
git -C "$TMP/app" branch -M main
export APP_REPO="$TMP/app"

fail() { echo "FAIL: $*" >&2; exit 1; }
pass() { echo "PASS: $1"; }

out="$("$LANE" up alpha main 2>&1)"
grep -q 'instances create ios-lane-alpha' <<<"$out" || fail "up did not create ios-lane-alpha"
grep -q -- '--provisioning-model=SPOT' <<<"$out" || fail "up is not Spot"
grep -q -- '--source-machine-image=ios-lab-toolchain-latest' <<<"$out" || fail "up ignores the machine image"
grep -q 'lane-remote.sh.*alpha.*prep' <<<"$out" || fail "up does not run prep"
pass "up creates a Spot VM from the machine image and preps it"

out="$(DRY_VM_STATUS=TERMINATED "$LANE" up alpha main 2>&1)"
grep -q 'instances start ios-lane-alpha' <<<"$out" || fail "up did not start a stopped VM"
grep -q 'instances create' <<<"$out" && fail "up recreated an existing VM"
pass "up starts an existing stopped VM"

out="$("$LANE" up beta main 2>&1 | grep 'instances create')"
grep -q 'ios-lane-beta' <<<"$out" || fail "second lane not independent"
grep -q 'ios-lane-alpha' <<<"$out" && fail "lanes share a VM"
pass "two lanes get two VMs"

"$LANE" down alpha 2>&1 | grep -q 'delete ios-lane-alpha.*--delete-disks=all' || fail "down does not delete the VM and its disks by default"
"$LANE" down alpha --keep 2>&1 | grep -q 'instances stop ios-lane-alpha' || fail "down --keep does not stop"
"$LANE" down alpha --keep 2>&1 | grep -q 'instances delete' && fail "down --keep deleted the VM"
pass "down deletes by default, down --keep only stops"

if "$LANE" up 'Bad_Lane' main >/dev/null 2>&1; then fail "invalid lane name accepted"; fi
if "$LANE" up alpha no-such-branch >/dev/null 2>&1; then fail "missing branch accepted"; fi
out="$("$LANE" image 2>&1)"
grep -q 'machine-images create ios-lab-toolchain-' <<<"$out" || fail "image does not create a machine image"
grep -q 'delete machine images ios-lab-toolchain-\* except' <<<"$out" || fail "image does not prune older images"
if "$LANE" down alpha --bogus >/dev/null 2>&1; then fail "bogus down option accepted"; fi
pass "invalid lane, missing branch and bad option are refused"

if LANE_VM_PREFIX=prod- "$LANE" down alpha >/dev/null 2>&1; then fail "down accepted a VM name outside ios-*"; fi
if LANE_VM_PREFIX=prod- "$LANE" up alpha main >/dev/null 2>&1; then fail "up accepted a VM name outside ios-*"; fi
LANE_VM_PREFIX=ios-team- "$LANE" down alpha 2>&1 | grep -q 'delete ios-team-alpha' || fail "ios-* prefix override refused"
pass "VM names outside ios-* are refused by up and down"

if env -u LANE_SSH_USER "$LANE" down alpha >/dev/null 2>&1; then fail "missing LANE_SSH_USER accepted"; fi
pass "LANE_SSH_USER has no default"

shard_dir="$(mktemp -d)"
printf '%s\n' '@MainActor @Suite("one line") struct OneLineSuite {}' '@MainActor @Suite("two", .serialized)' 'struct TwoLineSuite {}' 'final class XcSuite: XCTestCase {}' 'struct NotASuite {}' > "$shard_dir/A.swift"
shard_out="$(python3 "$(dirname "$0")/../scripts/lane-shards.py" "$shard_dir" T 1)"
for want in OneLineSuite TwoLineSuite XcSuite; do
    grep -q "T/${want}" <<<"$shard_out" || fail "lane-shards.py missed ${want}"
done
if grep -q "NotASuite" <<<"$shard_out"; then fail "lane-shards.py selected a type that is not a suite"; fi
rm -rf "$shard_dir"
pass "lane-shards.py finds suites declared with attributes on one or two lines"

echo "ALL LANE TESTS PASSED"
