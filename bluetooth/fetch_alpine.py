#!/usr/bin/env python3
"""Fetch BlueZ 5 bluetoothd + dbus-daemon and exactly the shared libraries they need from Alpine armv7 packages.
  fetch_alpine.py <alpine-version> <dl-cache-dir> <out-dir>
out-dir gets bluetoothd, dbus-daemon, lib/ (ld-musl + libraries) and versions.txt. Needs arm-linux-gnueabi-readelf."""
import io, os, re, subprocess, sys, tarfile, urllib.request
ver, dl, out = sys.argv[1:4]
M = f"https://dl-cdn.alpinelinux.org/alpine/v{ver}/main/armv7"
os.makedirs(dl, exist_ok=True); os.makedirs(os.path.join(out, "lib"), exist_ok=True)
def get(name):
    p = os.path.join(dl, name)
    if not os.path.exists(p):
        urllib.request.urlretrieve(f"{M}/{name}", p)
    return p
idx = tarfile.open(get("APKINDEX.tar.gz")).extractfile("APKINDEX").read().decode()
pkgs, so = {}, {}
for block in idx.split("\n\n"):
    f = dict(l.split(":", 1) for l in block.splitlines() if len(l) > 2 and l[1] == ":")
    if "P" not in f: continue
    pkgs[f["P"]] = f["V"]
    for p in f.get("p", "").split():
        if p.startswith("so:"): so.setdefault(p[3:].split("=")[0], f["P"])
files, used = {}, set()
def unpack(pkg):
    if pkg in used: return
    used.add(pkg)
    data = open(get(f"{pkg}-{pkgs[pkg]}.apk"), "rb").read()
    # an .apk is several concatenated gzip streams; the last one holds the files
    for m in [x.start() for x in re.finditer(b"\x1f\x8b\x08", data)][::-1]:
        try:
            t = tarfile.open(fileobj=io.BytesIO(data[m:]), mode="r:gz")
            for i in t.getmembers():
                if i.isfile(): files[i.name] = files[os.path.basename(i.name)] = (t, i)
                elif i.issym(): files.setdefault(os.path.basename(i.name), ("link", i.linkname))
            break
        except tarfile.TarError: continue
def read(name):
    t, i = files[name]
    while t == "link": t, i = files[os.path.basename(i)]
    return t.extractfile(i).read()
def needed(path):
    r = subprocess.run(["arm-linux-gnueabi-readelf", "-d", path], capture_output=True, text=True).stdout
    return re.findall(r"\(NEEDED\).*\[(.+)\]", r)
unpack("bluez"); unpack("dbus"); unpack("musl")
for name, target in (("usr/lib/bluetooth/bluetoothd", "bluetoothd"), ("usr/bin/dbus-daemon", "dbus-daemon")):
    open(os.path.join(out, target), "wb").write(read(name))
open(os.path.join(out, "lib/ld-musl-armhf.so.1"), "wb").write(read("ld-musl-armhf.so.1"))
todo = [os.path.join(out, "bluetoothd"), os.path.join(out, "dbus-daemon")]
while todo:
    for lib in needed(todo.pop()):
        dst = os.path.join(out, "lib", lib)
        if lib.startswith(("libc.musl", "ld-musl")) or os.path.exists(dst): continue
        unpack(so[lib]); open(dst, "wb").write(read(lib)); todo.append(dst)
open(os.path.join(out, "versions.txt"), "w").write("".join(f"{p}-{pkgs[p]}\n" for p in sorted(used)))
print("bluetooth kit:", " ".join(sorted(os.listdir(os.path.join(out, "lib")))))
