#!/usr/bin/env bash
# Fails if anything that looks like an API key, token or private key is about to be committed.
#   scripts/check-secrets.sh            scan every tracked file (used by CI)
#   scripts/check-secrets.sh --staged   scan only lines being committed (used by the pre-commit hook)
# A line that is a deliberate false positive can end with:  secret-scan: allow
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

PATTERNS=(
  'sk-ant-[A-Za-z0-9_-]{20,}'                         # Anthropic API key
  'sk-(proj-)?[A-Za-z0-9_-]{32,}'                     # OpenAI-style key
  '(ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{30,}'            # GitHub token
  'github_pat_[A-Za-z0-9_]{40,}'                      # GitHub fine-grained token
  'AKIA[0-9A-Z]{16}'                                  # AWS access key
  'AIza[0-9A-Za-z_-]{35}'                             # Google API key
  'xox[abprs]-[A-Za-z0-9-]{10,}'                      # Slack token
  '-----BEGIN [A-Z ]*PRIVATE KEY-----'                # private keys
  '[Bb]earer [A-Za-z0-9_-]{48}'                       # DMOJ API token in a header
  '(api[_-]?key|token|secret|password)["'"'"']?[[:space:]]*[:=][[:space:]]*["'"'"'][A-Za-z0-9_+/=-]{24,}["'"'"']'  # key = "long literal"
)
BLOCKED_FILES='(^|/)(\.env(\..*)?|credentials.*\.json|AuthKey_.*\.p8|.*\.(pem|p12|p8|key|mobileprovision|provisionprofile))$'

regex=$(IFS='|'; echo "${PATTERNS[*]}")
found=0

if [[ "${1:-}" == "--staged" ]]; then
  files=$(git diff --cached --name-only --diff-filter=ACMR)
  hits=$(git diff --cached -U0 --diff-filter=ACMR --no-color | grep -E '^\+[^+]' | grep -Ev 'secret-scan: allow' | grep -nE -- "$regex" || true)
else
  files=$(git ls-files)
  hits=$(git ls-files -z | xargs -0 grep -InE -- "$regex" 2>/dev/null | grep -Ev 'secret-scan: allow' || true)
fi

bad_files=$(printf '%s\n' "$files" | grep -E "$BLOCKED_FILES" || true)
if [[ -n "$bad_files" ]]; then
  echo "✋ These files usually hold secrets and must not be committed:"
  printf '   %s\n' $bad_files
  found=1
fi
if [[ -n "$hits" ]]; then
  echo "✋ Possible secret found (showing the start of each line):"
  printf '%s\n' "$hits" | cut -c1-120 | sed 's/^/   /'
  found=1
fi

if [[ $found -ne 0 ]]; then
  echo
  echo "Keys and tokens belong in the app's Settings (stored in the Keychain), never in the repo."
  echo "If this is a false positive, end the line with:  secret-scan: allow"
  exit 1
fi
echo "✓ No secrets found."
