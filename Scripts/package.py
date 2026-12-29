#!/usr/bin/env python3
"""Offline update of JerkTok's own two framework files in a verified Build 4 archive."""
from __future__ import annotations
from pathlib import Path, PurePosixPath
from copy import copy
from hashlib import sha256
import os
import plistlib
import re
import stat
import tempfile
import zipfile

BASE_SHA256="695f2b917804f68c358b0719e521a2a43e0168faac38cd02c9df6e213a012230"
BASE_NAME="JerkTok-1.0.0-4-483034-unsigned.ipa"
RELEASE=plistlib.loads(Path(__file__).with_name("Framework.plist").read_bytes())
VERSION=RELEASE["CFBundleShortVersionString"]
BUILD=RELEASE["CFBundleVersion"]
if not all(re.fullmatch(r"[0-9]+(?:\.[0-9]+){0,2}",value) for value in (VERSION,BUILD)):
    raise ValueError("Invalid JerkTok release identity")
ARCHIVE=f"JerkTok-{VERSION}-{BUILD}-483034-unsigned.ipa"
APP="Payload/TikTok.app/"
FRAMEWORK=APP+"Frameworks/JerkTok.framework/"
PATCHES={FRAMEWORK+name:"JerkTok.framework/"+name for name in ("Info.plist","JerkTok")}


def check(good,error):
    if not good:
        raise ValueError(error)


def digest(f):
    h=sha256()
    for chunk in iter(lambda: f.read(4<<20),b""):
        h.update(chunk)
    return h.hexdigest()


def hash_file(path):
    with path.open("rb") as f:
        return digest(f)


def preflight(z):
    infos=z.infolist()
    names=z.namelist()
    check(len(names)==len(set(names)) and set(PATCHES).issubset(names),"Missing or duplicate archive entries")
    check(infos and infos[0].header_offset==0 and z.start_dir < 0xffffffff,"Expected a standard Apple ZIP container")
    for item in infos:
        path=PurePosixPath(item.filename)
        check(not path.is_absolute() and ".." not in path.parts and "\\" not in item.filename and
              not stat.S_ISLNK(item.external_attr>>16) and item.flag_bits & 1 == 0,"Unexpected archive entry")
    info=plistlib.loads(z.read(APP+"Info.plist"))
    check((info.get("CFBundleShortVersionString"),info.get("CFBundleVersion"))==("48.3.0","483034"),
          "Unexpected base version")
    check(len(info.get("LSApplicationQueriesSchemes",[]))==55 and
          sum(len(x.get("CFBundleURLSchemes",[])) for x in info.get("CFBundleURLTypes",[]))==49,
          "Incomplete callback configuration")
    check(sum(n.endswith(".appex/Info.plist") for n in names)==9,"Extension set changed")
    check(b"@rpath/JerkTok.framework/JerkTok\0" in z.read(APP+info["CFBundleExecutable"]),"Missing framework load command")
    check(all(a.header_offset < b.header_offset for a,b in zip(infos,infos[1:])),"Unexpected ZIP order")
    return infos


def transfer(src,dst,start,stop):
    # Copy compressed ranges directly. An unchanged member keeps its entire local
    # record, compression, mode, path, extra fields and timestamp.
    src.seek(start)
    remaining=stop-start
    while remaining>0:
        try:
            n=os.copy_file_range(src.fileno(),dst.fileno(),min(remaining,256<<20))
        except OSError:
            data=src.read(min(remaining,4<<20))
            n=dst.write(data)
        check(0<n<=remaining,"Short copy while preparing IPA")
        remaining-=n


def replace(z,source,target,files):
    infos=preflight(z)
    with zipfile.ZipFile(target,"w",compression=zipfile.ZIP_DEFLATED,allowZip64=False) as out:
        out.comment=z.comment
        i=0
        while i<len(infos):
            item=infos[i]
            if item.filename in files:
                out.writestr(copy(item),files[item.filename],compress_type=zipfile.ZIP_DEFLATED,compresslevel=5)
                i+=1
                continue
            first=i
            delta=target.tell()-item.header_offset
            while i<len(infos) and infos[i].filename not in files:
                info=copy(infos[i])
                info.header_offset+=delta
                out.filelist.append(info)
                out.NameToInfo[info.filename]=info
                i+=1
            end=infos[i].header_offset if i<len(infos) else z.start_dir
            transfer(source,target,infos[first].header_offset,end)
            out.start_dir=target.tell()


def archive_check(file,out,original=None,deep=False):
    with zipfile.ZipFile(file) as z:
        infos=preflight(z)
        for name,path in PATCHES.items():
            check(z.read(name)==(out/path).read_bytes(),"Bundled framework differs from the release")
        check(z.getinfo(FRAMEWORK+"JerkTok").external_attr >> 16 & 0o111,"Missing executable mode")
        metadata=plistlib.loads(z.read(FRAMEWORK+"Info.plist"))
        check(metadata["CFBundleVersion"]==BUILD and metadata["CFBundleShortVersionString"]==VERSION,
              "Unexpected JerkTok release")
        if original:
            check(original.namelist()==z.namelist(),"Changed member list")
            for info in infos:
                old=original.getinfo(info.filename)
                check((old.external_attr,old.date_time)==(info.external_attr,info.date_time),"Changed archive metadata")
                if info.filename in PATCHES:
                    check(old.CRC!=info.CRC,"Framework file was not updated")
                    continue
                check((old.CRC,old.file_size,old.compress_size,old.compress_type)==
                      (info.CRC,info.file_size,info.compress_size,info.compress_type),"Non-framework entry differs")
                if deep:
                    with original.open(old) as a, z.open(info) as b:
                        check(digest(a)==digest(b),"Changed original member")
        if deep and not original:
            check(z.testzip() is None,"An IPA entry failed its CRC check")
        print(f"  IPA · {len(infos)} entries · two framework replacements · 9 extensions · 49 callbacks · 55 URL queries")


def package(out,base=None):
    base=(base or out.parent/"Build4"/BASE_NAME).resolve(strict=True)
    require_file=out/ARCHIVE
    check(base.is_file() and base!=require_file.resolve(),"Use the original unsigned JerkTok Build 4 as input")
    files={name:(out/path).read_bytes() for name,path in PATCHES.items()}
    with base.open("rb",buffering=0) as source:
        check(digest(source)==BASE_SHA256,"This is not the verified local Build 4 archive")
        with zipfile.ZipFile(source) as original:
            fd,name=tempfile.mkstemp(suffix=".ipa.part",dir=out)
            tmp=Path(name)
            try:
                with os.fdopen(fd,"wb",buffering=0) as target:
                    replace(original,source,target,files)
                    os.fsync(target.fileno())
                archive_check(tmp,out,original)
                os.replace(tmp,require_file)
            finally:
                tmp.unlink(missing_ok=True)
    checksum=hash_file(require_file)
    (out/"IPA-SHA256SUMS").write_text(f"{checksum}  {ARCHIVE}\n")
    print(f"  IPA SHA-256 {checksum}")


def verify_package(out,base=None):
    file=out/ARCHIVE
    checksum=hash_file(file)
    check((out/"IPA-SHA256SUMS").read_text()==f"{checksum}  {ARCHIVE}\n","Archive digest mismatch")
    base=base or out.parent/"Build4"/BASE_NAME
    if base.exists():
        check(hash_file(base)==BASE_SHA256,"Local Build 4 archive changed")
        with zipfile.ZipFile(base) as original:
            archive_check(file,out,original,deep=True)
        print("  All non-framework files match Build 4 byte for byte")
    else:
        archive_check(file,out,deep=True)
    print("  IPA SHA-256",checksum)
