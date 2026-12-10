#!/usr/bin/env bash
# Local unit tests for Darling root/prefix symlink helpers in scripts/setup-sweetpad-x86sim.sh.
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
TARGET_SCRIPT="${REPO_ROOT}/scripts/setup-sweetpad-x86sim.sh"

# Sourcing must define helper functions without running package installation.
# shellcheck source=../scripts/setup-sweetpad-x86sim.sh
# shellcheck disable=SC1091
source "$TARGET_SCRIPT"

TEST_SANDBOX="$(mktemp -d "${TMPDIR:-/tmp}/gcp-ios-dev-darling-test.XXXXXX")"
cleanup() {
    rm -rf "$TEST_SANDBOX"
}
trap cleanup EXIT

PASS_COUNT=0

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

pass() {
    PASS_COUNT=$((PASS_COUNT + 1))
    echo "PASS: $1"
}

assert_real_dir() {
    local path="$1"
    [[ -d "$path" && ! -L "$path" ]] || fail "expected real directory at ${path}"
}

assert_symlink_target() {
    local path="$1"
    local expected="$2"
    [[ -L "$path" ]] || fail "expected symlink at ${path}"
    local actual
    actual="$(readlink "$path")"
    [[ "$actual" == "$expected" ]] || fail "symlink ${path} points to '${actual}', expected '${expected}'"
}

assert_absent() {
    local path="$1"
    [[ ! -e "$path" && ! -L "$path" ]] || fail "expected path to be absent: ${path}"
}

assert_file_equals() {
    local path="$1"
    local expected="$2"
    [[ -f "$path" ]] || fail "expected file at ${path}"
    local actual
    actual="$(cat "$path")"
    [[ "$actual" == "$expected" ]] || fail "file ${path} had '${actual}', expected '${expected}'"
}

setup_mock_host() {
    local root="$1"
    local host="${root}/host"
    local sysroot="${root}/SystemRoot"
    local user_home="${host}/home/tester"

    mkdir -p \
        "${user_home}/repos/demo/Tests/Fixtures" \
        "${user_home}/work/app" \
        "${user_home}/gcp-ios-dev" \
        "${user_home}/My Workspace" \
        "${user_home}/.cache/x86sim" \
        "${user_home}/.local/share/x86sim" \
        "${user_home}/.config/sweetpad" \
        "${host}/srv/builds" \
        "${host}/mnt/data" \
        "${host}/opt/tools" \
        "${host}/workspaces/ios" \
        "$sysroot"

    printf '{"ok":true}\n' > "${user_home}/repos/demo/Tests/Fixtures/sample.json"
    printf 'not a directory\n' > "${user_home}/plain-file.txt"

    ln -s "${user_home}/.cache/x86sim" "${user_home}/cache-symlink"
    ln -s "${user_home}" "${user_home}/home-loop"
    ln -s "${host}/home" "${user_home}/home-parent-loop"
    ln -s "/" "${user_home}/root-loop"

    ln -s "${host}/home" "${sysroot}/home"
    ln -s "${host}/srv" "${sysroot}/srv"
    ln -s "${host}/mnt" "${sysroot}/mnt"
    ln -s "${host}/opt" "${sysroot}/opt"
    ln -s "${host}/workspaces" "${sysroot}/workspaces"
}

seed_mock_darling_prefix() {
    local prefix="$1"
    mkdir -p "${prefix}/etc" "${prefix}/private/tmp" "${prefix}/var"
    printf '127.0.0.1 localhost\n' > "${prefix}/etc/hosts"
    ln -s "private/tmp" "${prefix}/tmp"
}

reset_darling_env() {
    unset XDG_CACHE_HOME X86SIM_SCRATCH DARLING_HOME_SUBDIRS DARLING_HOST_ROOT DARLING_SYSTEM_ROOT
}

test_prefix_discovery_and_workspace_symlinks() {
    local case_dir="${TEST_SANDBOX}/case1"
    setup_mock_host "$case_dir"

    local host="${case_dir}/host"
    local sysroot="${case_dir}/SystemRoot"
    local user_home="${host}/home/tester"
    local cache_dir="${user_home}/.cache/x86sim"

    seed_mock_darling_prefix "${cache_dir}/a64prefix-qa"
    seed_mock_darling_prefix "${cache_dir}/a64testprefix-qa"
    mkdir -p "${cache_dir}/a64prefix-qa.workdir/work"
    printf 'overlay-workdir\n' > "${cache_dir}/a64prefix-qa.workdir/work/marker"
    mkdir -p "${cache_dir}/a64testprefix-qa.workdir/work"
    printf 'not a dir\n' > "${cache_dir}/a64prefix-file"
    printf 'not a dir\n' > "${cache_dir}/a64testprefix-file"

    reset_darling_env
    export HOME="$user_home"
    export DARLING_HOST_ROOT="$host"
    export DARLING_SYSTEM_ROOT="$sysroot"

    ensure_x86sim_prefix_symlinks "$cache_dir"

    local prefix
    for prefix in "${cache_dir}/a64prefix-qa" "${cache_dir}/a64testprefix-qa"; do
        assert_real_dir "${prefix}/home"
        assert_real_dir "${prefix}/home/tester"
        assert_symlink_target "${prefix}/home/tester/repos" "${sysroot}/home/tester/repos"
        assert_symlink_target "${prefix}/home/tester/work" "${sysroot}/home/tester/work"
        assert_symlink_target "${prefix}/home/tester/gcp-ios-dev" "${sysroot}/home/tester/gcp-ios-dev"
        assert_symlink_target "${prefix}/home/tester/My Workspace" "${sysroot}/home/tester/My Workspace"
        assert_file_equals "${prefix}/home/tester/repos/demo/Tests/Fixtures/sample.json" '{"ok":true}'

        assert_absent "${prefix}/home/tester/.cache"
        assert_absent "${prefix}/home/tester/.local"
        assert_absent "${prefix}/home/tester/.config"
        assert_absent "${prefix}/home/tester/plain-file.txt"
        assert_absent "${prefix}/home/tester/cache-symlink"
        assert_absent "${prefix}/home/tester/home-loop"
        assert_absent "${prefix}/home/tester/home-parent-loop"
        assert_absent "${prefix}/home/tester/root-loop"

        assert_symlink_target "${prefix}/srv" "${sysroot}/srv"
        assert_symlink_target "${prefix}/mnt" "${sysroot}/mnt"
        assert_symlink_target "${prefix}/opt" "${sysroot}/opt"
        assert_symlink_target "${prefix}/workspaces" "${sysroot}/workspaces"
        assert_symlink_target "${prefix}/tmp" "private/tmp"
        assert_real_dir "${prefix}/etc"
    done

    # *.workdir directories and non-directory files must be strictly untouched.
    assert_absent "${cache_dir}/a64prefix-qa.workdir/home"
    assert_absent "${cache_dir}/a64prefix-qa.workdir/srv"
    assert_file_equals "${cache_dir}/a64prefix-qa.workdir/work/marker" "overlay-workdir"
    assert_absent "${cache_dir}/a64testprefix-qa.workdir/home"
    assert_absent "${cache_dir}/a64testprefix-qa.workdir/srv"
    [[ -f "${cache_dir}/a64prefix-file" && ! -d "${cache_dir}/a64prefix-file" ]] || fail "a64prefix-file changed"
    [[ -f "${cache_dir}/a64testprefix-file" && ! -d "${cache_dir}/a64testprefix-file" ]] || fail "a64testprefix-file changed"

    # Idempotency check: second and third passes keep exact same layout without nested links.
    ensure_x86sim_prefix_symlinks "$cache_dir"
    ensure_x86sim_prefix_symlinks "$cache_dir"
    assert_real_dir "${cache_dir}/a64prefix-qa/home"
    assert_real_dir "${cache_dir}/a64prefix-qa/home/tester"
    assert_symlink_target "${cache_dir}/a64prefix-qa/home/tester/repos" "${sysroot}/home/tester/repos"
    assert_absent "${cache_dir}/a64prefix-qa/home/tester/repos/repos"

    pass "prefix discovery (a64prefix*/a64testprefix*), .workdir skip, loop guards, and idempotency"
}

test_upgrade_from_stale_home_symlinks() {
    local case_dir="${TEST_SANDBOX}/case2"
    setup_mock_host "$case_dir"

    local host="${case_dir}/host"
    local sysroot="${case_dir}/SystemRoot"
    local user_home="${host}/home/tester"
    local cache_dir="${user_home}/.cache/x86sim"

    # Case 2a: stale <prefix>/home -> /Volumes/SystemRoot/home (default SystemRoot target from older setup script)
    local legacy_default="${cache_dir}/a64prefix-legacy-default"
    seed_mock_darling_prefix "$legacy_default"
    ln -s "/Volumes/SystemRoot/home" "${legacy_default}/home"

    # Case 2b: stale <prefix>/home -> <mock SystemRoot>/home
    local legacy_mock="${cache_dir}/a64testprefix-legacy-mock"
    seed_mock_darling_prefix "$legacy_mock"
    ln -s "${sysroot}/home" "${legacy_mock}/home"

    # Case 2c: stale <prefix>/home/tester -> <mock SystemRoot>/home/tester and stale .cache symlink
    local legacy_user="${cache_dir}/a64prefix-legacy-user"
    seed_mock_darling_prefix "$legacy_user"
    mkdir -p "${legacy_user}/home"
    ln -s "${sysroot}/home/tester" "${legacy_user}/home/tester"

    local legacy_cache="${cache_dir}/a64prefix-legacy-cache"
    seed_mock_darling_prefix "$legacy_cache"
    mkdir -p "${legacy_cache}/home/tester"
    ln -s "${sysroot}/home/tester/.cache" "${legacy_cache}/home/tester/.cache"

    reset_darling_env
    export HOME="$user_home"
    export DARLING_HOST_ROOT="$host"
    export DARLING_SYSTEM_ROOT="$sysroot"

    ensure_x86sim_prefix_symlinks "$cache_dir"

    local prefix
    for prefix in "$legacy_default" "$legacy_mock" "$legacy_user" "$legacy_cache"; do
        assert_real_dir "${prefix}/home"
        assert_real_dir "${prefix}/home/tester"
        assert_symlink_target "${prefix}/home/tester/repos" "${sysroot}/home/tester/repos"
        assert_absent "${prefix}/home/tester/.cache"
        assert_file_equals "${prefix}/home/tester/repos/demo/Tests/Fixtures/sample.json" '{"ok":true}'
    done

    # Host home contents must remain intact after removing stale prefix symlinks.
    assert_file_equals "${user_home}/repos/demo/Tests/Fixtures/sample.json" '{"ok":true}'

    pass "upgrade from stale /home, /home/<user>, and .cache symlinks"
}

test_configurable_subdirs_and_non_empty_preservation() {
    local case_dir="${TEST_SANDBOX}/case3"
    setup_mock_host "$case_dir"

    local host="${case_dir}/host"
    local sysroot="${case_dir}/SystemRoot"
    local user_home="${host}/home/tester"
    local prefix="${user_home}/.cache/x86sim/a64prefix-custom"
    seed_mock_darling_prefix "$prefix"

    # Pre-existing non-empty directories must be preserved with warnings.
    mkdir -p "${prefix}/opt" "${prefix}/home/tester/repos"
    printf 'keep-opt\n' > "${prefix}/opt/keep.txt"
    printf 'keep-repos\n' > "${prefix}/home/tester/repos/keep.txt"

    reset_darling_env
    export HOME="$user_home"
    export DARLING_HOST_ROOT="$host"
    export DARLING_SYSTEM_ROOT="$sysroot"
    export DARLING_HOME_SUBDIRS="repos work .cache ../escape"

    local stderr_log="${case_dir}/warn.log"
    ensure_darling_root_symlinks "$prefix" 0 2>"$stderr_log"

    assert_real_dir "${prefix}/opt"
    assert_file_equals "${prefix}/opt/keep.txt" "keep-opt"
    assert_real_dir "${prefix}/home/tester/repos"
    assert_file_equals "${prefix}/home/tester/repos/keep.txt" "keep-repos"
    assert_symlink_target "${prefix}/home/tester/work" "${sysroot}/home/tester/work"
    assert_absent "${prefix}/home/tester/gcp-ios-dev"
    assert_absent "${prefix}/home/tester/.cache"
    grep -q "Warning: ${prefix}/opt is a non-empty directory" "$stderr_log" || fail "missing warning for non-empty opt"
    grep -q "Warning: ${prefix}/home/tester/repos is a non-empty directory" "$stderr_log" || fail "missing warning for non-empty repos"

    # Colon-separated list with spaces in directory names.
    local prefix_colon="${user_home}/.cache/x86sim/a64prefix-colon"
    seed_mock_darling_prefix "$prefix_colon"
    export DARLING_HOME_SUBDIRS="My Workspace:repos"
    ensure_darling_root_symlinks "$prefix_colon" 0
    assert_symlink_target "${prefix_colon}/home/tester/My Workspace" "${sysroot}/home/tester/My Workspace"
    assert_symlink_target "${prefix_colon}/home/tester/repos" "${sysroot}/home/tester/repos"
    assert_absent "${prefix_colon}/home/tester/work"

    # Empty DARLING_HOME_SUBDIRS disables subdir linking while keeping /home/<user> real.
    local prefix_empty="${user_home}/.cache/x86sim/a64prefix-empty"
    seed_mock_darling_prefix "$prefix_empty"
    export DARLING_HOME_SUBDIRS=""
    ensure_darling_root_symlinks "$prefix_empty" 0
    assert_real_dir "${prefix_empty}/home"
    assert_real_dir "${prefix_empty}/home/tester"
    assert_absent "${prefix_empty}/home/tester/repos"
    assert_absent "${prefix_empty}/home/tester/work"

    pass "DARLING_HOME_SUBDIRS configuration and non-empty directory preservation"
}

test_default_system_root_and_non_hidden_scratch_guard() {
    local case_dir="${TEST_SANDBOX}/case4"
    setup_mock_host "$case_dir"

    local host="${case_dir}/host"
    local user_home="${host}/home/tester"
    local scratch_dir="${user_home}/scratch/x86sim"
    local prefix="${scratch_dir}/a64prefix-nonhidden"
    seed_mock_darling_prefix "$prefix"

    reset_darling_env
    export HOME="$user_home"
    export DARLING_HOST_ROOT="$host"
    export X86SIM_SCRATCH="$scratch_dir"

    ensure_default_x86sim_prefix_symlinks

    assert_real_dir "${prefix}/home"
    assert_real_dir "${prefix}/home/tester"
    assert_symlink_target "${prefix}/home/tester/repos" "/Volumes/SystemRoot/home/tester/repos"
    assert_symlink_target "${prefix}/srv" "/Volumes/SystemRoot/srv"
    assert_absent "${prefix}/home/tester/scratch"

    pass "default /Volumes/SystemRoot targets and non-hidden X86SIM_SCRATCH recursion guard"
}

test_unrelated_home_symlink_left_intact() {
    local case_dir="${TEST_SANDBOX}/case5"
    setup_mock_host "$case_dir"

    local host="${case_dir}/host"
    local sysroot="${case_dir}/SystemRoot"
    local user_home="${host}/home/tester"
    local prefix="${user_home}/.cache/x86sim/a64prefix-custom-link"
    seed_mock_darling_prefix "$prefix"
    ln -s "/custom/external/home" "${prefix}/home"

    reset_darling_env
    export HOME="$user_home"
    export DARLING_HOST_ROOT="$host"
    export DARLING_SYSTEM_ROOT="$sysroot"

    local stderr_log="${case_dir}/custom-link.log"
    ensure_darling_root_symlinks "${prefix}/" 0 2>"$stderr_log"
    assert_symlink_target "${prefix}/home" "/custom/external/home"
    assert_symlink_target "${prefix}/srv" "${sysroot}/srv"
    grep -q "Warning: ${prefix}/home is a symlink to /custom/external/home" "$stderr_log" || fail "missing warning for custom /home symlink"

    pass "unrelated custom /home symlink preservation and trailing-slash handling"
}

test_sudo_path_non_home_user_and_empty_cache() {
    local case_dir="${TEST_SANDBOX}/case6"
    setup_mock_host "$case_dir"

    local host="${case_dir}/host"
    local sysroot="${case_dir}/SystemRoot"
    local user_home="${host}/home/tester"
    local darling_lower="${case_dir}/opt/x86sim/darling/libexec/darling"
    seed_mock_darling_prefix "$darling_lower"
    ln -s "/Volumes/SystemRoot/home" "${darling_lower}/home"
    mkdir -p "${darling_lower}/srv"

    # Mock sudo on PATH that logs invocations and runs the wrapped command directly.
    local mock_bin="${case_dir}/bin"
    local sudo_log="${case_dir}/sudo.log"
    mkdir -p "$mock_bin"
    cat <<EOF > "${mock_bin}/sudo"
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "${sudo_log}"
exec "\$@"
EOF
    chmod +x "${mock_bin}/sudo"

    local orig_path="$PATH"
    export PATH="${mock_bin}:${PATH}"
    reset_darling_env
    export HOME="$user_home"
    export DARLING_HOST_ROOT="$host"
    export DARLING_SYSTEM_ROOT="$sysroot"

    ensure_darling_root_symlinks "$darling_lower" 1

    assert_real_dir "${darling_lower}/home"
    assert_real_dir "${darling_lower}/home/tester"
    assert_symlink_target "${darling_lower}/home/tester/repos" "${sysroot}/home/tester/repos"
    assert_symlink_target "${darling_lower}/srv" "${sysroot}/srv"
    grep -q "rm -f ${darling_lower}/home" "$sudo_log" || fail "expected sudo rm -f on stale /home link"
    grep -q "mkdir -p ${darling_lower}/home" "$sudo_log" || fail "expected sudo mkdir -p on /home"
    grep -q "rmdir ${darling_lower}/srv" "$sudo_log" || fail "expected sudo rmdir on empty srv dir"

    # Non-/home $HOME (e.g. /root) must still replace a stale /home symlink without creating /home/root.
    local prefix_root_home="${case_dir}/prefix-root-home"
    seed_mock_darling_prefix "$prefix_root_home"
    ln -s "/Volumes/SystemRoot/home" "${prefix_root_home}/home"
    mkdir -p "${host}/root"
    export HOME="${host}/root"
    ensure_darling_root_symlinks "$prefix_root_home" 0
    assert_real_dir "${prefix_root_home}/home"
    assert_absent "${prefix_root_home}/home/root"
    assert_symlink_target "${prefix_root_home}/srv" "${sysroot}/srv"

    # Empty cache dir (no a64prefix* or a64testprefix* matches) must succeed without creating stray dirs.
    local empty_cache="${case_dir}/empty-cache"
    mkdir -p "$empty_cache"
    export HOME="$user_home"
    ensure_x86sim_prefix_symlinks "$empty_cache"
    [[ -z "$(ls -A "$empty_cache")" ]] || fail "empty cache dir should remain empty"

    export PATH="$orig_path"
    pass "use_sudo=1 path, non-/home \$HOME safety, and empty cache handling"
}

test_prefix_discovery_and_workspace_symlinks
test_upgrade_from_stale_home_symlinks
test_configurable_subdirs_and_non_empty_preservation
test_default_system_root_and_non_hidden_scratch_guard
test_unrelated_home_symlink_left_intact
test_sudo_path_non_home_user_and_empty_cache

echo "All ${PASS_COUNT} Darling root/prefix symlink test suites passed."
