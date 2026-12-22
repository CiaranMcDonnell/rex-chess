# Installs rex-chess on Windows, for the account that runs it. Run it on the
# machine your Rex server runs on:
#
#   irm https://raw.githubusercontent.com/CiaranMcDonnell/rex-chess/main/install.ps1 | iex
#
# Run it again to upgrade. To remove it:
#
#   & ([scriptblock]::Create((irm https://raw.githubusercontent.com/CiaranMcDonnell/rex-chess/main/install.ps1))) -Uninstall
#
# From a copy of the repository, .\install.ps1 copies the plugin from there.
#
# It puts the plugin in Rex's config folder, adds two lines to init.lua, and
# downloads Stockfish.

param([switch]$Uninstall)

# A block of its own, so that piping this into iex leaves nothing behind.
& {
    param([bool]$Uninstall, [string]$ScriptFolder)

    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue' # Windows PowerShell downloads slowly while showing it.

    $PluginUrl = 'https://github.com/CiaranMcDonnell/rex-chess/archive/refs/heads/main.zip'
    $StockfishUrl = 'https://github.com/official-stockfish/Stockfish/releases/download/sf_19'

    $ConfigFolder = Join-Path $env:APPDATA 'rex'
    $ConfigFile = Join-Path $ConfigFolder 'init.lua'
    $Plugin = Join-Path $ConfigFolder 'chess'
    $Stockfish = Join-Path (Join-Path $Plugin 'bin') 'stockfish.exe'

    $ConfigLines = @(
        '-- rex-chess'
        'require("chess").setup{}'
        'rex.bind("ctrl+space>g", "chess_new")'
    )

    # The config may be in any encoding. Latin-1 gives every byte a character and
    # turns it back into the same byte, so what isn't ours is never changed.
    $Bytes = [Text.Encoding]::GetEncoding(28591)

    function Read-Config {
        if (Test-Path $ConfigFile) { $Bytes.GetString([IO.File]::ReadAllBytes($ConfigFile)) } else { '' }
    }

    # Stop before touching a folder that isn't this plugin.
    function Assert-PluginIsOurs {
        if (-not (Test-Path $Plugin)) { return }
        $block = Join-Path $Plugin 'block.lua'
        if (-not (Test-Path $block) -or -not (Select-String -Quiet -SimpleMatch 'org.rexchess.game' $block)) {
            throw "$Plugin exists and isn't rex-chess, so it was left alone."
        }
    }

    function Install-Plugin([string]$Temp) {
        $source = if ($ScriptFolder) { Join-Path $ScriptFolder 'chess' }
        if (-not $source -or -not (Test-Path (Join-Path $source 'block.lua'))) {
            Write-Host 'Downloading rex-chess...'
            $zip = Join-Path $Temp 'plugin.zip'
            Invoke-WebRequest -UseBasicParsing $PluginUrl -OutFile $zip
            Expand-Archive $zip (Join-Path $Temp 'plugin')
            $source = Join-Path (Join-Path (Join-Path $Temp 'plugin') 'rex-chess-main') 'chess'
        }

        Assert-PluginIsOurs
        New-Item -ItemType Directory -Force $Plugin | Out-Null
        # Only the Lua files are replaced, which keeps a Stockfish from last time.
        Remove-Item (Join-Path $Plugin '*.lua')
        Copy-Item (Join-Path $source '*.lua') $Plugin
        Write-Host "Installed $Plugin"
    }

    function Install-Stockfish([string]$Temp) {
        if (Test-Path $Stockfish) { return }

        if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64' -or $env:PROCESSOR_ARCHITEW6432 -eq 'ARM64') {
            $build = 'windows-arm64-universal'
            $checksum = '8372ad3f0d7276deb2c70f801f541ec7db463219fc6d9c7592864e542aa4f401'
        } else {
            $build = 'windows-x86-64-universal'
            $checksum = '3c8bf1f9ea66a09350a40df4f632288285ac206d99f33ab5842c408fc30b48a7'
        }

        Write-Host 'Downloading Stockfish (80 MB)...'
        $zip = Join-Path $Temp 'stockfish.zip'
        Invoke-WebRequest -UseBasicParsing "$StockfishUrl/stockfish-$build.zip" -OutFile $zip
        if ((Get-FileHash $zip -Algorithm SHA256).Hash -ne $checksum) {
            throw 'The Stockfish download is damaged. Try again.'
        }
        Expand-Archive $zip $Temp

        $unpacked = Join-Path $Temp 'stockfish'
        $bin = Split-Path $Stockfish
        New-Item -ItemType Directory -Force $bin | Out-Null
        # Its license asks for a copy to come with it.
        Copy-Item (Join-Path $unpacked 'Copying.txt') (Join-Path $bin 'stockfish-license.txt')
        Move-Item (Join-Path $unpacked "stockfish-$build.exe") $Stockfish
    }

    function Add-ToConfig {
        $config = Read-Config
        if ($config -match '(?m)^[^-\r\n]*require *\(? *["'']chess["'']') { return }

        $newline = if ($config -match '(?<!\r)\n') { "`n" } else { "`r`n" }
        $added = ($ConfigLines -join $newline) + $newline
        if ($config) { $added = $newline + $added }
        if ($config -and -not $config.EndsWith("`n")) { $added = $newline + $added }
        [IO.File]::AppendAllText($ConfigFile, $added, $Bytes)
        Write-Host "Added rex-chess to $ConfigFile"
    }

    function Remove-FromConfig {
        $config = Read-Config
        # The blank line that Add-ToConfig put before the first line goes too.
        $kept = [regex]::Replace($config, '(?m)^\r?\n(?=' + [regex]::Escape($ConfigLines[0]) + '\r?$)', '')
        foreach ($line in $ConfigLines) {
            $kept = [regex]::Replace($kept, '(?m)^' + [regex]::Escape($line) + '\r?(\n|\z)', '')
        }
        if ($kept -cne $config) { [IO.File]::WriteAllBytes($ConfigFile, $Bytes.GetBytes($kept)) }
    }

    function Remove-Plugin {
        if (-not (Test-Path $Plugin)) { return }
        # Stockfish goes first, as the one file that may be in use. If it is, the
        # rest is still there for Assert-PluginIsOurs to recognize next time.
        $bin = Split-Path $Stockfish
        try {
            if (Test-Path $bin) { Remove-Item -Recurse -Force $bin }
        } catch {
            throw "Couldn't delete $bin, perhaps because Stockfish is running. Close any chess boards, then uninstall again. $_"
        }
        Remove-Item -Recurse -Force $Plugin
    }

    # Returns whether Rex took the change, having said why if it didn't.
    function Update-Rex {
        if (-not (Get-Command rex -ErrorAction SilentlyContinue)) {
            Write-Host "Rex isn't on your PATH. Once it is, run: rex config reload"
            return $false
        }
        rex config reload | Out-Host # Otherwise its output is returned too.
        if ($LASTEXITCODE -ne 0) {
            Write-Host "Rex didn't reload. Fix any problem above, then run: rex config reload"
            return $false
        }
        return $true
    }

    # An older Rex server reloads without an error, but leaves chess out.
    function Test-ChessLoaded {
        if (@(rex actions) -match '^chess_new ') { return $true }
        $version = @(rex server status) -match '^version: ' -replace '^version: '
        if (-not $version) { $version = 'unknown' }
        Write-Host "Installed, but your Rex server didn't load chess. It needs version 1.1.0-preview.2 or later,"
        Write-Host "and the one running is $version. Update Rex and restart its server, then run: rex config reload"
        return $false
    }

    if ($env:REX_CONFIG) { Write-Host "REX_CONFIG is set, so Rex may not read $ConfigFile." }

    if ($Uninstall) {
        Assert-PluginIsOurs
        Remove-FromConfig
        # Reload first: Windows can't delete Stockfish while the plugin is running it.
        Update-Rex | Out-Null
        Remove-Plugin
        Write-Host 'Removed rex-chess.'
        return
    }

    $temp = Join-Path ([IO.Path]::GetTempPath()) "rex-chess-$([Guid]::NewGuid())"
    New-Item -ItemType Directory $temp | Out-Null
    try {
        Install-Plugin $temp
        Install-Stockfish $temp
        Add-ToConfig
        if ((Update-Rex) -and (Test-ChessLoaded)) {
            Write-Host 'Done. Press ctrl+space then g in Rex to open a board.'
        }
    } finally {
        Remove-Item -Recurse -Force $temp
    }
} $Uninstall.IsPresent $PSScriptRoot
