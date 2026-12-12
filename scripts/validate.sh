#!/usr/bin/env bash
# ==============================================================================
# CloudPulse — Local Validation Suite (No AWS Account Required)
# Validates:
#   1. All 5 CloudFormation templates with cfn-lint (when available)
#   2. Cross-stack Export / Fn::ImportValue referential integrity
#   3. Environment parameter JSON files
#   4. CloudPulse Flask application automated unit tests
# ==============================================================================
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

echo "=== [1/4] Validating environment parameter JSON files ==="
for param_file in infra/parameters/*.json; do
  python3 -m json.tool "$param_file" > /dev/null
  echo "  OK: $param_file"
done

echo "=== [2/4] Verifying CloudFormation cross-stack Export/Import integrity ==="
python3 - <<'PY'
import glob, re, sys

exports, imports = set(), set()
for path in sorted(glob.glob("infra/stacks/*.yaml")):
    text = open(path, encoding="utf-8").read()
    exports.update(re.findall(r"Export:\s*\n\s*Name:\s*!Sub\s+'([^']+)'", text))
    imports.update(re.findall(r"Fn::ImportValue:\s*!Sub\s+'([^']+)'", text))

missing = imports - exports
print(f"  Found {len(exports)} exports and {len(imports)} cross-stack imports.")
if missing:
    print(f"  ERROR: Missing exports for imports: {sorted(missing)}", file=sys.stderr)
    sys.exit(1)
print("  OK: All cross-stack imports resolve cleanly.")
PY

echo "=== [3/4] Linting CloudFormation templates with cfn-lint ==="
if command -v cfn-lint >/dev/null 2>&1; then
  cfn-lint -c I -- infra/stacks/*.yaml
  echo "  OK: cfn-lint passed with zero errors, warnings, or info findings."
else
  echo "  SKIP: cfn-lint not installed in PATH (install via: pip install cfn-lint)"
fi

echo "=== [4/4] Running CloudPulse application unit tests ==="
if python3 -c "import flask" >/dev/null 2>&1; then
  python3 -m unittest discover -s app/tests -v
else
  echo "  SKIP: Flask not installed in active Python environment (install via: pip install -r app/requirements.txt)"
fi

echo ""
echo "Validation completed successfully."
