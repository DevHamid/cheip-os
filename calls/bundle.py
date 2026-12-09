#!/usr/bin/env python3
"""cheip-calls and every library it needs from the sysroot, except the ones
every phone has (musl, the C++ runtime): bundle.py PROGRAM SYSROOT OUTDIR"""
import os, shutil, subprocess, sys
prog, root, out = sys.argv[1:4]
SKIP = ("ld-musl", "libc.musl", "libc.so", "libstdc++", "libgcc_s", "libm.so", "libpthread", "libdl.so", "librt.so")
lib_out = os.path.join(out, "cheip-calls.lib")
os.makedirs(lib_out, exist_ok=True)
shutil.copy(prog, os.path.join(out, "cheip-calls"))
# the program looks for its libraries in the folder next to it
subprocess.run(["patchelf", "--set-rpath", "$ORIGIN/cheip-calls.lib", os.path.join(out, "cheip-calls")], check=True)

def needed(path):
    r = subprocess.run(["llvm-readelf", "-d", path], capture_output=True, text=True).stdout
    return [l.split("[")[1].split("]")[0] for l in r.splitlines() if "(NEEDED)" in l]

def find(name):
    for d in ("usr/lib", "lib", "usr/lib/pulseaudio"):
        p = os.path.join(root, d, name)
        if os.path.exists(p):
            return p
    return None

todo, seen, missing = [prog], set(), []
while todo:
    for n in needed(todo.pop()):
        if n in seen or n.startswith(SKIP):
            continue
        seen.add(n)
        p = find(n)
        if p is None:
            missing.append(n)
            continue
        real = os.path.realpath(p)
        shutil.copy(real, os.path.join(lib_out, n))
        subprocess.run(["llvm-strip", "--strip-unneeded", os.path.join(lib_out, n)])
        # each library finds its own next to it, whichever loads it
        subprocess.run(["patchelf", "--set-rpath", "$ORIGIN", os.path.join(lib_out, n)])
        todo.append(real)
size = sum(os.path.getsize(os.path.join(lib_out, f)) for f in os.listdir(lib_out))
print(len(seen), "libraries,", size // 1024 // 1024, "MB")
if missing:
    print("not found:", " ".join(missing))
