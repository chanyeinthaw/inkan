#!/usr/bin/env python3
"""Writes packages/logins/src/suffixes.blood from the Public Suffix List. Run it now and then, or with the path of a list."""
import sys
import urllib.request
from pathlib import Path

URL = "https://publicsuffix.org/list/public_suffix_list.dat"
text = Path(sys.argv[1]).read_text() if len(sys.argv) > 1 else urllib.request.urlopen(URL).read().decode()
version = next(line for line in text.splitlines() if line.startswith("// VERSION: ")).removeprefix("// VERSION: ")


def plain(label: str) -> str:
    return label if label.isascii() else label.encode("idna").decode()


rules = [line.split()[0] for line in text.splitlines() if line.strip() and not line.startswith("//")]
# A name without a dot counts as a suffix anyway.
names = sorted({".".join(map(plain, rule.split("."))) for rule in rules if "." in rule})
out = Path(__file__).parent.parent / "packages/logins/src/suffixes.blood"
out.write_text(f"""// Made by scripts/suffixes.py from {URL}
// Version {version}. It is under the Mozilla Public License 2.0, https://mozilla.org/MPL/2.0/.
namespace logins

/// Names under which anyone can have a name, with a space around each. `*.` stands for any one, and `!` for an exception.
priv const SUFFIXES: str = " {" ".join(names)} "
""")
