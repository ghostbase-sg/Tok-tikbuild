#!/usr/bin/env python3
"""Offline framework update and original install IDs for the verified Build 4 archive."""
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
BASE_ID="sg.ghostbase.jerktok.parallel"
INSTALL_ID="com.zhiliaoapp.musically"
# Derived from the pinned base. Also verify the exact allowed changes when
# checking a release on a machine without that archive.
PLISTS_SHA256="637635d1a9a2e38e7805133d4dbcff1b980beba72cb245f7df611f97de2d1d4c"
UNCHANGED_SHA256="c246f1b3dac45bb5403188579d5172df92ef3dd1aaaa8b988ee5373cafdf244f"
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


def install_plists(z,source_id):
    main=APP+"Info.plist"
    extensions=[name for name in z.namelist() if name.endswith(".appex/Info.plist")]
    check(len(extensions)==9 and all(re.fullmatch(re.escape(APP)+r"PlugIns/[^/]+\.appex/Info\.plist",n)
                                     for n in extensions),"Extension set changed")
    result={}
    h=sha256()
    for path in [main,*extensions]:
        data=z.read(path)
        info=plistlib.loads(data)
        identifier=info.get("CFBundleIdentifier")
        if path==main:
            check(identifier==source_id and info.get("JerkTokInstallID")==source_id,"Unexpected main install ID")
            info["JerkTokInstallID"]=INSTALL_ID
        else:
            check(isinstance(identifier,str) and identifier.startswith(source_id+".") and
                  len(identifier)>len(source_id)+1,"Unexpected extension ID")
        # The suffix is not necessarily the extension directory's name.
        info["CFBundleIdentifier"]=INSTALL_ID+identifier[len(source_id):]
        fmt=plistlib.FMT_BINARY if data.startswith(b"bplist00") else plistlib.FMT_XML
        result[path]=plistlib.dumps(info,fmt=fmt,sort_keys=False)
        if source_id==INSTALL_ID:
            check(data==result[path],"Unexpected install plist encoding")
        h.update(path.encode()+b"\0"+sha256(result[path]).digest())
    check(h.hexdigest()==PLISTS_SHA256,"Install plist differs outside the permitted ID fields")
    return result


def unchanged_digest(z,plists):
    # Streaming to EOF verifies each CRC as well. Bind member names, order,
    # modes and timestamps, including those of the twelve replaced members.
    h=sha256()
    for entry in z.infolist():
        h.update(entry.filename.encode()+b"\0")
        h.update(str((entry.external_attr,entry.date_time)).encode())
        if entry.filename in PATCHES or entry.filename in plists:
            continue
        h.update(str((entry.CRC,entry.file_size,entry.compress_size,entry.compress_type)).encode())
        with z.open(entry) as stream:
            h.update(bytes.fromhex(digest(stream)))
    return h.hexdigest()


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
    check(files.keys()==PATCHES.keys(),"Unexpected framework replacements")
    files={**files,**install_plists(z,BASE_ID)}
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
        plists=install_plists(z,INSTALL_ID)
        for name,path in PATCHES.items():
            check(z.read(name)==(out/path).read_bytes(),"Bundled framework differs from the release")
        check(z.getinfo(FRAMEWORK+"JerkTok").external_attr >> 16 & 0o111,"Missing executable mode")
        metadata=plistlib.loads(z.read(FRAMEWORK+"Info.plist"))
        check(metadata["CFBundleVersion"]==BUILD and metadata["CFBundleShortVersionString"]==VERSION,
              "Unexpected JerkTok release")
        if original:
            check(original.namelist()==z.namelist(),"Changed member list")
            check(plists==install_plists(original,BASE_ID),"Changed fields beyond install IDs")
            for info in infos:
                old=original.getinfo(info.filename)
                check((old.external_attr,old.date_time)==(info.external_attr,info.date_time),"Changed archive metadata")
                if info.filename in PATCHES:
                    check(old.CRC!=info.CRC,"Framework file was not updated")
                    continue
                if info.filename in plists:
                    continue
                check((old.CRC,old.file_size,old.compress_size,old.compress_type)==
                      (info.CRC,info.file_size,info.compress_size,info.compress_type),"Unexpected archive change")
                if deep:
                    with original.open(old) as a, z.open(info) as b:
                        check(digest(a)==digest(b),"Changed original member")
        else:
            check(unchanged_digest(z,plists)==UNCHANGED_SHA256,"Unchanged members differ from Build 4")
        print(f"  IPA · {len(infos)} entries · two framework replacements · {INSTALL_ID} · 9 extensions · 49 callbacks · 55 URL queries")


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
        print("  All files except JerkTok.framework and 10 install-ID plists match Build 4 byte for byte")
    else:
        archive_check(file,out,deep=True)
    print("  IPA SHA-256",checksum)
