#!/usr/bin/env bash
# exeed installer
#
# Usage:
#   curl -sSL https://www.alant.health/exeed/install.sh | EXEED_LICENSE_KEY=<key> bash
#
# Your exeed license key is the only credential you need: the installer asks
# the license server about the key, reads the package-index token from the
# license, installs exeed, and saves the key in ~/.exeed.license, where exeed
# reads it.  On a machine that already holds the key there, EXEED_LICENSE_KEY
# may be left out.  Stdin is occupied by the script itself when piped, so
# interactive prompts are not possible.
#
# Optional:
#   EXEED_VERSION       an exact release to install instead of the newest
#   EXEED_REINSTALL     set to reinstall every package
#   ALANT_DEPLOY_TOKEN  a package-index token, used only when the license
#                       names none or the license server gives no answer
set -euo pipefail

# The credentials leave the environment before the first program starts, so
# none this script runs inherits them: the key reaches the license server on
# curl's stdin, and the package-index token reaches uv alone.
LICENSE_KEY="${EXEED_LICENSE_KEY:-}"
FALLBACK_TOKEN="${ALANT_DEPLOY_TOKEN:-}"
unset EXEED_LICENSE_KEY ALANT_DEPLOY_TOKEN

INDEX_HOST="www.alant.software"
# Alant Health's license account (a public identifier, not a secret).
KEYGEN_ACCOUNT="319ec55f-0bda-4593-8ddc-3b1ad2b0068d"
VALIDATE_URL="https://api.keygen.sh/v1/accounts/${KEYGEN_ACCOUNT}/licenses/actions/validate-key"
# What an exeed license is entitled to; a key of another Alant product is not.
ENTITLEMENT="EXEED"
LICENSE_FILE="$HOME/.exeed.license"
NEWLINE=$'\n'
# The Python program that reads the license server's answer on stdin and
# prints the verdict (meta.code) on one line and the package-index token
# (the license's data.attributes.metadata deployToken) on the next.  The
# server's JSON layout is its own choice, so the answer is parsed as JSON,
# never pattern-matched.
READ_ANSWER='
import json, sys

try:
    doc = json.load(sys.stdin)
except ValueError:
    doc = {}
doc = doc if isinstance(doc, dict) else {}
meta = doc.get("meta")
code = meta.get("code") if isinstance(meta, dict) else ""
data = doc.get("data")
attributes = data.get("attributes") if isinstance(data, dict) else None
metadata = attributes.get("metadata") if isinstance(attributes, dict) else None
token = metadata.get("deployToken") if isinstance(metadata, dict) else ""
named = isinstance(code, str) and code.replace("_", "").isalnum()
plain = isinstance(token, str) and token.isprintable() and " " not in token
print(code if named else "")
print(token if plain else "")
print("end")
'

# --------------------------------------------------------------------------- #
# Guards
# --------------------------------------------------------------------------- #

OS="$(uname -s 2>/dev/null || echo unknown)"
case "$OS" in
    Linux | Darwin) ;;
    *)
        echo "error: unsupported OS '$OS' — install manually." >&2
        exit 1
        ;;
esac

# --------------------------------------------------------------------------- #
# Credentials: the license key yields the package-index token
# --------------------------------------------------------------------------- #

# Print the value of the license file's KEY= line; nothing when there is none.
saved_license_key() {
    [ -r "$LICENSE_FILE" ] || return 0
    awk '/^KEY=/ { sub(/^KEY=/, ""); print; exit }' "$LICENSE_FILE" |
        tr -d "\"' \t\r"
}

# A licensed machine needs no key to upgrade: take the one it saved.
if [ -z "$LICENSE_KEY" ]; then
    LICENSE_KEY="$(saved_license_key)"
    if [ -n "$LICENSE_KEY" ]; then
        echo "==> Using the license key saved in ${LICENSE_FILE}."
    fi
fi
if [ -z "$LICENSE_KEY" ]; then
    echo "error: EXEED_LICENSE_KEY is not set and ${LICENSE_FILE} holds no key." >&2
    echo "usage: curl -sSL https://www.alant.health/exeed/install.sh | EXEED_LICENSE_KEY=<key> bash" >&2
    exit 1
fi
# No license key holds one of these, and each would break the JSON of the
# request below or the one line of the license file.
case "$LICENSE_KEY" in
    *[\"\'\\[:space:][:cntrl:]]*)
        echo "error: this is not an exeed license key: a key holds no quote," >&2
        echo "       backslash or space." >&2
        exit 1
        ;;
esac

echo "==> Checking your license..."
# The same question the application asks.  The key goes to curl on stdin
# (--data @-), in a body this shell's own printf builds, so it is on no
# command line and in no URL.
status=0
response="$(printf '{"meta":{"key":"%s","scope":{"entitlements":["%s"]}}}' \
    "$LICENSE_KEY" "$ENTITLEMENT" |
    curl -sS --fail --request POST \
        -H "Content-Type: application/vnd.api+json" \
        -H "Accept: application/vnd.api+json" \
        --data @- \
        "$VALIDATE_URL")" || status=$?
# Whether the license server answered for this key.  When it did not, the
# install still goes ahead on the token in ALANT_DEPLOY_TOKEN, and the key
# the server did not confirm is not saved.
LICENSE_CONFIRMED=1
if [ "$status" -ne 0 ]; then
    if [ -z "$FALLBACK_TOKEN" ]; then
        echo "error: could not reach the license server (curl exit ${status})." >&2
        exit 1
    fi
    echo "==> The license server gave no answer (curl exit ${status});"
    echo "    continuing with the package-index token in ALANT_DEPLOY_TOKEN."
    LICENSE_CONFIRMED=0
fi
# The answer is read once Python is available (below).

# --------------------------------------------------------------------------- #
# uv
# --------------------------------------------------------------------------- #

if ! command -v uv >/dev/null 2>&1; then
    echo "==> Installing uv..."
    curl -LsSf https://astral.sh/uv/install.sh | sh
    # Add uv to PATH for the remainder of this script
    export PATH="${UV_INSTALL_DIR:-$HOME/.local/bin}:$PATH"
fi

# --------------------------------------------------------------------------- #
# Python 3.13
# --------------------------------------------------------------------------- #

if ! uv python find 3.13 >/dev/null 2>&1; then
    echo "==> Installing Python 3.13..."
    uv python install 3.13
fi

# --------------------------------------------------------------------------- #
# exeed
# --------------------------------------------------------------------------- #

VERDICT=""
DEPLOY_TOKEN=""
if [ "$LICENSE_CONFIRMED" -eq 1 ]; then
    # The answer goes in on stdin, never on a command line.
    if ! parsed="$(printf '%s' "$response" |
        uv run --no-project --python 3.13 python -c "$READ_ANSWER")"; then
        echo "error: could not read the license server's answer." >&2
        exit 1
    fi
    VERDICT="${parsed%%"$NEWLINE"*}"
    parsed="${parsed#*"$NEWLINE"}"
    DEPLOY_TOKEN="${parsed%%"$NEWLINE"*}"

    case "$VERDICT" in
        VALID) ;;
        EXPIRED)
            # An expired license may still take a fixed build; exeed itself
            # asks for a license in force when it starts.
            echo "==> This license has expired. Installing anyway: exeed asks for a"
            echo "    license in force when it starts."
            ;;
        ENTITLEMENTS_MISSING)
            echo "error: this license key belongs to another Alant product, not to exeed." >&2
            exit 1
            ;;
        NOT_FOUND)
            echo "error: the license server does not know this key. Check the key you" >&2
            echo "       received from Alant Health and pass it in EXEED_LICENSE_KEY." >&2
            exit 1
            ;;
        "")
            echo "error: the license server gave no verdict on this key. Try again later." >&2
            exit 1
            ;;
        *)
            echo "error: the license server refused this key (${VERDICT})." >&2
            exit 1
            ;;
    esac
fi

# A license that names no token installs on the one in ALANT_DEPLOY_TOKEN.
DEPLOY_TOKEN="${DEPLOY_TOKEN:-$FALLBACK_TOKEN}"
if [ -z "$DEPLOY_TOKEN" ]; then
    echo "error: this license carries no package-index token (deployToken)." >&2
    echo "       Contact Alant Health." >&2
    exit 1
fi

echo "==> Installing / upgrading exeed..."
SPEC="exeed"
if [ -n "${EXEED_VERSION:-}" ]; then
    SPEC="exeed==${EXEED_VERSION}"
fi
REINSTALL_FLAG=""
if [ -n "${EXEED_REINSTALL:-}" ]; then
    REINSTALL_FLAG="--reinstall"
fi
# The index, token included, goes to uv in its environment and for this one
# call: a command line is readable by every user of the machine.
if ! UV_INDEX="https://${DEPLOY_TOKEN}@${INDEX_HOST}/pypi/" \
    uv tool install --upgrade "$SPEC" \
    --exclude-newer P3D \
    ${REINSTALL_FLAG:+"$REINSTALL_FLAG"}; then
    echo "error: exeed could not be installed; your license key was not saved." >&2
    exit 1
fi

# --------------------------------------------------------------------------- #
# License
# --------------------------------------------------------------------------- #

if [ "$LICENSE_CONFIRMED" -eq 1 ]; then
    echo "==> Saving your license key to ${LICENSE_FILE}..."
    # Written to a private temporary file beside the target and moved into
    # place, so a link at the license path is replaced, never written
    # through, and no reader sees a half-written file.
    license_tmp="$(mktemp "${LICENSE_FILE}.XXXXXX")"
    chmod 600 "$license_tmp"
    printf 'KEY=%s\n' "$LICENSE_KEY" > "$license_tmp"
    mv -f "$license_tmp" "$LICENSE_FILE"
else
    echo "==> Not saving the license key: the license server did not confirm it."
    echo "    ${LICENSE_FILE} is left as it is."
fi

# --------------------------------------------------------------------------- #
# Post-install
# --------------------------------------------------------------------------- #

echo ""
echo "exeed installed. Run the application:"
echo ""
echo "  exeed       # launch GUI"
echo "  iexeed      # launch CLI"
echo ""
