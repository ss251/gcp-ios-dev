#!/usr/bin/env bash
# Optional Apple-ID-free Metal shader compiler bridge for SweetPad on Linux:
# Downloads Apple's public MetalToolchain asset (e.g. 27B47) from Apple's CDN,
# compiles a tiny shim dylib against SweetPad's exported MacOSX.sdk, and adapts
# SweetPad's Metal toolchain JSON (~/.cache/sweetpad/metal/installation.json, mode 0600)
# to invoke Apple's metal / air-lld through x86Sim's Darling runtime.
set -Eeuo pipefail

X86="${X86SIM_BIN:-$HOME/.local/bin/x86sim.AppImage}"
if { ! command -v ipsw >/dev/null 2>&1 || ! command -v 7z >/dev/null 2>&1; } && [[ "${METAL_BRIDGE_IN_X86SIM_SHELL:-0}" != "1" ]] && [[ -x "$X86" ]]; then
    export METAL_BRIDGE_IN_X86SIM_SHELL=1
    exec "$X86" shell -c "exec bash $(printf '%q' "$0")"
fi

METAL_TOOLCHAIN_BUILD="${METAL_TOOLCHAIN_BUILD:-27B47}"
X86SIM_VERSION="${X86SIM_VERSION:-0.8.1}"
DEFAULT_SWIFT_BIN="$(find "$HOME/swift" -maxdepth 3 -path '*/swift-*-RELEASE/usr/bin' -type d 2>/dev/null | head -n 1 || true)"
SWIFT_BIN="${SWIFT_BIN:-${DEFAULT_SWIFT_BIN:-$HOME/swift/swift-6.4.2-RELEASE/usr/bin}}"
X86_LIB="$HOME/.local/share/x86sim/app/${X86SIM_VERSION}/cli/libexec/arm64"
MAC_SDK="$HOME/.swiftpm/swift-sdks/darwin.artifactbundle/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"
DEST="$HOME/.local/share/apple-metal-${METAL_TOOLCHAIN_BUILD}"

mkdir -p "$HOME/bin" "$DEST" "$HOME/.cache/sweetpad/metal/fakebin" "$HOME/.cache/sweetpad/metal/prefix"

WORK="$HOME/.cache/apple-metal-work"
rm -rf "$WORK"
mkdir -p "$WORK/dec" "$WORK/bundle" "$WORK/x"

python3 - "$X86_LIB" "$DEST" "$WORK" "$METAL_TOOLCHAIN_BUILD" <<'PY'
import base64, importlib.util, json, os, shutil, struct, subprocess, sys, tempfile

rf_dir, dst, work, BUILD = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
spec = importlib.util.spec_from_file_location("runtime_fetch", os.path.join(rf_dir, "runtime-fetch.py"))
rf = importlib.util.module_from_spec(spec)
spec.loader.exec_module(rf)

ASSET_TYPE = "com.apple.MobileAsset.MetalToolchain"
KEEP = ["bin/metal", "bin/air-lld", "bin/metallib", "lib/clang", "lib/metalfe", "ToolchainInfo.plist"]

if os.path.isfile(os.path.join(dst, "bin", "metal")):
    print("MetalToolchain already extracted at", dst)
    sys.exit(0)

body = {
    "AssetAudience": rf.XCODE_SIM_AUDIENCE,
    "AssetType": ASSET_TYPE,
    "ClientVersion": 2,
    "CertIssuanceDay": "2023-12-10",
    "RequestedBuild": BUILD,
    "Build": BUILD,
    "BuildVersion": BUILD,
}
with tempfile.TemporaryDirectory() as tmp:
    r = subprocess.run(
        ["curl", "-sf", "--cacert", rf.apple_ca(tmp), "-H", "Content-Type: application/json",
         "-X", "POST", "--data", json.dumps(body), rf.GDMF],
        capture_output=True, text=True, check=True,
    ).stdout
p = r.strip().split(".")
d = json.loads(base64.urlsafe_b64decode(p[1] + "=" * (-len(p[1]) % 4)))
asset = next((a for a in d.get("Assets", []) if a.get("Build") == BUILD), None)
if not asset:
    sys.exit(f"No MetalToolchain {BUILD} in gdmf response")

aar = os.path.join(work, "toolchain.aar")
url = asset["__BaseURL"] + asset["__RelativePath"]
size = int(asset["_DownloadSize"])
subprocess.run(["curl", "-fSL", "-C", "-", "-o", aar, url], check=True)
if os.path.getsize(aar) != size:
    sys.exit(f"Size mismatch: {os.path.getsize(aar)} != {size}")

dec = os.path.join(work, "dec")
subprocess.run(["ipsw", "fw", "aea", aar, "-b", asset["ArchiveDecryptionKey"], "-o", dec], check=True)
os.unlink(aar)

for f in os.listdir(dec):
    subprocess.run([sys.executable, "-I", os.path.join(rf_dir, "aaextract.py"), os.path.join(dec, f),
                    "extract", os.path.join(work, "bundle")], check=True, stdout=subprocess.DEVNULL)
shutil.rmtree(dec)

dmgs = [os.path.join(dp, f) for dp, _, fs in os.walk(os.path.join(work, "bundle")) for f in fs if f.endswith(".dmg")]
dmg = max(dmgs, key=os.path.getsize)
listing = subprocess.run(["7z", "l", "-slt", dmg], capture_output=True, text=True, check=True).stdout
tc = sorted({ln[7:].split("/bin/metal")[0] for ln in listing.splitlines()
             if ln.startswith("Path = ") and ln.endswith("/bin/metal") and "/usr/metal/" in ln})
if not tc:
    sys.exit("No usr/metal/<n>/bin/metal found in dmg")
ex = os.path.join(work, "x")
subprocess.run(["7z", "x", "-snld", "-y", "-o" + ex, dmg] + [tc[0] + "/" + k for k in KEEP] + ["-r"],
               check=True, stdout=subprocess.DEVNULL)
shutil.rmtree(dst, ignore_errors=True)
shutil.move(os.path.join(ex, tc[0]), dst)

for b in ("metal", "air-lld"):
    bp = os.path.join(dst, "bin", b)
    if not os.path.exists(bp):
        continue
    data = open(bp, "rb").read()
    magic = struct.unpack_from(">I", data, 0)[0]
    if magic == 0xCAFEBABE:
        nfat = struct.unpack_from(">I", data, 4)[0]
        for i in range(nfat):
            cputype, cpusub, offset, sz, align = struct.unpack_from(">IIIII", data, 8 + 20 * i)
            if cputype == 0x01000007:
                mode = os.stat(bp).st_mode
                with open(bp + ".x86_64", "wb") as out:
                    out.write(data[offset:offset + sz])
                os.chmod(bp + ".x86_64", mode)
                os.replace(bp + ".x86_64", bp)
                break
PY
rm -rf "$WORK"

cat <<'EOF' > "$DEST/metal-shim.c"
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
void _os_log_error_impl(void *dso, void *log, int type, const char *fmt, void *buf, unsigned size) {
    (void)dso; (void)log; (void)type; (void)buf; (void)size;
    fprintf(stderr, "[os_log] %s\n", fmt);
}
__attribute__((noreturn)) void _ZNSt3__122__libcpp_verbose_abortEPKcz(const char *fmt, ...) {
    va_list ap; va_start(ap, fmt); vfprintf(stderr, fmt, ap); va_end(ap); abort();
}
EOF

ln -sfn /usr/libexec/sweetpad/llvm "$DEST/ld64.lld"
"$SWIFT_BIN/clang" -fuse-ld=lld -B "$DEST" -isysroot "$MAC_SDK" -target x86_64-apple-macos10.15 \
    -dynamiclib -O1 -Wno-unused-command-line-argument -o "$DEST/libmetalshim.dylib" "$DEST/metal-shim.c"

cat <<PY > "$HOME/bin/sweetpad-metal-darwin-bridge.py"
#!/usr/bin/env python3
import os, re, shlex, subprocess, sys

TC = os.path.expanduser("~/.local/share/apple-metal-${METAL_TOOLCHAIN_BUILD}")
DARLING = os.path.expanduser("~/.local/share/x86sim/darling-prefix/bin/darling")
DPREFIX = os.path.expanduser("~/.cache/sweetpad/metal/darling-prefix")
V = "/Volumes/SystemRoot"
os.makedirs(DPREFIX, exist_ok=True)

args_in = sys.argv[1:]
if not args_in:
    sys.exit("bridge: missing tool arg")
exe_arg, raw_args = args_in[0], args_in[1:]
tool = os.path.splitext(os.path.basename(exe_arg))[0]
if tool == "metallib":
    tool = "air-lld"

def strip_z(v):
    if v.startswith("Z:/") or v.startswith("z:/"):
        return "/" + v[3:]
    m = re.match(r"^([A-Za-z0-9_+=-]+?)[Zz]:(/.*)$", v)
    return (m.group(1) + m.group(2)) if m else v

def to_darling(v):
    if v.startswith("/"):
        return V + os.path.realpath(v) if os.path.exists(v) else V + os.path.normpath(v)
    prefixes = [
        "-I", "-F", "-L", "-o", "-MF", "-isysroot", "-isystem", "-iquote",
        "-iframework", "-idirafter", "-include", "-imacros",
        "--sysroot=", "--ld-path=", "-fmodules-cache-path=", "-fmodule-map-file=",
        "-resource-dir=", "--serialize-diagnostics=", "@",
    ]
    for p in prefixes:
        if v.startswith(p) and v[len(p):].startswith("/"):
            hp = v[len(p):]
            return p + (V + os.path.realpath(hp) if os.path.exists(hp) else V + os.path.normpath(hp))
    return v

cleaned, depfile, out_paths = [], None, []
expect_dep = expect_out = False
for raw in raw_args:
    a = strip_z(raw)
    if (a.startswith("--ld-path=") and a.endswith("metallib.exe")) or a == "-Wl,-flavor,air-lld":
        continue
    if expect_dep:
        depfile, expect_dep = a, False
    elif expect_out:
        out_paths.append(a); expect_out = False
    elif a == "-MF":
        expect_dep = True
    elif a in ("-o", "-serialize-diagnostics"):
        expect_out = True
    elif a.startswith("-MF") and len(a) > 3:
        depfile = a[3:]
    elif a.startswith("-o") and len(a) > 2:
        out_paths.append(a[2:])
    cleaned.append(to_darling(a))

for op in out_paths + ([depfile] if depfile else []):
    d = os.path.dirname(os.path.abspath(op))
    if d:
        os.makedirs(d, exist_ok=True)

cwd_d = V + os.path.realpath(os.getcwd())
cmd_str = "cd {} && DYLD_FORCE_FLAT_NAMESPACE=1 DYLD_INSERT_LIBRARIES={} exec {} {}".format(
    shlex.quote(cwd_d),
    shlex.quote(V + TC + "/libmetalshim.dylib"),
    shlex.quote(V + TC + "/bin/" + tool),
    " ".join(shlex.quote(x) for x in cleaned),
)
env = os.environ.copy()
env["DPREFIX"] = DPREFIX
res = subprocess.run([DARLING, "shell", "/bin/sh", "-c", cmd_str], env=env)
if res.returncode == 0 and depfile and os.path.isfile(depfile):
    txt = open(depfile, "r", encoding="utf-8", errors="replace").read().replace(V + "/", "/")
    open(depfile, "w", encoding="utf-8").write(txt)
sys.exit(res.returncode)
PY
chmod +x "$HOME/bin/sweetpad-metal-darwin-bridge.py"

printf '#!/bin/sh\nexit 0\n' > "$HOME/.cache/sweetpad/metal/fakebin/metal.exe"
printf '#!/bin/sh\nexit 0\n' > "$HOME/.cache/sweetpad/metal/fakebin/metallib.exe"
chmod +x "$HOME/.cache/sweetpad/metal/fakebin/metal.exe" "$HOME/.cache/sweetpad/metal/fakebin/metallib.exe"

cat <<EOF > "$HOME/.cache/sweetpad/metal/installation.json"
{
  "package": "Metal Developer Tools for Windows 6.2",
  "bin": "$HOME/.cache/sweetpad/metal/fakebin",
  "wine": "$HOME/bin/sweetpad-metal-darwin-bridge.py",
  "prefix": "$HOME/.cache/sweetpad/metal/prefix",
  "version": "${METAL_TOOLCHAIN_BUILD}-darling-bridge"
}
EOF
chmod 600 "$HOME/.cache/sweetpad/metal/installation.json"
chmod 700 "$HOME/.cache/sweetpad/metal" "$HOME/.cache/sweetpad/metal/fakebin" "$HOME/.cache/sweetpad/metal/prefix"

echo "MetalToolchain bridge installed (${METAL_TOOLCHAIN_BUILD})."
