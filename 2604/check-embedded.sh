#!/bin/bash
# Fail unless the write_files copy of /root/ip_config.sh embedded in 2604/user-data is
# byte-identical to 2604/ip_config.sh. Needs uv (runs PyYAML in a throwaway env).
# Usage: 2604/check-embedded.sh   (from the repo root or from 2604/)
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
uv run -q --no-project --with pyyaml python -I - "$here/user-data" "$here/ip_config.sh" <<'PY'
import sys, yaml
ud, sh = sys.argv[1], sys.argv[2]
doc = yaml.safe_load(open(ud))
files = [f for f in doc["autoinstall"]["user-data"]["write_files"] if f["path"] == "/root/ip_config.sh"]
if len(files) != 1:
    sys.exit(f"FAIL: expected 1 write_files entry for /root/ip_config.sh, found {len(files)}")
if files[0]["content"] != open(sh).read():
    sys.exit("FAIL: embedded /root/ip_config.sh differs from 2604/ip_config.sh")
print("OK: embedded ip_config.sh is byte-identical to 2604/ip_config.sh")
PY
