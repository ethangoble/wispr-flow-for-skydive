"""Run the interactive setup in a temporary checkout."""

import shutil
import subprocess
import tempfile
from pathlib import Path


def setup(answers, success=True):
    result = subprocess.run(
        ["bash", "setup.sh"],
        cwd=root,
        input="\n".join(answers) + "\n",
        text=True,
        capture_output=True,
        timeout=45,
    )
    assert (result.returncode == 0) == success, (result.stdout, result.stderr)


with tempfile.TemporaryDirectory() as folder:
    root = Path(folder)
    for name in ("setup.sh", "example.conf", "Makefile", "Sources", "CLI", ".build/skydive"):
        src = Path(name)
        dest = root / name
        dest.parent.mkdir(parents=True, exist_ok=True)
        if src.is_dir():
            shutil.copytree(src, dest)
        else:
            shutil.copy2(src, dest)

    config = root / "local.conf"
    setup(["", "", "n"])
    assert not config.exists()
    setup(["fn", "mouse4"], success=False)
    assert not config.exists()
    setup(["", "", "y"])
    assert config.read_bytes() == (root / "example.conf").read_bytes()

    before = "# custom bindings\n" + config.read_text()
    config.write_text(before)
    setup(["fn", "f18", "n"])
    setup(["fn", "fn", "y"], success=False)
    setup(["fn"])  # EOF before confirmation
    setup(["$(echo bad)"], success=False)
    assert config.read_text() == before

    setup(["fn", "f18", "y"])
    after = before.replace("dictate = command+shift+9", "dictate = f18").replace(
        "wispr = control+option", "wispr = fn"
    )
    assert config.read_text() == after
    setup(["", ""])
    assert config.read_text() == after

    config.write_text(after.replace("send = off", "send = mouse4"))
    setup(["fn", "f19", "y"])
    assert "send = mouse4" in config.read_text()

    config.write_text("unrecognized = preserve\n")
    setup(["", "", "y"], success=False)
    assert config.read_text() == "unrecognized = preserve\n"

    config.unlink()
    config.symlink_to(root / "example.conf")
    setup(["f18", "fn", "y"], success=False)
    assert config.is_symlink()

print("Setup tests passed.")
