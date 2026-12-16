# exeed installer for Windows (PowerShell)
#
# Usage:
#   $env:EXEED_LICENSE_KEY = '<key>'; irm https://www.alant.health/exeed/install.ps1 | iex
#
# Your exeed license key is the only credential you need: the installer asks
# the license server about the key, reads the package-index token from the
# license, installs exeed, and saves the key in ~\.exeed.license, where exeed
# reads it.  On a machine that already holds the key there, EXEED_LICENSE_KEY
# may be left out.  Stdin is occupied by the script itself when piped via
# iex, so interactive prompts are not possible.
#
# Optional (exeed-setup.iss, the Windows setup program, sets the first two):
#   EXEED_VERSION       an exact release to install instead of the newest
#   EXEED_REINSTALL     set to reinstall every package
#   ALANT_DEPLOY_TOKEN  a package-index token, used only when the license
#                       names none or the license server gives no answer
#
# This file stays in ASCII: Windows PowerShell reads a script that has no
# byte-order mark in the code page of the machine.
$ErrorActionPreference = 'Stop'

# The credentials leave the environment before the first program starts, so
# none this script runs inherits them: the key reaches the license server in
# a request made in-process, and the package-index token reaches uv alone.
# Both are put back when the script ends: under `irm | iex` this environment
# is the one of the PowerShell session that ran the installer.
$GivenKey = $env:EXEED_LICENSE_KEY
$FallbackToken = $env:ALANT_DEPLOY_TOKEN
$env:EXEED_LICENSE_KEY = $null
$env:ALANT_DEPLOY_TOKEN = $null

try {
    $IndexHost = 'www.alant.software'
    # The license server's validate-key action on Alant Health's account (the
    # account id in it is a public identifier, not a secret).
    $ValidateUrl = 'https://api.keygen.sh/v1/accounts/319ec55f-0bda-4593-8ddc-3b1ad2b0068d/licenses/actions/validate-key'
    # What an exeed license is entitled to; a key of another Alant product
    # is not.
    $Entitlement = 'EXEED'
    $LicenseFile = Join-Path $env:USERPROFILE '.exeed.license'

    # Run uv with its stderr discarded and return what it prints; its exit
    # code is in $LASTEXITCODE.  Windows PowerShell 5.1 turns each line a
    # native command writes to a redirected stderr into an error, and under
    # $ErrorActionPreference = 'Stop' the first one ends this script: uv
    # writes its warnings there, and `uv python find` its "not found".  The
    # preference is relaxed for this call alone (a function's assignment
    # stays in its own scope).
    function Invoke-UvQuietly {
        $ErrorActionPreference = 'Continue'
        & uv @args 2>$null
    }

    # The value of the license file's KEY= line, or $null when there is none.
    function Get-SavedLicenseKey {
        if (-not (Test-Path -LiteralPath $LicenseFile -PathType Leaf)) { return $null }
        foreach ($line in Get-Content -LiteralPath $LicenseFile) {
            if ($line -match '^KEY=(.+)$') {
                return ($Matches[1] -replace '["''\s]', '')
            }
        }
        return $null
    }

    # ----------------------------------------------------------------------- #
    # Credentials: the license key yields the package-index token
    # ----------------------------------------------------------------------- #

    $LicenseKey = $GivenKey
    # A licensed machine needs no key to upgrade: take the one it saved.
    if (-not $LicenseKey) {
        $LicenseKey = Get-SavedLicenseKey
        if ($LicenseKey) {
            Write-Host "==> Using the license key saved in $LicenseFile."
        }
    }
    if (-not $LicenseKey) {
        Write-Error ("error: EXEED_LICENSE_KEY is not set and $LicenseFile holds no key." + "`n" +
            "usage: `$env:EXEED_LICENSE_KEY = '<key>'; irm https://www.alant.health/exeed/install.ps1 | iex")
        exit 1
    }
    # No license key holds one of these, and each would break the one line
    # of the license file.
    if ($LicenseKey -match '["''\\\s\p{Cc}]') {
        Write-Error 'error: this is not an exeed license key: a key holds no quote, backslash or space.'
        exit 1
    }

    Write-Host '==> Checking your license...'
    # The same question the application asks.  The key travels in the body of
    # a request made in-process, so it is on no command line and in no URL.
    $Body = @{
        meta = @{
            key = $LicenseKey
            scope = @{ entitlements = @($Entitlement) }
        }
    } | ConvertTo-Json -Depth 5 -Compress
    # Whether the license server answered for this key.  When it did not, the
    # install still goes ahead on the token in ALANT_DEPLOY_TOKEN, and the key
    # the server did not confirm is not saved.
    $LicenseConfirmed = $true
    $Answer = $null
    try {
        $Answer = Invoke-RestMethod -Method Post -Uri $ValidateUrl `
            -ContentType 'application/vnd.api+json' `
            -Headers @{ Accept = 'application/vnd.api+json' } `
            -Body $Body
    } catch {
        if (-not $FallbackToken) {
            Write-Error "error: could not reach the license server: $($_.Exception.Message)"
            exit 1
        }
        Write-Host '==> The license server gave no answer;'
        Write-Host '    continuing with the package-index token in ALANT_DEPLOY_TOKEN.'
        $LicenseConfirmed = $false
    }

    $DeployToken = $null
    if ($LicenseConfirmed) {
        # The verdict is meta.code: a word such as VALID.  Anything else is
        # no verdict.
        $Verdict = "$($Answer.meta.code)"
        if ($Verdict -notmatch '^[A-Za-z0-9_]+$') { $Verdict = '' }
        if ($Verdict -eq 'EXPIRED') {
            # An expired license may still take a fixed build; exeed itself
            # asks for a license in force when it starts.
            Write-Host '==> This license has expired. Installing anyway: exeed asks for a'
            Write-Host '    license in force when it starts.'
        } elseif ($Verdict -eq 'ENTITLEMENTS_MISSING') {
            Write-Error 'error: this license key belongs to another Alant product, not to exeed.'
            exit 1
        } elseif ($Verdict -eq 'NOT_FOUND') {
            Write-Error ('error: the license server does not know this key. Check the key you ' +
                'received from Alant Health and set it in EXEED_LICENSE_KEY.')
            exit 1
        } elseif (-not $Verdict) {
            Write-Error 'error: the license server gave no verdict on this key. Try again later.'
            exit 1
        } elseif ($Verdict -ne 'VALID') {
            Write-Error "error: the license server refused this key ($Verdict)."
            exit 1
        }
        # The package-index token is the license's metadata deployToken.
        $DeployToken = $Answer.data.attributes.metadata.deployToken
        if ($DeployToken -isnot [string] -or $DeployToken -match '\s') { $DeployToken = $null }
    }
    # A license that names no token installs on the one in ALANT_DEPLOY_TOKEN.
    if (-not $DeployToken) { $DeployToken = $FallbackToken }
    if (-not $DeployToken) {
        Write-Error 'error: this license carries no package-index token (deployToken). Contact Alant Health.'
        exit 1
    }

    # ----------------------------------------------------------------------- #
    # uv
    # ----------------------------------------------------------------------- #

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
    }

    # ----------------------------------------------------------------------- #
    # Python 3.13
    # ----------------------------------------------------------------------- #

    # A native command's failure is not a PowerShell error, even under
    # $ErrorActionPreference = 'Stop', so every uv step that must succeed
    # checks its own exit code before the next one runs.
    $null = Invoke-UvQuietly python find 3.13
    if ($LASTEXITCODE -ne 0) {
        Write-Host '==> Installing Python 3.13...'
        uv python install 3.13
        if ($LASTEXITCODE -ne 0) {
            Write-Error "error: Python 3.13 could not be installed (uv exit $LASTEXITCODE)."
            exit 1
        }
    }

    # ----------------------------------------------------------------------- #
    # exeed
    # ----------------------------------------------------------------------- #

    Write-Host '==> Installing / upgrading exeed...'
    $Spec = 'exeed'
    if ($env:EXEED_VERSION) { $Spec = "exeed==$($env:EXEED_VERSION)" }
    $ReinstallArgs = @()
    if ($env:EXEED_REINSTALL) { $ReinstallArgs = @('--reinstall') }
    # The index, token included, goes to uv in its environment and for this
    # one call: a command line is readable by other programs on the machine.
    $PreviousIndex = $env:UV_INDEX
    $env:UV_INDEX = "https://${DeployToken}@$IndexHost/pypi/"
    try {
        uv tool install --upgrade $Spec `
            --exclude-newer P3D `
            @ReinstallArgs
    } finally {
        $env:UV_INDEX = $PreviousIndex
    }
    if ($LASTEXITCODE -ne 0) {
        Write-Error ("error: exeed could not be installed (uv exit $LASTEXITCODE); " +
            'your license key was not saved.')
        exit 1
    }

    # ----------------------------------------------------------------------- #
    # License
    # ----------------------------------------------------------------------- #

    if ($LicenseConfirmed) {
        Write-Host "==> Saving your license key to $LicenseFile..."
        # Written beside the target and moved into place, so a link at the
        # license path is replaced, never written through, and no reader
        # sees a half-written file.
        $LicenseTmp = "$LicenseFile.$PID.tmp"
        [IO.File]::WriteAllText($LicenseTmp, "KEY=$LicenseKey`n")
        Move-Item -LiteralPath $LicenseTmp -Destination $LicenseFile -Force
    } else {
        Write-Host '==> Not saving the license key: the license server did not confirm it.'
        Write-Host "    $LicenseFile is left as it is."
    }

    # ----------------------------------------------------------------------- #
    # Post-install
    # ----------------------------------------------------------------------- #

    Write-Host ''
    Write-Host 'exeed installed. Run the application:'
    Write-Host ''
    Write-Host '  exeed       # launch GUI'
    Write-Host '  iexeed      # launch CLI'
    Write-Host ''
} finally {
    $env:EXEED_LICENSE_KEY = $GivenKey
    $env:ALANT_DEPLOY_TOKEN = $FallbackToken
}
