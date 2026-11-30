#!/usr/bin/env python3
"""Read-only fail-closed source/deb gates for IconSizeEx; reports belong outside the source tree."""
import argparse
import hashlib
import io
import json
import os
from pathlib import Path, PurePosixPath
import plistlib
import re
import struct
import subprocess
import sys
import tarfile

PACKAGE = 'com.zuotian.iconsizeex'
VERSION = '0.0.1'
ARCH = 'iphoneos-arm64e'
DYLIB = 'Library/MobileSubstrate/DynamicLibraries/IconSizeEx.dylib'
FILTER = 'Library/MobileSubstrate/DynamicLibraries/IconSizeEx.plist'
FILES = ['Sources/ISERuntime.m', 'Sources/ISEPreferences.m',
         'Sources/ISESettings.m', 'Sources/ISERegistration.m']
FILTER_VALUE = {'Filter': {'Bundles': ['com.tencent.xin']}}
# Evidence targets (WeChat 8.0.78 on-device capture) must be the only hooked classes.
TARGETS = ['MMTabBarItemView', 'MMMenuItemView', 'MMTableViewCell']
BANNED = re.compile(r'tao' + r'xi|com\.tao' + r'xi|example\.com|关于' + r'我们|Si' + r'leo|(?<![A-Za-z])T' + r'G(?![A-Za-z])|(?<![A-Za-z])Q' + r'Q(?![A-Za-z])', re.I)
DIAGNOSTIC = re.compile(r'\b(?:NSLog|os_log|printf|fprintf|puts|NSLogv)\s*\(')
PRIVACY = re.compile(r'object_getClassName|keyWindow|connectedScenes|allWindows|NSURLSession|NSURLConnection|writeToFile:|NSUserDefaults')


def need(ok, message):
    if not ok:
        raise ValueError(message)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def text_check(name, data, privacy=False, runtime=False):
    text = data.decode('utf-8')
    need(not BANNED.search(text), 'forbidden content: ' + name)
    if privacy:
        # Only shipped sources are scanned for privacy APIs; the audit scripts necessarily
        # name the same tokens in their deny lists.
        need(not PRIVACY.search(text), 'forbidden privacy/api usage: ' + name)
    if runtime:
        need(not DIAGNOSTIC.search(text), 'runtime logging: ' + name)
    return text


def fields(data):
    result = {}
    for line in data.decode('utf-8').splitlines():
        need(':' in line, 'invalid control line')
        key, value = line.split(':', 1)
        need(key not in result, 'duplicate control field: ' + key)
        result[key] = value.strip()
    for key, value in {'Package': PACKAGE, 'Version': VERSION,
                       'Architecture': ARCH, 'Author': 'ZuoTian',
                       'Maintainer': 'ZuoTian', 'Depends': 'mobilesubstrate'}.items():
        need(result.get(key) == value, 'control mismatch: ' + key)
    text_check('control', data)
    return result


def source(root):
    required = set(FILES + ['Sources/ISE.h', 'Makefile', 'control',
        'IconSizeEx.plist', '.github/workflows/build.yml', 'scripts/preflight.py',
        'scripts/test_model.py'])
    actual = {}
    for base, dirs, names in os.walk(root):
        for name in dirs + names:
            p = Path(base) / name
            need(not p.is_symlink(), 'source symlink: ' + str(p))
            if p.is_dir():
                continue
            relative = p.relative_to(root).as_posix()
            optional = relative in {'README.md'} or re.fullmatch(r'scripts/test_[A-Za-z0-9_]+\.py', relative)
            need(relative in required or optional, 'unexpected source file: ' + relative)
            data = p.read_bytes()
            actual[relative] = digest(data)
            if relative.endswith('.plist'):
                text_check(relative, plistlib.dumps(plistlib.loads(data)))
            elif not relative.endswith('.png'):
                shipped = relative.startswith('Sources/') or relative == 'control'
                text_check(relative, data, shipped, relative.startswith('Sources/'))
    need(required <= actual.keys(), 'missing source files: ' + ', '.join(sorted(required - actual.keys())))
    control = fields((root / 'control').read_bytes())
    need('Installed-Size' not in control, 'source hardcodes Installed-Size')
    need(plistlib.loads((root / 'IconSizeEx.plist').read_bytes()) == FILTER_VALUE, 'WeChat-only filter required')
    make = (root / 'Makefile').read_text()
    checks = {'TARGET': 'iphone:clang:16.5:15.0', 'ARCHS': 'arm64 arm64e',
              'THEOS_PACKAGE_SCHEME': 'roothide', 'TWEAK_NAME': 'IconSizeEx',
              'IconSizeEx_FILES': ' '.join(FILES),
              'IconSizeEx_CFLAGS': '-fobjc-arc -Wall -Wextra -Werror',
              'IconSizeEx_FRAMEWORKS': 'UIKit Foundation QuartzCore',
              'IconSizeEx_LIBRARIES': 'substrate'}
    for key, value in checks.items():
        matches = re.findall(r'^' + re.escape(key) + r'\s*:?=\s*(.*)$', make, re.M)
        need(matches == [value], 'Makefile mismatch: ' + key)
    runtime = (root / 'Sources/ISERuntime.m').read_text()
    installed = re.findall(r'ISE_INSTALL\("([^"]+)"', runtime)
    need(set(installed) == set(TARGETS) and len(installed) == 3, 'hook targets mismatch: ' + str(installed))
    prefs = (root / 'Sources/ISEPreferences.m').read_text()
    for key in ('bottomPercent', 'menuPercent', 'globalPercent'):
        need('@"' + key + '": @100' in prefs, 'missing preference default: ' + key)
    return {'source': str(root), 'files_sha256': actual, 'compiled_sources': FILES,
            'evidence_targets': TARGETS, 'source_audit': 'PASS'}


def tar_members(blob, expected):
    output, seen = {}, set()
    ancestors = {'.'}
    for path in expected:
        ancestors.update(str(p) for p in PurePosixPath(path).parents)
    with tarfile.open(fileobj=io.BytesIO(blob), mode='r:') as archive:
        for member in archive:
            raw = member.name
            name = raw[2:] if raw.startswith('./') else raw
            name = name.rstrip('/') or '.'
            need(not raw.startswith('/') and '..' not in PurePosixPath(raw).parts, 'unsafe tar path: ' + raw)
            need(name not in seen, 'duplicate tar member: ' + name)
            seen.add(name)
            need(member.uid == member.gid == 0, 'non-root archive ownership: ' + name)
            need(not member.mode & 0o7022, 'unsafe archive mode: ' + name)
            if member.isdir():
                need(name in ancestors, 'unexpected package directory: ' + name)
                continue
            need(member.isfile() and name in expected, 'unexpected package member: ' + name)
            output[name] = archive.extractfile(member).read()
    need(set(output) == expected, 'package file set mismatch: ' + str(set(output) ^ expected))
    return output


def macho(data):
    need(len(data) > 8, 'empty Mach-O')
    magic, count = struct.unpack_from('>II', data)
    need(magic in (0xcafebabe, 0xcafebabf) and count == 2, 'require universal arm64 + arm64e dylib')
    archs = []
    for index in range(count):
        if magic == 0xcafebabe:
            cpu, sub, offset, size, _ = struct.unpack_from('>IIIII', data, 8 + 20 * index)
        else:
            cpu, sub, offset, size, _, _ = struct.unpack_from('>IIQQII', data, 8 + 32 * index)
        need(offset + size <= len(data) and size >= 32, 'invalid Mach-O slice bounds')
        header = struct.unpack_from('<IIIIIIII', data, offset)
        need(header[0] == 0xfeedfacf and header[1] == cpu and header[2] == sub and header[3] == 6, 'not a matching 64-bit dylib slice')
        need(cpu == 0x0100000c and sub & 0xffffff in (0, 2), 'unexpected CPU subtype')
        archs.append('arm64e' if sub & 0xffffff == 2 else 'arm64')
    need(set(archs) == {'arm64', 'arm64e'}, 'missing expected Mach-O slice')
    return archs


def deb(path, source_root):
    source_report = source(source_root)
    data = path.read_bytes()
    need(data.startswith(b'!<arch>\n'), 'invalid deb archive')
    pos, members = 8, []
    while pos < len(data):
        header = data[pos:pos + 60]
        need(len(header) == 60 and header[58:] == b'`\n', 'invalid ar header')
        name = header[:16].decode('ascii').strip().rstrip('/')
        size = int(header[48:58])
        need(pos + 60 + size <= len(data), 'truncated ar member')
        members.append(name)
        if name == 'debian-binary':
            need(data[pos + 60:pos + 60 + size] == b'2.0\n', 'unsupported deb format')
        pos += 60 + size + size % 2
    need(len(members) == 3 and members[0] == 'debian-binary' and
         re.fullmatch(r'control\.tar\.(gz|xz|zst|bz2|lzma)', members[1]) and
         re.fullmatch(r'data\.tar\.(gz|xz|zst|bz2|lzma)', members[2]), 'unexpected ar members')
    need(path.name == PACKAGE + '_' + VERSION + '_' + ARCH + '.deb', 'unexpected deb filename')
    def unpack(flag):
        return subprocess.check_output(['dpkg-deb', flag, str(path)])
    control_blob = unpack('--ctrl-tarfile')
    with tarfile.open(fileobj=io.BytesIO(control_blob), mode='r:') as archive:
        control_files = {m.name.removeprefix('./') for m in archive if m.isfile()}
    need(control_files <= {'control', 'md5sums'} and 'control' in control_files, 'control scripts or unexpected metadata')
    control = tar_members(control_blob, control_files)
    fields(control['control'])
    payload = tar_members(unpack('--fsys-tarfile'), {DYLIB, FILTER})
    need(plistlib.loads(payload[FILTER]) == FILTER_VALUE, 'package injection filter mismatch')
    archs = macho(payload[DYLIB])
    return {'deb': path.name, 'sha256': digest(data), 'package': PACKAGE,
            'version': VERSION, 'architecture': ARCH, 'mach_o_archs': archs,
            'payload_sha256': {k: digest(v) for k, v in payload.items()},
            'source_files_sha256': source_report['files_sha256'],
            'evidence_targets': TARGETS, 'package_audit': 'PASS'}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument('--deb', type=Path)
    parser.add_argument('--output', type=Path)
    args = parser.parse_args()
    root = args.source.resolve()
    if args.output:
        need(not args.output.resolve().is_relative_to(root), 'report must be outside source tree')
    result = deb(args.deb.resolve(), root) if args.deb else source(root)
    text = json.dumps(result, ensure_ascii=False, indent=2, sort_keys=True) + '\n'
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(text)
    print(text, end='')


if __name__ == '__main__':
    try:
        main()
    except (ValueError, OSError, KeyError, struct.error, subprocess.CalledProcessError) as error:
        print('PREFLIGHT FAILED: ' + str(error), file=sys.stderr)
        sys.exit(1)
