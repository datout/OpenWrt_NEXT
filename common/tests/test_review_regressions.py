#!/usr/bin/env python3
"""Offline regression tests for asset integrity, sync and workflow policy."""
import hashlib
import importlib.util
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import tarfile
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('download_assets', ROOT / 'common/custom/download_assets.py')
assets = importlib.util.module_from_spec(spec)
spec.loader.exec_module(assets)


class AssetTests(unittest.TestCase):
    def test_architectures(self):
        for arch, flags, expected in [
            ('mipsel', 'CONFIG_SOFT_FLOAT=y', 'linux_mipsle_softfloat'),
            ('mips64el', 'CONFIG_64BIT=y\nCONFIG_SOFT_FLOAT=y', 'linux_mips64le_softfloat'),
            ('mips', 'CONFIG_64BIT=y\nCONFIG_SOFT_FLOAT=y', 'linux_mips64_softfloat'),
            ('x86_64', '', 'linux_amd64'), ('aarch64', '', 'linux_arm64'),
            ('arm', 'CONFIG_ARM_V8=y', 'linux_armv7'),
        ]:
            with self.subTest(arch=arch):
                self.assertEqual(assets.adguard_arch('CONFIG_ARCH="' + arch + '"\n' + flags), expected)

    def metadata(self, repo, name, data):
        return {'tag_name': 'fixture', 'assets': [{'name': name, 'digest': 'sha256:' + hashlib.sha256(data).hexdigest(),
                'browser_download_url': 'https://github.com/' + repo + '/releases/download/fixture/' + name}]}

    def test_digest_mismatch_rejected(self):
        meta = self.metadata('owner/repo', 'core', b'original')
        with patch.object(assets, 'fetch', return_value=b'changed'):
            with self.assertRaisesRegex(ValueError, 'SHA256 mismatch'):
                assets.verified_asset(meta, 'owner/repo', 'core')

    def test_missing_digest_rejected(self):
        meta = self.metadata('owner/repo', 'core', b'original')
        meta['assets'][0]['digest'] = None
        with self.assertRaisesRegex(ValueError, 'full SHA256'):
            assets.verified_asset(meta, 'owner/repo', 'core')

    def test_adguard_install(self):
        binary = b'\x7fELF' + b'fixture-core'
        buf = io.BytesIO()
        with tarfile.open(fileobj=buf, mode='w:gz') as archive:
            entry = tarfile.TarInfo('AdGuardHome/AdGuardHome')
            entry.size = len(binary)
            archive.addfile(entry, io.BytesIO(binary))
        blob = buf.getvalue()
        meta = self.metadata('AdguardTeam/AdGuardHome', 'AdGuardHome_linux_amd64.tar.gz', blob)
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            with patch.object(assets, 'release_metadata', return_value=meta), patch.object(assets, 'fetch', return_value=blob):
                assets.install('adguard', home, 'CONFIG_ARCH="x86_64"')
            self.assertEqual((home / 'files/usr/bin/AdGuardHome').read_bytes(), binary)
            self.assertTrue((home / 'LICENSES/doc/adguard-assets.json').is_file())

    def test_geodata_error_preserves_existing_pair(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            dest = home / 'files/usr/share/v2ray'
            dest.mkdir(parents=True)
            for name in ('geoip.dat', 'geosite.dat'):
                (dest / name).write_bytes(b'old')
            with patch.object(assets, 'release_metadata', return_value={'tag_name': 'fixture'}), \
                 patch.object(assets, 'verified_asset', side_effect=[(b'\x0a' + b'd' * 2048, 'digest'), ValueError('second download failed')]):
                with self.assertRaisesRegex(ValueError, 'second download'):
                    assets.install('geodata', home, '')
            for name in ('geoip.dat', 'geosite.dat'):
                self.assertEqual((dest / name).read_bytes(), b'old')

    def test_error_page_not_installed(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            with patch.object(assets, 'release_metadata', return_value={'tag_name': 'fixture'}), \
                 patch.object(assets, 'verified_asset', return_value=(b'<html>' + b'e' * 2048, 'digest')):
                with self.assertRaisesRegex(ValueError, 'Invalid GeoData'):
                    assets.install('geodata', home, '')
            self.assertFalse((home / 'files/usr/share/v2ray/geoip.dat').exists())


class SyncTests(unittest.TestCase):
    def test_committed_and_uncommitted_deletions_and_upstream_additions(self):
        bash = os.environ.get('BASH_BIN') or shutil.which('bash')
        if not bash:
            self.skipTest('Bash unavailable')
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            env = os.environ.copy()
            env.update(GIT_CONFIG_COUNT='1', GIT_CONFIG_KEY_0='core.autocrlf', GIT_CONFIG_VALUE_0='false')
            def git(*args, cwd=None):
                return subprocess.run(['git', *map(str, args)], cwd=cwd or base, env=env, check=True,
                                      capture_output=True, text=True, encoding='utf-8').stdout.strip()
            upstream = base / 'upstream.git'
            remote = base / 'fork.git'
            work = base / 'upstream-work'
            fork = base / 'fork-work'
            git('init', '--bare', upstream)
            git('init', '--bare', remote)
            git('init', '-b', 'main', work)
            def identity(where):
                git('config', 'user.name', 'review-test', cwd=where)
                git('config', 'user.email', 'review@example.invalid', cwd=where)
            identity(work)
            seed = work / 'build/Lede/seed'
            seed.mkdir(parents=True)
            for name in ('keep', 'committed-delete', 'worktree-delete'):
                (seed / name).write_text('old\n', encoding='utf-8')
            (work / 'common').mkdir()
            (work / 'common/framework').write_text('v1\n', encoding='utf-8')
            git('add', '.', cwd=work)
            git('commit', '-m', 'initial', cwd=work)
            git('remote', 'add', 'origin', upstream, cwd=work)
            git('push', 'origin', 'main', cwd=work)
            git('symbolic-ref', 'HEAD', 'refs/heads/main', cwd=upstream)
            git('clone', upstream, fork)
            identity(fork)
            git('remote', 'set-url', 'origin', remote, cwd=fork)
            git('rm', 'build/Lede/seed/committed-delete', cwd=fork)
            git('commit', '-m', 'user deletion', cwd=fork)
            git('push', 'origin', 'main', cwd=fork)
            (seed / 'upstream-new').write_text('new\n', encoding='utf-8')
            (work / 'common/framework').write_text('v2\n', encoding='utf-8')
            git('add', '.', cwd=work)
            git('commit', '-m', 'upstream addition', cwd=work)
            git('push', 'origin', 'main', cwd=work)
            (fork / 'build/Lede/seed/worktree-delete').unlink()
            runtime = (base / 'runtime').as_posix()
            if os.name == 'nt':
                runtime = subprocess.check_output([bash, '-c', 'cygpath -u "$1"', '_', runtime], text=True).strip()
            env.update(UPSTREAM_URL=upstream.as_posix(), UPSTREAM_BRANCH='main', DEFAULT_BRANCH='main', RUNNER_TEMP=runtime)
            result = subprocess.run([bash, (ROOT / 'common/sync-upstream.sh').as_posix()], cwd=fork, env=env,
                                    capture_output=True, text=True, encoding='utf-8', errors='replace')
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertFalse((fork / 'build/Lede/seed/committed-delete').exists())
            self.assertFalse((fork / 'build/Lede/seed/worktree-delete').exists())
            self.assertTrue((fork / 'build/Lede/seed/upstream-new').exists())
            self.assertTrue((fork / 'build/Lede/seed/keep').exists())
            self.assertEqual((fork / 'common/framework').read_text(), 'v2\n')


if __name__ == '__main__':
    unittest.main(verbosity=2)
