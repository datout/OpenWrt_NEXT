#!/usr/bin/env python3
"""Fetch optional firmware assets atomically, using release metadata digests."""
import argparse
import hashlib
import io
import json
import os
from pathlib import Path
import re
import tarfile
import tempfile
import time
import urllib.error
import urllib.request


def fetch(url, limit=128 * 1024 * 1024):
    if not url.startswith(('https://api.github.com/', 'https://github.com/')):
        raise ValueError('Unexpected asset URL: ' + url)
    for attempt in range(3):
        try:
            req = urllib.request.Request(url, headers={'User-Agent': 'Openwrt-Auto'})
            with urllib.request.urlopen(req, timeout=30) as response:
                data = response.read(limit + 1)
            if not data or len(data) > limit:
                raise ValueError('Empty or oversized asset: ' + url)
            return data
        except (OSError, urllib.error.URLError):
            if attempt == 2:
                raise
            time.sleep(attempt + 1)
    raise RuntimeError('Download failed')


def release_metadata(repo, cache=None):
    try:
        data = json.loads(fetch('https://api.github.com/repos/' + repo + '/releases/latest', 4 * 1024 * 1024))
    except (OSError, ValueError):
        if cache is None:
            raise
        data = json.loads(Path(cache).read_text(encoding='utf-8'))
        print('Release API unavailable; using checked-in AdGuardHome metadata')
    if not isinstance(data.get('tag_name'), str) or not isinstance(data.get('assets'), list):
        raise ValueError('Invalid release metadata')
    return data


def verified_asset(metadata, repo, name):
    asset = next((a for a in metadata['assets'] if a.get('name') == name), None)
    if asset is None:
        raise ValueError('Release does not provide ' + name)
    digest = asset.get('digest') or ''
    if not re.fullmatch(r'sha256:[0-9a-fA-F]{64}', digest):
        raise ValueError('Asset has no full SHA256 digest: ' + name)
    url = asset.get('browser_download_url', '')
    if not url.startswith('https://github.com/' + repo + '/releases/download/'):
        raise ValueError('Unexpected release asset origin')
    data = fetch(url)
    expected = digest.split(':', 1)[1].lower()
    if hashlib.sha256(data).hexdigest() != expected:
        raise ValueError('Asset SHA256 mismatch: ' + name)
    return data, expected


def adguard_arch(config):
    def enabled(symbol):
        return re.search(r'^' + re.escape(symbol) + r'=y$', config, re.M) is not None
    match = re.search(r'^CONFIG_ARCH="([^"]+)"$', config, re.M)
    arch = match.group(1) if match else ''
    simple = {'x86_64': 'amd64', 'i386': '386', 'aarch64': 'arm64', 'riscv64': 'riscv64'}
    if arch in simple:
        return 'linux_' + simple[arch]
    if arch == 'arm':
        # A 32-bit ARM userspace must receive a 32-bit binary, even on ARMv8.
        if enabled('CONFIG_arm_v7') or enabled('CONFIG_CPU_V7') or enabled('CONFIG_ARM_V8'):
            return 'linux_armv7'
        return 'linux_armv6' if enabled('CONFIG_VFP') else 'linux_armv5'
    if arch in ('mips', 'mipsel', 'mips64', 'mips64el'):
        bits = '64' if arch.startswith('mips64') or enabled('CONFIG_64BIT') else ''
        endian = 'le' if arch.endswith('el') else ''
        suffix = '_softfloat' if enabled('CONFIG_SOFT_FLOAT') else ''
        return 'linux_mips' + bits + endian + suffix
    if arch == 'riscv' and enabled('CONFIG_64BIT'):
        return 'linux_riscv64'
    raise ValueError('Unsupported AdGuardHome architecture: ' + arch)


def atomic_write(path, data, mode=0o644):
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix='.' + path.name, dir=path.parent)
    try:
        with os.fdopen(fd, 'wb') as stream:
            stream.write(data)
        os.chmod(tmp, mode)
        os.replace(tmp, path)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)


def install(kind, home, config, cache=None):
    records = []
    if kind == 'adguard':
        repo = 'AdguardTeam/AdGuardHome'
        meta = release_metadata(repo, cache)
        name = 'AdGuardHome_' + adguard_arch(config) + '.tar.gz'
        data, digest = verified_asset(meta, repo, name)
        with tarfile.open(fileobj=io.BytesIO(data), mode='r:gz') as archive:
            member = archive.getmember('AdGuardHome/AdGuardHome')
            if not member.isfile() or member.size > 128 * 1024 * 1024:
                raise ValueError('Invalid AdGuardHome archive member')
            stream = archive.extractfile(member)
            binary = stream.read() if stream is not None else b''
        if not binary.startswith(b'\x7fELF'):
            raise ValueError('AdGuardHome core is not an ELF binary')
        atomic_write(home / 'files/usr/bin/AdGuardHome', binary, 0o755)
        records.append({'name': name, 'tag': meta['tag_name'], 'sha256': digest})
    else:
        repo = 'Loyalsoldier/v2ray-rules-dat'
        meta = release_metadata(repo)
        # Validate both before installing either, so a failed second download
        # cannot leave a half-updated pair in the firmware overlay.
        pending = []
        for name in ('geoip.dat', 'geosite.dat'):
            data, digest = verified_asset(meta, repo, name)
            if len(data) < 1024 or data.lstrip().startswith((b'<', b'{', b'[')):
                raise ValueError('Invalid GeoData response: ' + name)
            pending.append((name, data))
            records.append({'name': name, 'tag': meta['tag_name'], 'sha256': digest})
        for name, data in pending:
            atomic_write(home / 'files/usr/share/v2ray' / name, data)
        xray = home / 'files/usr/share/xray'
        xray.mkdir(parents=True, exist_ok=True)
        for name, _ in pending:
            dest = xray / name
            if dest.is_symlink() or dest.is_file():
                dest.unlink()
            dest.symlink_to('../v2ray/' + name)
    record = home / 'LICENSES/doc' / (kind + '-assets.json')
    atomic_write(record, (json.dumps(records, indent=2) + '\n').encode('utf-8'))
    print('Verified firmware assets: ' + ', '.join(r['name'] for r in records))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('kind', choices=['adguard', 'geodata'])
    parser.add_argument('--home', type=Path, required=True)
    parser.add_argument('--cache', type=Path)
    args = parser.parse_args()
    try:
        install(args.kind, args.home, (args.home / '.config').read_text(encoding='utf-8'), args.cache)
    except (OSError, ValueError, tarfile.TarError, KeyError) as error:
        raise SystemExit('Firmware asset download failed: ' + str(error))
