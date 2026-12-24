# rni-stack installer for Windows (PowerShell)
#
# Usage:
#   $env:RNI_LICENSE_KEY = '<key>'; irm https://www.alant.health/rni-stack/install.ps1 | iex
#
# Your Alant license key is the only credential you need: the installer reads
# the package-index token from the license, installs rni-stack, and writes the
# key to ~\.alant.license so every Alant application on this machine is
# licensed.  On a machine that already holds the key (in ~\.alant.license, or
# ~\.rni-stack.license from RNI Stack 1.7), RNI_LICENSE_KEY may be left out.
# Stdin is occupied by the script itself when piped via iex, so interactive
# prompts are not possible.
#
# `rni update` runs this installer too, and passes what it was asked for:
#   RNI_VERSION       an exact release to install instead of the newest
#   RNI_PRERELEASE    set to allow pre-releases
#   RNI_REINSTALL     set to reinstall every package
#   RNI_DEPLOY_TOKEN  the package-index token it already holds, used only
#                     when the license server gives none
# A released rni-stack keeps passing these to whichever installer is
# published, so none of them is ever renamed or removed.  It also runs a
# download only when it begins with this file's first line, so that line
# stays as it is.
$ErrorActionPreference = 'Stop'

# The two secrets a caller may pass, taken out of the environment before
# anything is started: every program run from here on, the uv bootstrap from
# astral.sh included, would inherit them.  Nor do they go on a command line,
# which other users of the machine can read in the process list.
$LicenseKey = $env:RNI_LICENSE_KEY
$PassedToken = $env:RNI_DEPLOY_TOKEN
Remove-Item Env:RNI_LICENSE_KEY, Env:RNI_DEPLOY_TOKEN -ErrorAction SilentlyContinue

$FuryHost = 'rni.fury.site'
$FindLinks = 'https://github.com/SimpleITK/SimpleITK/releases/tag/latest'
# Alant Health's license account (a public identifier, not a secret).
$KeygenAccount = '319ec55f-0bda-4593-8ddc-3b1ad2b0068d'
$LicenseFile = Join-Path $env:USERPROFILE '.alant.license'
# Where RNI Stack 1.7 and earlier saved the same key.
$LegacyLicenseFile = Join-Path $env:USERPROFILE '.rni-stack.license'

# Run uv with its stderr discarded and return what it prints; its exit code
# is in $LASTEXITCODE.  Windows PowerShell 5.1 turns each line a native
# command writes to a redirected stderr into an error, and under
# $ErrorActionPreference = 'Stop' the first one ends this script: uv writes
# its warnings there, and `uv python find` its "not found".  The preference
# is relaxed for this call alone (a function's assignment stays in its own
# scope).
function Invoke-UvQuietly {
    $ErrorActionPreference = 'Continue'
    & uv @args 2>$null
}

# --------------------------------------------------------------------------- #
# Guards
# --------------------------------------------------------------------------- #

# A developer's editable install is updated with git and `make install`;
# installing the release over it would silently replace the tool built from
# their working copy.  The tool receipt names the editable source path when
# there is one.
if (Get-Command uv -ErrorAction SilentlyContinue) {
    $toolDir = Invoke-UvQuietly tool dir | Select-Object -First 1
    $receipt = if ($toolDir) { Join-Path $toolDir 'rni-stack\uv-receipt.toml' }
    if ($receipt -and (Test-Path -LiteralPath $receipt -PathType Leaf)) {
        foreach ($line in Get-Content -LiteralPath $receipt) {
            if ($line -match 'name = "rni-stack"[^}]*editable = ["'']([^"'']+)["'']') {
                # A basic TOML string doubles each backslash of a Windows path.
                $editable = $Matches[1] -replace '\\\\', '\'
                Write-Error ("error: rni-stack is an editable install from $editable.`n" +
                    'Update it there with `git pull`, then `make install`; this installer would ' +
                    'replace it with the released package. To switch to the release on purpose, ' +
                    'run `uv tool uninstall rni-stack` first.')
                exit 1
            }
        }
    }
}

# --------------------------------------------------------------------------- #
# Credentials: the license key yields the package-index token
# --------------------------------------------------------------------------- #

# The value of a license file's KEY= line, or $null when there is none.
function Get-SavedLicenseKey([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    foreach ($line in Get-Content -LiteralPath $Path) {
        if ($line -match '^KEY=(.+)$') { return ($Matches[1] -replace '["''\s]', '') }
    }
    return $null
}

# A licensed machine needs no key to upgrade: take the one it saved, or the
# one an earlier RNI Stack saved in its own file.
if (-not $LicenseKey) {
    foreach ($saved in @($LicenseFile, $LegacyLicenseFile)) {
        $LicenseKey = Get-SavedLicenseKey $saved
        if ($LicenseKey) {
            Write-Host "==> Using the license key saved in $saved."
            break
        }
    }
}
if (-not $LicenseKey) {
    Write-Error ('error: RNI_LICENSE_KEY is not set and no saved license key was found.' + "`n" +
        "usage: `$env:RNI_LICENSE_KEY = '<key>'; irm https://www.alant.health/rni-stack/install.ps1 | iex")
    exit 1
}

Write-Host '==> Reading the package-index token from your license...'
# Whether the license server answered for this key.  When it did not, the
# install still goes ahead on the token `rni update` passed (the one the
# installed rni-stack holds), so an expired license can take a fixed build.
# The key the server did not confirm is then not saved.
$LicenseConfirmed = $true
$resp = $null
try {
    $resp = Invoke-RestMethod -Method Get `
        -Uri "https://api.keygen.sh/v1/accounts/$KeygenAccount/licenses/$LicenseKey" `
        -Headers @{
            Accept        = 'application/vnd.api+json'
            Authorization = "License $LicenseKey"
        }
} catch {
    if (-not $PassedToken) {
        # A response means the server answered and refused; none means it
        # was never reached.
        if ($_.Exception.Response) {
            Write-Error ('error: the license server rejected this key.' + "`n" +
                'The installer needs your Alant license key (the KEY= value in ~\.alant.license, ' +
                'or ~\.rni-stack.license from RNI Stack 1.7), not the package-index token.')
        } else {
            Write-Error "error: could not reach the license server: $($_.Exception.Message)"
        }
        exit 1
    }
    Write-Host '==> The license server did not confirm the key;'
    Write-Host '    continuing with the package-index token this machine holds.'
    $LicenseConfirmed = $false
    $resp = $null
}
# The rni index token, else the family one.  A license that names neither, or
# a key the server did not confirm, installs on the token passed in.
$meta = if ($resp) { $resp.data.attributes.metadata } else { $null }
$DeployToken = if ($meta.rniDeployToken) { $meta.rniDeployToken } else { $meta.deployToken }
if (-not $DeployToken) { $DeployToken = $PassedToken }
if (-not $DeployToken) {
    Write-Error 'error: this license carries no package-index token (rniDeployToken). Contact your administrator.'
    exit 1
}

$FuryIndex = "rni=https://$FuryHost/pypi/"

# --------------------------------------------------------------------------- #
# uv
# --------------------------------------------------------------------------- #

if (-not (Get-Command uv -ErrorAction SilentlyContinue)) {
    Write-Host '==> Installing uv...'
    irm https://astral.sh/uv/install.ps1 | iex
    # Refresh PATH so uv is available without reopening the shell
    $uvBin = if ($env:UV_INSTALL_DIR) {
        $env:UV_INSTALL_DIR
    } elseif (Test-Path "$env:LOCALAPPDATA\uv\bin") {
        "$env:LOCALAPPDATA\uv\bin"
    } else {
        "$env:USERPROFILE\.local\bin"
    }
    $env:PATH = "$uvBin;$env:PATH"
    if (-not (Get-Command uv -ErrorAction SilentlyContinue)) {
        Write-Error 'error: uv could not be installed; see the messages above.'
        exit 1
    }
} else {
    # An existing uv keeps every fix it predates, so refresh it before it
    # installs anything. Best-effort: a uv installed by a package manager
    # cannot update itself, and the install continues with it.
    Write-Host '==> Updating uv...'
    $uvUpdated = $false
    try {
        uv self update
        $uvUpdated = ($LASTEXITCODE -eq 0)
    } catch {
        $uvUpdated = $false
    }
    if (-not $uvUpdated) {
        Write-Warning ('could not update uv; continuing with the installed version. ' +
            'If a package manager installed uv, update it there.')
    }
}

# --------------------------------------------------------------------------- #
# Python 3.14
# --------------------------------------------------------------------------- #

# A native command's failure is not a PowerShell error, even under
# $ErrorActionPreference = 'Stop', so every uv step that must succeed checks
# its own exit code before the next one runs.
$null = Invoke-UvQuietly python find 3.14
if ($LASTEXITCODE -ne 0) {
    Write-Host '==> Installing Python 3.14...'
    uv python install 3.14
    if ($LASTEXITCODE -ne 0) {
        Write-Error "error: Python 3.14 could not be installed (uv exit $LASTEXITCODE)."
        exit 1
    }
}

# --------------------------------------------------------------------------- #
# rni-stack
# --------------------------------------------------------------------------- #

Write-Host '==> Installing / upgrading rni-stack...'
# uv before 0.12 refuses SimpleITK's 3.0 beta, which itxpy asks for, under its
# default pre-release policy and quietly resolves an old rni-stack on
# SimpleITK 2.x instead.  Only such a uv gets --prerelease=allow, which also
# admits every other package's dev builds (httpx 1.0.dev6) and is saved with
# the tool.  A version that cannot be read counts as old: allow always resolves.
$PrereleaseArgs = @()
$uvVersionLine = Invoke-UvQuietly --version | Select-Object -First 1
if (-not ("$uvVersionLine" -match '^uv (\d+)\.(\d+)') -or
    ([int]$Matches[1] -eq 0 -and [int]$Matches[2] -lt 12)) {
    $PrereleaseArgs = @('--prerelease=allow')
}
# What `rni update` asks for.  One uv command serves the first install and
# every kind of update, so each of them names every source and exemption.
if ($env:RNI_PRERELEASE) { $PrereleaseArgs = @('--prerelease=allow') }
$ReinstallArgs = @()
if ($env:RNI_REINSTALL) { $ReinstallArgs = @('--reinstall') }
$Spec = 'rni-stack'
if ($env:RNI_VERSION) { $Spec = "rni-stack==$($env:RNI_VERSION)" }
# `--python` because uv picks any interpreter the package admits, a newer one
# the binary dependencies have no wheels for included; having 3.14 installed
# does not select it.  uv reads the token of the index named `rni` from
# UV_INDEX_RNI_USERNAME, set for this one command: under `irm | iex` the
# environment is the user's own session.
try {
    $env:UV_INDEX_RNI_USERNAME = $DeployToken
    uv tool install --upgrade $Spec `
        --python 3.14 `
        --exclude-newer P3D `
        --exclude-newer-package rni-stack=false `
        --exclude-newer-package itxpy=false `
        --exclude-newer-package alant-auth=false `
        --exclude-newer-package rni-templates=false `
        --index $FuryIndex `
        @PrereleaseArgs `
        @ReinstallArgs `
        "--find-links=$FindLinks"
    if ($LASTEXITCODE -ne 0) {
        Write-Error ("error: rni-stack could not be installed (uv exit $LASTEXITCODE); " +
            'your license key was not saved.')
        exit 1
    }
} finally {
    $env:UV_INDEX_RNI_USERNAME = $null
}

# --------------------------------------------------------------------------- #
# License
# --------------------------------------------------------------------------- #

if ($LicenseConfirmed) {
    Write-Host "==> Saving your license key to $LicenseFile..."
    # Written beside the target and moved into place, so a link at the
    # license path is replaced, never written through, and no reader sees a
    # half-written file -- as alant-auth's save_license does.
    $LicenseTmp = "$LicenseFile.$PID.tmp"
    [IO.File]::WriteAllText($LicenseTmp, "KEY=$LicenseKey`n")
    Move-Item -LiteralPath $LicenseTmp -Destination $LicenseFile -Force
} else {
    Write-Host '==> Not saving the license key: the license server did not confirm it.'
    Write-Host "    $LicenseFile is left as it is."
}

# --------------------------------------------------------------------------- #
# Post-install
# --------------------------------------------------------------------------- #

Write-Host ''
Write-Host 'rni-stack installed. Next steps:'
Write-Host ''
Write-Host '  1. Check your license:'
Write-Host '       rni.exe license verify'
Write-Host ''
# PowerShell resolves an alias before an executable, and it ships `rni` as an
# alias of Rename-Item: a bare `rni license verify` renames, or fails to.
Write-Host '  In PowerShell, type rni.exe: PowerShell reads a plain "rni" as its own'
Write-Host '  Rename-Item alias. Command Prompt runs the plain name as it is.'
Write-Host ''
# No shell-completion step: `rni generate-shell-completion` covers bash, zsh
# and fish only (Click has no PowerShell completer), so the line that used
# to be printed here failed for every Windows user.
