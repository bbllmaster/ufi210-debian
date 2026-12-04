#!/usr/bin/env python3
"""jz04 侧载 ModemManager 1.20.4 的构建项测试。

两条主线：
1. 真实执行 scripts/install_modem_mm120.sh，用本地构造的 stub deb 走完
   「哈希校验 → 解包到 /opt/mm120 → 装 drop-in」整条路径；
2. 校验开关只在 jz04 打开、build/verify 的接线不会被绕过。
"""
import hashlib
import os
import shutil
import struct
import subprocess
import tempfile
import unittest
from pathlib import Path

PROJECT_ROOT = Path(__file__).resolve().parent.parent
INSTALLER = PROJECT_ROOT / "scripts/install_modem_mm120.sh"
BUILD = PROJECT_ROOT / "scripts/build_debian_cache.sh"
VERIFY = PROJECT_ROOT / "scripts/verify_debian_cache.sh"
DROPIN = PROJECT_ROOT / "patches/modem-mm120/zzz-ufi210-mm120.conf"
JZ04_CONF = PROJECT_ROOT / "targets/jz04_v21.conf"


def conf_value(path: Path, key: str) -> str:
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line.startswith(f"{key}="):
            value = line.split("=", 1)[1].strip()
            return value.strip('"')
    return ""


def arm_elf32_header() -> bytes:
    """最小的 ELF32 LSB / ARM 头，仅用于 file(1) 识别。"""
    ident = b"\x7fELF" + bytes([1, 1, 1, 0]) + b"\x00" * 8  # 32-bit, LSB, v1
    header = ident + struct.pack(
        "<HHIIIIIHHHHHH",
        2,      # e_type = ET_EXEC
        0x28,   # e_machine = EM_ARM
        1,      # e_version
        0,      # e_entry
        0,      # e_phoff
        0,      # e_shoff
        0,      # e_flags
        52,     # e_ehsize
        0, 0, 0, 0, 0,
    )
    return header


def build_stub_deb(dest: Path) -> None:
    staging = dest / "staging"
    (staging / "usr/sbin").mkdir(parents=True)
    (staging / "DEBIAN").mkdir(parents=True)
    binary = staging / "usr/sbin/ModemManager"
    binary.write_bytes(arm_elf32_header())
    binary.chmod(0o755)
    (staging / "DEBIAN/control").write_text(
        "Package: modemmanager\nVersion: 1.20.4-1\nArchitecture: armhf\n"
        "Maintainer: test <test@example.com>\nDescription: stub for tests\n",
        encoding="utf-8",
    )
    subprocess.run(
        ["dpkg-deb", "--root-owner-group", "-b", str(staging), str(dest / "stub.deb")],
        check=True,
        capture_output=True,
    )


class ModemManager120InstallTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = Path(tempfile.mkdtemp(prefix="mm120-"))
        self.addCleanup(shutil.rmtree, self.tmp, True)
        self.rootfs = self.tmp / "rootfs"
        self.rootfs.mkdir()
        self.cache = self.tmp / "cache"
        self.cache.mkdir()

    def _seed_deb(self) -> Path:
        build_stub_deb(self.tmp)
        deb = self.cache / "modemmanager_1.20.4-1_armhf.deb"
        shutil.copy(self.tmp / "stub.deb", deb)
        return deb

    def test_installs_opt_mm120_and_dropin(self) -> None:
        deb = self._seed_deb()
        digest = hashlib.sha256(deb.read_bytes()).hexdigest()
        result = subprocess.run(
            [
                "bash", str(INSTALLER), str(self.rootfs), str(self.cache),
                "https://example.invalid/modemmanager_1.20.4-1_armhf.deb",
                digest, str(DROPIN),
            ],
            capture_output=True, text=True, check=False,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        installed = self.rootfs / "opt/mm120/usr/sbin/ModemManager"
        self.assertTrue(installed.is_file(), "未解包到 /opt/mm120")
        self.assertTrue(os.access(installed, os.X_OK), "ModemManager 未保留可执行位")
        dropin = (
            self.rootfs
            / "etc/systemd/system/ModemManager.service.d/zzz-ufi210-mm120.conf"
        )
        self.assertTrue(dropin.is_file(), "未安装 drop-in")
        self.assertIn("ExecStart=/opt/mm120/usr/sbin/ModemManager", dropin.read_text())

    def test_rejects_wrong_sha256_and_leaves_no_partial_root(self) -> None:
        self._seed_deb()
        result = subprocess.run(
            [
                "bash", str(INSTALLER), str(self.rootfs), str(self.cache),
                "https://example.invalid/modemmanager_1.20.4-1_armhf.deb",
                "0" * 64, str(DROPIN),
            ],
            capture_output=True, text=True, check=False,
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("校验失败", result.stderr)
        self.assertFalse((self.rootfs / "opt/mm120/usr/sbin/ModemManager").exists())

    def test_rejects_non_arm_binary(self) -> None:
        # 换一个 x86-64 ELF 头以外的普通文件，file(1) 应判定不是 ARM ELF
        bad = self.tmp / "baddeb"
        (bad / "usr/sbin").mkdir(parents=True)
        (bad / "DEBIAN").mkdir(parents=True)
        (bad / "usr/sbin/ModemManager").write_bytes(b"not an elf")
        (bad / "usr/sbin/ModemManager").chmod(0o755)
        (bad / "DEBIAN/control").write_text(
            "Package: modemmanager\nVersion: 1.20.4-1\nArchitecture: armhf\n"
            "Maintainer: test <t@example.com>\nDescription: stub\n",
            encoding="utf-8",
        )
        subprocess.run(
            ["dpkg-deb", "--root-owner-group", "-b", str(bad), str(self.tmp / "bad.deb")],
            check=True, capture_output=True,
        )
        deb = self.cache / "modemmanager_1.20.4-1_armhf.deb"
        shutil.copy(self.tmp / "bad.deb", deb)
        digest = hashlib.sha256(deb.read_bytes()).hexdigest()
        result = subprocess.run(
            [
                "bash", str(INSTALLER), str(self.rootfs), str(self.cache),
                "https://example.invalid/modemmanager_1.20.4-1_armhf.deb",
                digest, str(DROPIN),
            ],
            capture_output=True, text=True, check=False,
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("不是 32 位 ARM ELF", result.stderr)


class ModemManager120WiringTests(unittest.TestCase):
    def test_only_jz04_enables_the_variant(self) -> None:
        self.assertEqual(conf_value(JZ04_CONF, "MODEM_MANAGER_VARIANT"), "mm120")
        for other in ("zu02-dw01", "ufi-1-wam-v1.13"):
            conf = PROJECT_ROOT / f"targets/{other}.conf"
            self.assertEqual(
                conf_value(conf, "MODEM_MANAGER_VARIANT"), "",
                f"{other} 不应该启用 mm120（只针对 jz04 的 2017 固件）",
            )

    def test_pinned_url_and_digest_shape(self) -> None:
        url = conf_value(JZ04_CONF, "MODEM_MANAGER_MM120_URL")
        digest = conf_value(JZ04_CONF, "MODEM_MANAGER_MM120_SHA256")
        self.assertTrue(url.endswith("modemmanager_1.20.4-1_armhf.deb"), url)
        self.assertRegex(digest, r"^[0-9a-f]{64}$")

    def test_build_calls_installer_only_for_mm120(self) -> None:
        build = BUILD.read_text(encoding="utf-8")
        guard = 'if [[ "$MODEM_MANAGER_VARIANT" == mm120 ]]; then'
        self.assertIn(guard, build)
        after = build.split(guard, 1)[1]
        self.assertIn('bash "$MODEM_MANAGER_INSTALL_SCRIPT"', after.split("fi", 1)[0])
        self.assertIn(
            'MODEM_MANAGER_INSTALL_SCRIPT="$PROJECT_ROOT/scripts/install_modem_mm120.sh"',
            build,
        )
        self.assertIn('grep -qx "modem_manager_variant=$MODEM_MANAGER_VARIANT"', build)
        self.assertIn("printf 'modem_manager_variant=%s\\n'", build)

    def test_verify_asserts_static_contract(self) -> None:
        verify = VERIFY.read_text(encoding="utf-8")
        for marker in (
            '[[ "${MODEM_MANAGER_VARIANT:-}" == mm120 ]]',
            "/opt/mm120/usr/sbin/ModemManager",
            "--test-plugin-dir=/opt/mm120/usr/lib/arm-linux-gnueabihf/ModemManager",
            "ExecStart=/usr/sbin/ModemManager",
            "排序更靠后的 drop-in",
        ):
            self.assertIn(marker, verify)

    def test_dropin_sorts_after_simadmin_override(self) -> None:
        name = DROPIN.name
        self.assertGreater(name, "zz-simadmin-debug.conf")
        self.assertGreater(name, "override.conf")
        text = DROPIN.read_text(encoding="utf-8")
        self.assertIn("ExecStart=/opt/mm120/usr/sbin/ModemManager", text)
        self.assertIn("--test-plugin-dir=", text)
        self.assertNotRegex(text, r"(?m)^\s*ExecStart=/usr/sbin/ModemManager")


if __name__ == "__main__":
    unittest.main()
