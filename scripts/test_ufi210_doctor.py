#!/usr/bin/env python3
"""ufi210-doctor 的行为测试。

测试直接执行生产脚本（patches/rootfs/usr/sbin/ufi210-doctor），
不复制其中任何检查逻辑，因此改动脚本才会让测试结果变化。
"""
import os
import re
import subprocess
import unittest
from pathlib import Path

PROJECT_ROOT = Path(__file__).resolve().parent.parent
DOCTOR = PROJECT_ROOT / "patches/rootfs/usr/sbin/ufi210-doctor"
BUILD = PROJECT_ROOT / "scripts/build_debian_cache.sh"
VERIFY = PROJECT_ROOT / "scripts/verify_debian_cache.sh"


def run_doctor(*args: str) -> subprocess.CompletedProcess:
    return subprocess.run(
        [str(DOCTOR), *args],
        capture_output=True,
        text=True,
        timeout=120,
        check=False,
    )


class Ufi210DoctorTests(unittest.TestCase):
    def test_script_is_executable_posix_shell(self) -> None:
        self.assertTrue(DOCTOR.is_file(), "ufi210-doctor 必须存在")
        self.assertTrue(os.access(DOCTOR, os.X_OK), "ufi210-doctor 必须可执行")
        self.assertTrue(
            DOCTOR.read_text(encoding="utf-8").startswith("#!/bin/sh"),
            "必须使用 POSIX sh shebang",
        )

    def test_shell_syntax(self) -> None:
        result = subprocess.run(
            ["sh", "-n", str(DOCTOR)], capture_output=True, text=True, check=False
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_help_mode_exits_zero(self) -> None:
        result = run_doctor("--help")
        self.assertEqual(result.returncode, 0)
        self.assertIn("用法", result.stdout)

    def test_unknown_option_exits_two(self) -> None:
        result = run_doctor("--nonsense")
        self.assertEqual(result.returncode, 2)

    def test_summary_counts_match_emitted_lines(self) -> None:
        """SUMMARY 的 fail/warn 计数必须与真实输出的行数一致。"""
        result = run_doctor()
        fails = len(re.findall(r"(?m)^FAIL  ", result.stdout))
        warns = len(re.findall(r"(?m)^WARN  ", result.stdout))
        summary = re.search(r"(?m)^SUMMARY  fail=(\d+) warn=(\d+)$", result.stdout)
        self.assertIsNotNone(summary, f"缺少 SUMMARY 行：\n{result.stdout}")
        self.assertEqual(int(summary.group(1)), fails)
        self.assertEqual(int(summary.group(2)), warns)
        # 退出码必须与是否存在 FAIL 一致
        self.assertEqual(result.returncode, 1 if fails else 0)

    def test_quiet_mode_suppresses_pass_lines(self) -> None:
        result = run_doctor("--quiet")
        self.assertNotRegex(result.stdout, r"(?m)^PASS  ")
        self.assertRegex(result.stdout, r"(?m)^SUMMARY  fail=\d+ warn=\d+$")

    def test_covers_all_required_checks(self) -> None:
        text = DOCTOR.read_text(encoding="utf-8")
        for marker in (
            "/opt/mm120",
            "CPUUsageNSec",
            "mmcli -L",
            "/dev/wwan0qmi0",
            "Failed to prepare RX DMA buffer",
            "Modem Initiated Reset",
            "remoteproc",
        ):
            self.assertIn(marker, text, f"缺少检查项：{marker}")

    def test_installed_by_build_and_verified(self) -> None:
        build = BUILD.read_text(encoding="utf-8")
        verify = VERIFY.read_text(encoding="utf-8")
        self.assertIn(
            'install -m 0755 "$MODEM_DOCTOR_SCRIPT" "$ROOTFS/usr/sbin/ufi210-doctor"',
            build,
        )
        self.assertIn("modem_doctor_script_sha256", build)
        self.assertIn("modem_doctor_script_sha256", verify)
        self.assertIn("./usr/sbin/ufi210-doctor \\", verify)


if __name__ == "__main__":
    unittest.main()
