#!/usr/bin/env python3
"""Offline arm64 builds. Run through Scripts/linux.sh for isolated tool paths."""
from __future__ import annotations
from hashlib import sha256
from pathlib import Path
import fcntl
import json
import os
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import time
import zipfile
from package import BUILD, VERSION

ROOT = Path(__file__).resolve().parents[1]
TOOLS = ROOT / "build/arch-ios"
SDK = TOOLS / "apple/iPhoneOS.sdk"
RESOURCES = TOOLS / "apple/lib/swift"
WORK = TOOLS / "work" / os.environ.get("JT_WORK","main")
DIST = ROOT / "dist" / ("Build"+BUILD)
TARGET = "arm64-apple-ios15.0"
FRAMEWORK = "JerkTok.framework/JerkTok"
BINARY = "JerkTok.dylib"
OUTPUTS = [BINARY, FRAMEWORK, "JerkTok.framework/Info.plist", "JerkTok.framework/Headers/JerkTok.h",
           "JerkTok.framework/Modules/module.modulemap"]

ZIP_NAME = f"JerkTok-{VERSION}-{BUILD}-ios-arm64.zip"
ZIP_INPUTS = OUTPUTS + ["SHA256SUMS","Sources.sha256"]


def require(condition,reason):
    if not condition:
        raise SystemExit(reason)


def checksum(path):
    with open(path,"rb") as f:
        return sha256_file(f)


def sha256_file(file):
    h = sha256()
    for chunk in iter(lambda: file.read(4 << 20),b""):
        h.update(chunk)
    return h.hexdigest()


def put(dest,content):
    if dest.exists() and dest.read_bytes() == content:
        return
    dest.parent.mkdir(parents=True,exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=dest.parent,delete=False) as tmp:
        tmp.write(content)
    os.replace(tmp.name,dest)


def command(args,cwd=None):
    return subprocess.check_output(list(map(str,args)),cwd=cwd,text=True)


def run(args,cwd,log):
    start = time.monotonic()
    with log.open("w") as stream:
        result = subprocess.run(list(map(str,args)),cwd=cwd,stdout=stream,stderr=subprocess.STDOUT)
    output=log.read_text(errors="replace")
    if result.returncode:
        # Keep the entire diagnostic on disk. Large Swift stack dumps can hide the actual error.
        for line in [line for line in output.splitlines() if not line.startswith("remark: ")][:75]:
            print(line[:600],file=sys.stderr)
        raise SystemExit(f"{args[0]} returned {result.returncode} · {log}")
    warnings=[x for x in output.splitlines() if ": warning:" in x and not x.lstrip().startswith("|")]
    for line in warnings[:25]:
        print(line[:350],file=sys.stderr)
    print(f"  {log.stem} · {time.monotonic()-start:.2f} s",flush=True)


def sources():
    files = sorted((ROOT / "Sources").glob("*/*.swift"))
    require(files and len(set(f.stem for f in files)) == len(files),"Swift file names must be distinct")
    files.extend([ROOT/"Sources/iOS/Entry.m",ROOT/"Sources/iOS/JerkTok.h",ROOT/"Scripts/Framework.plist"])
    inputs={f.relative_to(ROOT).as_posix():f.read_bytes() for f in files}
    label=inputs["Sources/Core/Release.swift"].decode()
    for key,value in (("build",BUILD),("version",VERSION)):
        require(f'static let {key} = "{value}"' in label,
                "The in-app JerkTok version must match the framework and IPA name")
    return inputs


def digest(parts):
    h = sha256()
    for path,blob in sorted(parts.items()):
        h.update(path.encode()+b"\0"+sha256(blob).digest())
    return h.hexdigest()


def snapshot(where):
    # A stable relative path for every file keeps .swiftdeps valid. Unchanged files preserve mtime.
    for _ in range(4):
        content=sources()
        if content == sources():
            break
    else:
        raise SystemExit("Sources are changing during snapshot creation")
    for path,blob in content.items():
        put(where/path,blob)
    return content


def verify_binary(path,install):
    info=command(["llvm-objdump","--macho","--private-headers",path])
    header=info.partition("Load command 0")[0]
    require("ARM64" in header and "DYLIB" in header and "NOUNDEFS" in header,"Unexpected binary kind")
    require("LC_BUILD_VERSION" in info and re.search(r"platform (?:ios|IOS|2)\b",info) and
            re.search(r"minos 15\.0(?:\.0)?\b",info),"Expected iPhoneOS with minimum version 15.0")
    require("LC_CODE_SIGNATURE" not in info and not re.search(r"\bcryptid [1-9]",info),"Expect an unsigned library")
    require("LC_DYLD_CHAINED_FIXUPS" in info and any(s in info for s in ("__mod_init_func","__init_offsets")),
            "Missing initializer or fixups")
    names = [s.strip().split(" (compatibility")[0] for s in command(
        ["llvm-objdump","--macho","--dylibs-used",path]).splitlines()[1:] if s.strip()]
    require(names and names[0] == "@rpath/"+install,"Unexpected install name")
    require(all(x.startswith(("/usr/lib/","/System/Library/Frameworks/")) for x in names[1:]),"Unexpected dependency")
    require(not any("PrivateFrameworks" in x or "Simulator" in x for x in names),"Unsupported dependency")
    exports = command(["llvm-nm","-gU",path])
    for symbol in ("_JerkTokPresent","_JerkTokStart"):
        require(any(x.endswith(" "+symbol) for x in exports.splitlines()),"Missing "+symbol)
    require(str(ROOT).encode() not in path.read_bytes(),"Local path embedded in library")
    return len(names)-1


def verify(out):
    plist=plistlib.loads((out/"JerkTok.framework/Info.plist").read_bytes())
    require(plist["CFBundleVersion"] == BUILD and plist["CFBundleShortVersionString"] == VERSION and
            plist["CFBundleExecutable"] == "JerkTok" and plist["MinimumOSVersion"] == "15.0","Bad framework version")
    for name in (BINARY,FRAMEWORK):
        n = verify_binary(out/name,name)
        print(f"  {name} · arm64 iOS 15+ · {n} system dependencies · {(out/name).stat().st_size:,} bytes")
    checks="".join(f"{checksum(out/k)}  {k}\n" for k in OUTPUTS)
    require((out/"SHA256SUMS").read_text()==checks,"Output digest mismatch")


def compile_module(mode):
    base=WORK / mode
    stage=base/"snapshot"
    out=base/"out"
    obj=base/"objects"
    logs=base/"logs"
    for folder in (stage,out,obj,logs,TOOLS/"cache/mod"):
        folder.mkdir(parents=True,exist_ok=True)
    config=json.loads((SDK/"SDKSettings.json").read_text())
    sdk=config["Version"]
    content=snapshot(stage)
    swift=sorted(k for k in content if k.endswith(".swift"))
    src_hash=digest(content)
    key=digest({"toolchain":(TOOLS/"toolchain.sha256").read_bytes(),"script":Path(__file__).read_bytes(),
                "bridge":content["Sources/iOS/JerkTok.h"],"inputs":"\0".join(swift).encode(),
                "env":(ROOT/"Scripts/linux.sh").read_bytes(),"mode":mode.encode()})
    identity=src_hash+" "+key
    state=base/"inputs.sha256"
    print(f"{mode} · sources {src_hash[:12]} · {len(swift)} Swift + ObjC · SDK {sdk}",flush=True)
    if state.is_file() and state.read_text()==identity and all((out/k).exists() for k in OUTPUTS+["SHA256SUMS"]):
        print("  cache hit · no compiler or linker needed")
        verify(out)
        return out,src_hash
    old=state.read_text().split() if state.is_file() else []
    # Invalidate the release marker before compiling. Never distribute stale results on a failed build.
    put(state,b"incomplete")
    bridge="Sources/iOS/JerkTok.h"
    entry="Sources/iOS/Entry.m"
    clang_stamp=digest({k:content[k] for k in (entry,bridge)}|{"toolchain":key.encode()})
    previous=obj/"entry.sha256"
    if not previous.exists() or previous.read_text()!=clang_stamp or not (obj/"Entry.o").is_file():
        run(["clang","-isysroot",SDK,"-target",TARGET,"-Oz","-fobjc-arc","-Wall","-Wextra","-Werror",
             "-c",entry,"-o",obj/"Entry.o"],stage,logs/"clang.log")
        put(previous,clang_stamp.encode())

    flags=["swiftc","-parse-as-library","-swift-version","5","-Osize","-target",TARGET,"-sdk",SDK,
           "-module-name","JerkTok","-module-cache-path",TOOLS/"cache/mod","-resource-dir",RESOURCES,
           "-Xcc","-DJT_SWIFT=1","-import-objc-header",bridge]
    server=TOOLS/"tool/OpenAppleMacrosServer"
    if server.is_file():
        flags+=["-load-plugin-executable",str(server)+"#SwiftUIMacros"]
    # Every Swift invocation gets the full module. The driver's dependency graph decides
    # what changed, including transitive uses of new declarations and the bridging header.
    count=max(1,min(8,int(os.environ.get("JT_JOBS","4"))))
    if mode=="build":
        mapping={"":{"swift-dependencies":str(obj/"master.swiftdeps")}}
        for name in swift:
            mapping[name]={key:str(obj/(Path(name).stem+ext)) for key,ext in
                           (("object",".o"),("swift-dependencies",".swiftdeps"),("dependencies",".d"))}
        put(obj/"map.json",json.dumps(mapping,sort_keys=True).encode())
        objects=[Path(mapping[name]["object"]) for name in swift]
        if len(old)!=2 or old[1]!=key:
            # With only master.priors removed the Swift driver can reconstruct
            # the previous graph from per-file dependencies. A new SDK, bridge
            # or compiler recipe needs fresh objects as well as a fresh graph.
            for file in ("master.swiftdeps","master.priors"):
                (obj/file).unlink(missing_ok=True)
            for name in swift:
                for path in mapping[name].values():
                    Path(path).unlink(missing_ok=True)
        before={p:p.stat().st_mtime_ns for p in objects if p.exists()}
        run(flags+["-incremental","-enable-batch-mode","-driver-batch-count",str(count),"-j",str(count),
                   "-emit-dependencies","-driver-show-incremental","-output-file-map",obj/"map.json","-c"]+swift,
            stage,logs/"swift-incremental.log")
        touched=[p.stem for p in objects if before.get(p)!=p.stat().st_mtime_ns]
        print(f"  recompiled {len(touched)}/{len(swift)}" + (" · "+", ".join(touched) if 0<len(touched)<=8 else ""))
    else:
        objects=[obj/"JerkTok.o"]
        run(flags+["-whole-module-optimization","-c",*swift,"-o",objects[0]],stage,logs/"swift-release.log")

    runtime=list((TOOLS/"apple/lib/clang").glob("[0-9][0-9]/lib/darwin/libclang_rt.ios.a"))
    require(len(runtime)==1,"Expected exactly one compiler runtime for iPhoneOS")
    link=[TOOLS/"tool/ld64.lld","-dylib","-arch","arm64","-platform_version","ios","15.0",sdk,
          "-syslibroot",SDK,"-undefined","error","-fatal_warnings","--error-limit=0",
          "-fixup_chains","-no_adhoc_codesign","-dead_strip","-dead_strip_dylibs","-x","-S",
          "-current_version",VERSION,"-compatibility_version","1.0","-headerpad_max_install_names",
          "-rpath","/usr/lib/swift","-L"+str(RESOURCES/"iphoneos"),"-L"+str(SDK/"usr/lib/swift"),
          "-L"+str(SDK/"usr/lib"),"-F"+str(SDK/"System/Library/Frameworks"),
          obj/"Entry.o",*objects,"-lSystem","-lobjc",runtime[0]]
    # SDK 27 imports header-only modules as auto-link hints. No such library exists
    # in the SDK. Keep undefined-symbol checking and fatal warnings enabled.
    for framework in ("CoreAudioTypes","UIUtilities"):
        if not (SDK/f"System/Library/Frameworks/{framework}.framework/{framework}.tbd").exists():
            link+=["--ignore-auto-link-option="+framework]
    for name in (BINARY,FRAMEWORK):
        path=out/name
        path.parent.mkdir(parents=True,exist_ok=True)
        new=path.with_name(path.name+".part")
        run(link+["-install_name","@rpath/"+name,"-o",new],stage,logs/("link-"+path.name+".log"))
        os.replace(new,path)
    put(out/"JerkTok.framework/Info.plist",content["Scripts/Framework.plist"])
    put(out/"JerkTok.framework/Headers/JerkTok.h",content[bridge])
    put(out/"JerkTok.framework/Modules/module.modulemap",b'framework module JerkTok { umbrella header "JerkTok.h" export * }\n')
    put(out/"SHA256SUMS","".join(f"{checksum(out/k)}  {k}\n" for k in OUTPUTS).encode())
    verify(out)
    put(state,identity.encode())
    print(out)
    return out,src_hash


def verify_zip(folder):
    with zipfile.ZipFile(folder/ZIP_NAME) as z:
        require(z.namelist()==ZIP_INPUTS,"Unexpected distribution archive contents")
        for item in z.infolist():
            require(z.read(item)==(folder/item.filename).read_bytes(),"ZIP release does not match "+item.filename)
            executable=bool((item.external_attr>>16)&0o111)
            require(executable==(item.filename in (BINARY,FRAMEWORK)),"Incorrect ZIP mode for "+item.filename)


def release_checksums(folder,with_ipa):
    # Both component manifests have already been checked against the files.
    # Include the exact library ZIP and source stamp in one user-facing list.
    manifest=(folder/"IPA-SHA256SUMS").read_text() if with_ipa else ""
    manifest+=(folder/"SHA256SUMS").read_text()
    for name in (ZIP_NAME,"Sources.sha256"):
        manifest+=f"{checksum(folder/name)}  {name}\n"
    return manifest


def publish(out,src_hash,base=None):
    require(digest(sources())==src_hash,"New edits were made during compilation. Run again to publish a current build.")
    # A library-only release must never replace files beside an older IPA.
    # An ipa build always stages a complete, matching set in the main folder.
    destination = DIST if base is not None else DIST.with_name(DIST.name+"-library")
    destination.parent.mkdir(parents=True,exist_ok=True)
    # Validate a complete candidate next to dist before replacing any output.
    # A bad base or a full disk during packaging leaves the last build usable.
    with tempfile.TemporaryDirectory(prefix=".JerkTok-stage-",dir=destination.parent) as tmp:
        stage=Path(tmp)
        for name in OUTPUTS+["SHA256SUMS"]:
            put(stage/name,(out/name).read_bytes())
        for name in (BINARY,FRAMEWORK):
            (stage/name).chmod(0o700)
        verify(stage)
        put(stage/"Sources.sha256",(src_hash+"\n").encode())
        with zipfile.ZipFile(stage/ZIP_NAME,"w") as z:
            for name in ZIP_INPUTS:
                # Stable timestamp and Unix modes independent of umask and timezone.
                info=zipfile.ZipInfo(name)
                info.create_system=3
                info.external_attr=(0o100755 if name in (BINARY,FRAMEWORK) else 0o100644)<<16
                z.writestr(info,(stage/name).read_bytes(),compress_type=zipfile.ZIP_DEFLATED,compresslevel=6)
        verify_zip(stage)
        files=OUTPUTS+[ZIP_NAME,"SHA256SUMS"]
        if base is not None:
            from package import ARCHIVE, package
            package(stage,base)
            files.extend([ARCHIVE,"IPA-SHA256SUMS"])
        put(stage/"Checksums.sha256",release_checksums(stage,base is not None).encode())
        files.extend(["Sources.sha256","Checksums.sha256"])
        # Workers share one publication lock. No compiler work holds it.
        # Leave unrelated files in the release directory alone.
        with (TOOLS/"publication.lock").open("a") as lock:
            fcntl.flock(lock,fcntl.LOCK_EX)
            require(digest(sources())==src_hash,"Sources changed during packaging. Rebuild before publishing.")
            for name in files:
                (destination/name).parent.mkdir(parents=True,exist_ok=True)
            for name in files:
                os.replace(stage/name,destination/name)
        if base is not None:
            print(destination/ARCHIVE)
        print(destination/ZIP_NAME)


def main():
    require(Path(os.environ["JT"]).resolve()==TOOLS.resolve() and WORK.resolve().is_relative_to(TOOLS.resolve()),
            "Use the isolated local toolchain")
    mode=sys.argv[1]
    require(mode in ("build","quick-ipa","release","verify","ipa"),"Unexpected build mode")
    require(len(sys.argv)==2 or (mode in ("quick-ipa","ipa","verify") and len(sys.argv)==3),"Unexpected arguments")
    if mode in ("ipa","quick-ipa","verify"):
        from package import ARCHIVE, BASE_NAME, package, verify_package
        base=Path(sys.argv[2]).resolve(strict=True) if len(sys.argv)==3 else DIST.parent/"Build4"/BASE_NAME
    if mode=="verify":
        with (TOOLS/"publication.lock").open("a") as lock:
            fcntl.flock(lock,fcntl.LOCK_SH)
            verify(DIST)
            verify_zip(DIST)
            require((DIST/"Sources.sha256").read_text().strip()==digest(sources()),"Release differs from working sources")
            verify_package(DIST,base)
            require((DIST/"Checksums.sha256").read_text()==release_checksums(DIST,True),"Release checksum list mismatch")
        return
    out,src_hash=compile_module("build" if mode in ("build","quick-ipa") else "release")
    if mode in ("ipa","release"):
        publish(out,src_hash,base if mode=="ipa" else None)
    if mode=="quick-ipa":
        # Never publish development objects to dist, even when both builds run concurrently.
        require(digest(sources())==src_hash,"New edits were made during compilation. Run again to package current sources.")
        package(out,base)
        print(out/ARCHIVE)


if __name__=="__main__":
    start=time.monotonic()
    main()
    print(f"Total {time.monotonic()-start:.2f} s")
