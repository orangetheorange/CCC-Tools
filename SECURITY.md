# Security policy

## Reporting a problem

If you find a security issue, or a secret (API key, token, password) that was committed to this repository, **please don't open a public issue.** Use GitHub's **Report a vulnerability** button on the repository's *Security* tab to report it privately.

Please include what you found, where (file and commit), and how to reproduce it if it's a bug.

## If you leaked your own key

Deleting the file or making a new commit does **not** remove a secret from git history. Do this right away:

1. **Revoke the key first**:
   - Claude API key: delete it in the Claude Console and create a new one.
   - DMOJ token: regenerate the API token on your DMOJ profile page.
2. Then remove it from history if needed (for example with `git filter-repo`) and force-push.

## How the app handles secrets

- Keys and tokens are stored only in the system Keychain, never in files or `UserDefaults`.
- The Claude API key is only sent to `api.anthropic.com`; the DMOJ token only to `dmoj.ca`.
- `scripts/check-secrets.sh` runs as a pre-commit hook and in CI to catch keys before they're published.
