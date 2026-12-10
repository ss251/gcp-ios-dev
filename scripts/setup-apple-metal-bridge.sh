#!/usr/bin/env bash
# Optional Apple-ID-free Metal shader compiler bridge for SweetPad on Linux:
# Downloads Apple's public MetalToolchain asset (e.g. 27B47) from Apple's CDN
# directly via gdmf.apple.com (using system CA certs), decrypts via x86Sim's
# bundled `ipsw fw aea`, extracts AA01 + pbzx in bounded-memory pure Python + 7z,
# compiles a tiny shim dylib against SweetPad's exported MacOSX.sdk, and registers
# ~/.cache/sweetpad/metal/installation.json (mode 0600) for Darling execution.
set -Eeuo pipefail

METAL_TOOLCHAIN_BUILD="${METAL_TOOLCHAIN_BUILD:-27B47}"
X86SIM_VERSION="${X86SIM_VERSION:-0.12.6}"
X86="${X86SIM_BIN:-$HOME/.local/bin/x86sim.AppImage}"
DEST="$HOME/.local/share/apple-metal-${METAL_TOOLCHAIN_BUILD}"
MAC_SDK="$HOME/.swiftpm/swift-sdks/darwin.artifactbundle/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"

# Add x86Sim's bundled bin dir (ipsw, 7z) if already extracted under ~/.local/share/x86sim/app/.
for app_bin in "$HOME/.local/share/x86sim/app/${X86SIM_VERSION}/bin" "$HOME/.local/share/x86sim/app"/*/bin; do
    if [[ -x "${app_bin}/ipsw" ]] && [[ -x "${app_bin}/7z" ]]; then
        export PATH="${app_bin}:$PATH"
        break
    fi
done

if [[ ! -f "$DEST/bin/metal" ]] && { ! command -v ipsw >/dev/null 2>&1 || ! command -v 7z >/dev/null 2>&1; }; then
    if [[ "${METAL_BRIDGE_IN_X86SIM_SHELL:-0}" != "1" ]] && [[ -x "$X86" ]]; then
        SCRIPT_PATH="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)/$(basename "${BASH_SOURCE[0]:-$0}")"
        export METAL_BRIDGE_IN_X86SIM_SHELL=1
        exec "$X86" shell -c "exec bash $(printf '%q' "$SCRIPT_PATH")"
    fi
fi

if [[ -f "$HOME/.config/sweetpad/linux-env.sh" ]]; then
    # shellcheck disable=SC1091
    source "$HOME/.config/sweetpad/linux-env.sh"
fi

DEFAULT_SWIFT_BIN="$(find "$HOME/swift" "$HOME/.local/share/x86sim-dev" -maxdepth 5 -path '*/usr/bin' -type d 2>/dev/null | head -n 1 || true)"
if [[ -z "${SWIFT_BIN:-}" ]]; then
    if command -v swiftc >/dev/null 2>&1; then
        SWIFT_BIN="$(dirname "$(command -v swiftc)")"
    else
        SWIFT_BIN="${DEFAULT_SWIFT_BIN:-$HOME/swift/swift-6.4.2-RELEASE/usr/bin}"
    fi
fi

mkdir -p "$HOME/bin" "$DEST" "$HOME/.cache/sweetpad/metal/fakebin" "$HOME/.cache/sweetpad/metal/prefix"

if [[ -f "$DEST/bin/metal" ]]; then
    echo "MetalToolchain already cached at ${DEST}; skipping network download."
else
    command -v ipsw >/dev/null 2>&1 || { echo "Error: ipsw not found on PATH (install x86Sim first)." >&2; exit 1; }
    command -v 7z >/dev/null 2>&1 || { echo "Error: 7z not found on PATH (install p7zip-full or x86Sim first)." >&2; exit 1; }

    WORK="$HOME/.cache/apple-metal-work"
    rm -rf "$WORK"
    mkdir -p "$WORK/dec" "$WORK/bundle" "$WORK/x"

    python3 - "$DEST" "$WORK" "$METAL_TOOLCHAIN_BUILD" <<'PY'
import base64
import json
import lzma
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import urllib.request

dst, work, BUILD = sys.argv[1], sys.argv[2], sys.argv[3]

if os.path.isfile(os.path.join(dst, "bin", "metal")):
    print("MetalToolchain already cached at", dst)
    sys.exit(0)

GDMF_URL = "https://gdmf.apple.com/v2/assets"
XCODE_SIM_AUDIENCE = "02d8e57e-dd1c-4090-aa50-b4ed2aef0062"
ASSET_TYPE = "com.apple.MobileAsset.MetalToolchain"
APPLE_ROOT_URL = "https://www.apple.com/appleca/AppleIncRootCertificate.cer"
KEEP = ["bin/metal", "bin/air-lld", "bin/metallib", "lib/clang", "lib/metalfe", "ToolchainInfo.plist"]
CHUNK_IO = 1 << 20  # 1 MiB bounded I/O slices to prevent MemoryError on large payloads
HASH_FIELD_SIZES = {"F": 4, "G": 20, "H": 32, "I": 48, "J": 64}


def query_gdmf(body_json: str) -> str:
    cmd = ["curl", "-fsSL", "-H", "Content-Type: application/json", "-X", "POST", "--data", body_json, GDMF_URL]
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode == 0:
        return res.stdout
    # Fallback only if host system CA store lacks Apple Root CA (curl SSL error 60)
    if res.returncode == 60:
        with tempfile.TemporaryDirectory() as tmp:
            der = os.path.join(tmp, "apple-root.cer")
            pem = os.path.join(tmp, "apple-root.pem")
            urllib.request.urlretrieve(APPLE_ROOT_URL, der)
            subprocess.run(["openssl", "x509", "-inform", "der", "-in", der, "-out", pem], check=True)
            return subprocess.run(
                ["curl", "-fsSL", "--cacert", pem, "-H", "Content-Type: application/json",
                 "-X", "POST", "--data", body_json, GDMF_URL],
                capture_output=True, text=True, check=True,
            ).stdout
    raise subprocess.CalledProcessError(res.returncode, cmd, res.stdout, res.stderr)


class BoundedStream:
    """Forward-only bounded reader over `limit` bytes without buffering the whole payload."""

    def __init__(self, stream, limit: int):
        self.stream = stream
        self.remaining = limit

    def read(self, n: int = -1) -> bytes:
        if self.remaining <= 0:
            return b""
        want = self.remaining if n < 0 else min(n, self.remaining)
        chunks = []
        got = 0
        while got < want:
            part = self.stream.read(min(want - got, CHUNK_IO))
            if not part:
                break
            chunks.append(part)
            got += len(part)
            self.remaining -= len(part)
        return b"".join(chunks)

    def read_exact(self, n: int) -> bytes:
        data = self.read(n)
        if len(data) != n:
            raise EOFError(f"truncated stream: wanted {n} bytes, got {len(data)}")
        return data

    def skip_rest(self) -> None:
        if self.remaining <= 0:
            return
        if hasattr(self.stream, "seekable") and self.stream.seekable():
            self.stream.seek(self.remaining, os.SEEK_CUR)
            self.remaining = 0
            return
        while self.remaining > 0:
            part = self.stream.read(min(self.remaining, CHUNK_IO))
            if not part:
                raise EOFError("truncated stream during skip")
            self.remaining -= len(part)


class PbzxStream:
    """Streaming forward reader over a pbzx payload with bounded memory per slice."""

    def __init__(self, stream: BoundedStream, header_consumed: bool = False):
        self.stream = stream
        self.buf = bytearray()
        self.pos = 0
        self.chunk_left = 0
        self.decomp = None
        if not header_consumed:
            magic = stream.read_exact(4)
            if magic != b"pbzx":
                raise ValueError(f"not pbzx stream: {magic!r}")
            stream.read_exact(8)  # chunk size header

    def _fill(self, target: int) -> bool:
        if self.pos > 0:
            del self.buf[:self.pos]
            self.pos = 0
        while len(self.buf) < target:
            if self.chunk_left == 0 and (self.decomp is None or self.decomp.eof):
                hd = self.stream.read(16)
                if not hd:
                    return len(self.buf) > 0
                if len(hd) < 16:
                    raise EOFError("truncated pbzx chunk header")
                _us, cs = struct.unpack(">QQ", hd)
                self.chunk_left = cs
                self.decomp = None
                if cs == 0:
                    continue
                peek = self.stream.read_exact(min(6, cs))
                self.chunk_left -= len(peek)
                if peek.startswith(b"\xfd7zXZ\0"):
                    self.decomp = lzma.LZMADecompressor()
                    self.buf.extend(self.decomp.decompress(peek))
                else:
                    self.buf.extend(peek)
            elif self.decomp is not None and not self.decomp.needs_input:
                out = self.decomp.decompress(b"", max_length=CHUNK_IO)
                if out:
                    self.buf.extend(out)
                elif self.decomp.eof:
                    self.decomp = None
            else:
                block = self.stream.read_exact(min(CHUNK_IO, self.chunk_left))
                self.chunk_left -= len(block)
                if self.decomp is not None:
                    self.buf.extend(self.decomp.decompress(block, max_length=CHUNK_IO))
                else:
                    self.buf.extend(block)
        return True

    def read(self, n: int) -> bytes:
        if n <= 0:
            return b""
        if len(self.buf) - self.pos < n:
            self._fill(n)
        end = min(len(self.buf), self.pos + n)
        out = bytes(self.buf[self.pos:end])
        self.pos = end
        return out


def read_exact_any(stream, n: int) -> bytes:
    chunks = []
    got = 0
    while got < n:
        part = stream.read(n - got)
        if not part:
            break
        chunks.append(part)
        got += len(part)
    return b"".join(chunks)


def aa01_entries(stream):
    while True:
        hd = read_exact_any(stream, 6)
        if len(hd) < 6:
            return
        if hd[:4] != b"AA01":
            raise ValueError(f"bad AA01 header magic {hd[:4]!r}")
        size = struct.unpack("<H", hd[4:])[0]
        if size < 6:
            raise ValueError(f"invalid AA01 header size {size}")
        h = read_exact_any(stream, size - 6)
        if len(h) != size - 6:
            raise EOFError("truncated AA01 header")
        fields, blobs, o = {}, [], 0
        while o < len(h):
            key, t = h[o:o + 3].decode("ascii", errors="replace"), chr(h[o + 3])
            o += 4
            if t in "1248":
                n = int(t)
                fields[key] = int.from_bytes(h[o:o + n], "little")
                o += n
            elif t == "*":
                fields[key] = True
            elif t == "P":
                n = struct.unpack_from("<H", h, o)[0]
                fields[key] = h[o + 2:o + 2 + n].decode("utf-8", errors="replace")
                o += 2 + n
            elif t in "TS":
                o += 12
            elif t in "ABC":
                n = {"A": 2, "B": 4, "C": 8}[t]
                blobs.append((key, int.from_bytes(h[o:o + n], "little")))
                o += n
            elif t in HASH_FIELD_SIZES:
                o += HASH_FIELD_SIZES[t]
            else:
                raise ValueError(f"unknown AA01 field type {key}{t}")
        yield fields, blobs


def aa01_extract(stream, out_dir: str) -> None:
    out_real = os.path.realpath(out_dir)
    for fields, blobs in aa01_entries(stream):
        typ = chr(fields.get("TYP", 0))
        name = fields.get("PAT", "")
        for key, size in blobs:
            blob = BoundedStream(stream, size)
            if typ == "M" and key == "DAT" and size >= 12:
                magic4 = blob.read(4)
                if magic4 == b"pbzx":
                    blob.read_exact(8)
                    aa01_extract(PbzxStream(blob, header_consumed=True), out_dir)
                blob.skip_rest()
            elif typ == "F" and key == "DAT":
                dst_path = os.path.realpath(os.path.join(out_real, name))
                if os.path.commonpath([out_real, dst_path]) != out_real:
                    raise ValueError(f"unsafe path in AA01 archive: {name!r}")
                os.makedirs(os.path.dirname(dst_path), exist_ok=True)
                with open(dst_path, "wb") as w:
                    while True:
                        chunk = blob.read(CHUNK_IO)
                        if not chunk:
                            break
                        w.write(chunk)
                if blob.remaining != 0:
                    raise EOFError(f"truncated file blob for {name!r}")
            else:
                blob.skip_rest()
        if typ == "D" and name:
            dst_dir = os.path.realpath(os.path.join(out_real, name))
            if os.path.commonpath([out_real, dst_dir]) != out_real:
                raise ValueError(f"unsafe dir in AA01 archive: {name!r}")
            os.makedirs(dst_dir, exist_ok=True)


def thin_macho_x86_64(path: str) -> None:
    with open(path, "rb") as f:
        hdr = f.read(8)
        if len(hdr) < 8:
            return
        magic, nfat = struct.unpack(">II", hdr)
        if magic != 0xCAFEBABE:
            return
        if nfat > 64:
            raise ValueError(f"unexpected Mach-O fat arch count {nfat} in {path}")
        entries_raw = f.read(20 * nfat)
        for i in range(nfat):
            cputype, _cpusub, offset, sz, _align = struct.unpack_from(">IIIII", entries_raw, 20 * i)
            if cputype == 0x01000007:
                mode = os.stat(path).st_mode
                tmp_out = path + ".x86_64"
                f.seek(offset)
                left = sz
                with open(tmp_out, "wb") as out:
                    while left > 0:
                        blk = f.read(min(left, CHUNK_IO))
                        if not blk:
                            raise EOFError(f"truncated fat slice in {path}")
                        out.write(blk)
                        left -= len(blk)
                os.chmod(tmp_out, mode)
                os.replace(tmp_out, path)
                return


body = {
    "AssetAudience": XCODE_SIM_AUDIENCE,
    "AssetType": ASSET_TYPE,
    "ClientVersion": 2,
    "CertIssuanceDay": "2023-12-10",
    "RequestedBuild": BUILD,
    "Build": BUILD,
    "BuildVersion": BUILD,
}
jwt_resp = query_gdmf(json.dumps(body))
parts = jwt_resp.strip().split(".")
if len(parts) < 2:
    sys.exit("Unexpected response from gdmf.apple.com")
payload = json.loads(base64.urlsafe_b64decode(parts[1] + "=" * (-len(parts[1]) % 4)))
asset = next((a for a in payload.get("Assets", []) if a.get("Build") == BUILD), None)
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

bundle_dir = os.path.join(work, "bundle")
for fname in sorted(os.listdir(dec)):
    fpath = os.path.join(dec, fname)
    if os.path.isfile(fpath):
        with open(fpath, "rb") as af:
            aa01_extract(af, bundle_dir)
shutil.rmtree(dec)

dmgs = [os.path.join(dp, f) for dp, _, fs in os.walk(bundle_dir) for f in fs if f.endswith(".dmg")]
if not dmgs:
    sys.exit("No .dmg disk image found inside decrypted MetalToolchain bundle")
dmg = max(dmgs, key=os.path.getsize)

listing = subprocess.run(["7z", "l", "-slt", dmg], capture_output=True, text=True, check=True).stdout
tc = sorted({
    ln[7:].split("/bin/metal")[0]
    for ln in listing.splitlines()
    if ln.startswith("Path = ") and ln.endswith("/bin/metal") and "/usr/metal/" in ln
})
if not tc:
    sys.exit("No usr/metal/<n>/bin/metal found in dmg")

ex = os.path.join(work, "x")
subprocess.run(
    ["7z", "x", "-snld", "-y", "-o" + ex, dmg] + [tc[0] + "/" + k for k in KEEP] + ["-r"],
    check=True,
    stdout=subprocess.DEVNULL,
)
shutil.rmtree(dst, ignore_errors=True)
shutil.move(os.path.join(ex, tc[0]), dst)

for b in ("metal", "air-lld"):
    bp = os.path.join(dst, "bin", b)
    if os.path.exists(bp):
        thin_macho_x86_64(bp)
PY
    rm -rf "$WORK"
fi

if [[ ! -f "$DEST/libmetalshim.dylib" ]]; then
    [[ -d "$MAC_SDK" ]] || {
        echo "Error: SweetPad MacOSX.sdk not found at ${MAC_SDK}; run setup-sweetpad-x86sim.sh first." >&2
        exit 1
    }
    [[ -x "$SWIFT_BIN/clang" ]] || {
        echo "Error: Swift toolchain clang not found at ${SWIFT_BIN}/clang" >&2
        exit 1
    }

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
fi

cat <<PY > "$HOME/bin/sweetpad-metal-darwin-bridge.py"
#!/usr/bin/env python3
import os, re, shlex, subprocess, sys

TC = os.path.expanduser("~/.local/share/apple-metal-${METAL_TOOLCHAIN_BUILD}")
DARLING = os.path.expanduser("~/.local/share/x86sim/darling-prefix/bin/darling")
if not os.path.exists(DARLING) and os.path.exists("/opt/x86sim/darling/bin/darling"):
    DARLING = "/opt/x86sim/darling/bin/darling"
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
    with open(depfile, "r", encoding="utf-8", errors="replace") as df:
        txt = df.read().replace(V + "/", "/")
    with open(depfile, "w", encoding="utf-8") as df:
        df.write(txt)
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

echo "MetalToolchain bridge installed (${METAL_TOOLCHAIN_BUILD}-darling-bridge)."
