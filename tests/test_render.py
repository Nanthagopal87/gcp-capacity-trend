"""Self-test for the render scripts. Run: python -m unittest discover -s tests -v

Checks that render.py fills every placeholder, refuses unfilled configs, writes LF-only files,
and (when bash / PowerShell are available) that render.sh and render.ps1 produce identical output.
Standard library only; nothing touches BigQuery.
"""
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TEST_VALUES = {
    "BILLING_TABLE": "demo-billing.billing_export.gcp_billing_export_resource_v1_TEST",
    "TARGET_DATASET": "demo-target.capacity",
    "TIMEZONE": "Asia/Kolkata",
}


def make_workdir() -> Path:
    """Copy the scripts, sql/ and a filled test config into a temp folder."""
    tmp = Path(tempfile.mkdtemp(prefix="gct-"))
    for name in ("render.py", "render.sh", "render.ps1", "config.example.env"):
        shutil.copy(ROOT / name, tmp / name)
    shutil.copytree(ROOT / "sql", tmp / "sql")
    lines = []
    for line in (ROOT / "config.example.env").read_text(encoding="utf-8").splitlines():
        key = line.split("=", 1)[0].strip()
        lines.append(f"{key}={TEST_VALUES[key]}" if key in TEST_VALUES and "=" in line else line)
    (tmp / "config.env").write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
    return tmp


def outputs(folder: Path) -> dict:
    return {p.name: p.read_bytes() for p in sorted((folder / "out").glob("*.sql"))}


class RenderTest(unittest.TestCase):
    def setUp(self):
        self.work = make_workdir()

    def tearDown(self):
        shutil.rmtree(self.work, ignore_errors=True)

    def run_py(self, *args):
        return subprocess.run([sys.executable, "render.py", *args], cwd=self.work,
                              capture_output=True, text=True)

    def test_python_renders_everything(self):
        result = self.run_py()
        self.assertEqual(result.returncode, 0, result.stderr)
        out = outputs(self.work)
        self.assertEqual(set(out), {p.name for p in (ROOT / "sql").glob("*.sql")})
        for name, data in out.items():
            text = data.decode("utf-8")
            self.assertNotRegex(text, r"\$\{[A-Z0-9_]+\}", f"{name}: placeholder left")
            self.assertNotIn(b"\r\n", data, f"{name}: CRLF line endings")
        self.assertIn("'Asia/Kolkata'", out["01_fn_capacity_hourly.sql"].decode())

    def test_unfilled_config_is_refused(self):
        result = self.run_py("config.example.env")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("BILLING_TABLE", result.stderr)

    def test_every_placeholder_is_in_example_config(self):
        keys = {l.split("=", 1)[0].strip()
                for l in (ROOT / "config.example.env").read_text(encoding="utf-8").splitlines()
                if l.strip() and not l.lstrip().startswith("#")}
        used = set()
        for sql in (ROOT / "sql").glob("*.sql"):
            used |= set(re.findall(r"\$\{([A-Z0-9_]+)\}", sql.read_text(encoding="utf-8")))
        self.assertEqual(used - keys, set(), "placeholders missing from config.example.env")

    def test_shell_and_powershell_match_python(self):
        self.assertEqual(self.run_py().returncode, 0)
        reference = outputs(self.work)
        runners = []
        if shutil.which("bash"):
            runners.append(("render.sh", ["bash", "render.sh"]))
        ps = shutil.which("pwsh") or shutil.which("powershell")
        if ps:
            runners.append(("render.ps1", [ps, "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "render.ps1"]))
        if not runners:
            self.skipTest("neither bash nor PowerShell available")
        for label, cmd in runners:
            shutil.rmtree(self.work / "out")
            result = subprocess.run(cmd, cwd=self.work, capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, f"{label}: {result.stderr}")
            self.assertEqual(outputs(self.work), reference, f"{label} output differs from render.py")


if __name__ == "__main__":
    unittest.main()
