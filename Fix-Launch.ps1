#requires -Version 5.1
$ErrorActionPreference = 'Continue'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}

function Write-Ok([string]$Text) { Write-Host "  OK  $Text" -ForegroundColor Green }
function Write-Warn([string]$Text) { Write-Host "  !!  $Text" -ForegroundColor Yellow }

Write-Host ""
Write-Host "GTA 5 Legacy: запуск без вылета и без чёрных вкладок" -ForegroundColor White

$running = Get-Process -Name 'GTA5','GTA5_Enhanced' -ErrorAction SilentlyContinue
if ($running) {
    Write-Warn "Сначала закрой GTA 5 и запусти этот файл ещё раз."
    exit 1
}

$found = New-Object System.Collections.Generic.List[string]
function Add-Exe([string]$Path) {
    if (-not $Path) { return }
    try { $Path = [System.IO.Path]::GetFullPath($Path) } catch { return }
    if ($Path -match 'Enhanced') { return }
    if (-not (Test-Path -LiteralPath $Path)) { return }
    if ([System.IO.Path]::GetFileName($Path) -ne 'GTA5.exe') { return }
    if (-not $found.Contains($Path)) { [void]$found.Add($Path) }
}

foreach ($p in @(
    "${env:ProgramFiles}\Rockstar Games\Grand Theft Auto V\GTA5.exe",
    "${env:ProgramFiles(x86)}\Rockstar Games\Grand Theft Auto V\GTA5.exe",
    "${env:ProgramFiles}\Epic Games\GTAV\GTA5.exe",
    "${env:ProgramFiles(x86)}\Steam\steamapps\common\Grand Theft Auto V\GTA5.exe",
    "${env:ProgramFiles}\Steam\steamapps\common\Grand Theft Auto V\GTA5.exe"
)) { Add-Exe $p }

foreach ($vdf in @(
    "${env:ProgramFiles(x86)}\Steam\steamapps\libraryfolders.vdf",
    "${env:ProgramFiles}\Steam\steamapps\libraryfolders.vdf"
)) {
    if (-not (Test-Path -LiteralPath $vdf)) { continue }
    $text = Get-Content -LiteralPath $vdf -Raw -ErrorAction SilentlyContinue
    if (-not $text) { continue }
    foreach ($m in [regex]::Matches($text, '"path"\s+"([^"]+)"')) {
        $root = $m.Groups[1].Value -replace '\\\\', '\'
        Add-Exe (Join-Path $root 'steamapps\common\Grand Theft Auto V\GTA5.exe')
    }
}

$uninstallRoots = @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
)
$apps = Get-ItemProperty $uninstallRoots -ErrorAction SilentlyContinue |
    Where-Object { $_.DisplayName -match 'Grand Theft Auto V' -and $_.DisplayName -notmatch 'Enhanced' }
foreach ($app in $apps) {
    if ($app.InstallLocation) { Add-Exe (Join-Path $app.InstallLocation 'GTA5.exe') }
}

if ($found.Count -eq 0) {
    Write-Warn "Не нашёл GTA5.exe. Настройки экрана всё равно поправлю."
} else {
    foreach ($exe in $found) { Write-Ok $exe }
}

$gpuReg = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
if (-not (Test-Path $gpuReg)) { New-Item -Path $gpuReg -Force | Out-Null }

foreach ($exe in $found) {
    $current = ''
    try {
        $prop = (Get-ItemProperty -Path $gpuReg -ErrorAction SilentlyContinue).PSObject.Properties[$exe]
        if ($prop) { $current = [string]$prop.Value }
    } catch {}
    if ($current -match 'GpuPreference=\d') {
        $current = [regex]::Replace($current, 'GpuPreference=\d', 'GpuPreference=2')
    } elseif ([string]::IsNullOrWhiteSpace($current)) {
        $current = 'GpuPreference=2;'
    } else {
        $current = $current.TrimEnd(';') + ';GpuPreference=2;'
    }
    if ($current -match 'SwapEffectUpgradeEnable=\d') {
        $current = [regex]::Replace($current, 'SwapEffectUpgradeEnable=\d', 'SwapEffectUpgradeEnable=0')
    } else {
        $current = $current.TrimEnd(';') + ';SwapEffectUpgradeEnable=0;'
    }
    New-ItemProperty -Path $gpuReg -Name $exe -Value $current -PropertyType String -Force | Out-Null
}

$globalDx = ''
try {
    $gprop = (Get-ItemProperty -Path $gpuReg -ErrorAction SilentlyContinue).PSObject.Properties['DirectXUserGlobalSettings']
    if ($gprop) { $globalDx = [string]$gprop.Value }
} catch {}
if ($globalDx -match 'SwapEffectUpgradeEnable=\d') {
    $globalDx = [regex]::Replace($globalDx, 'SwapEffectUpgradeEnable=\d', 'SwapEffectUpgradeEnable=0')
} elseif ([string]::IsNullOrWhiteSpace($globalDx)) {
    $globalDx = 'SwapEffectUpgradeEnable=0;'
} else {
    $globalDx = $globalDx.TrimEnd(';') + ';SwapEffectUpgradeEnable=0;'
}
New-ItemProperty -Path $gpuReg -Name 'DirectXUserGlobalSettings' -Value $globalDx -PropertyType String -Force | Out-Null
Write-Ok "Windows больше не ломает оконный режим GTA"

$layerKey = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers'
if (Test-Path $layerKey) {
    foreach ($exe in $found) {
        $layer = ''
        try {
            $prop = (Get-ItemProperty -Path $layerKey -ErrorAction SilentlyContinue).PSObject.Properties[$exe]
            if ($prop) { $layer = [string]$prop.Value }
        } catch {}
        if ([string]::IsNullOrWhiteSpace($layer)) { continue }
        $layer = [regex]::Replace($layer, 'DISABLEDXMAXIMIZEDWINDOWEDMODE', '')
        $layer = ([regex]::Replace($layer, '\s+', ' ')).Trim()
        if ($layer -eq '' -or $layer -eq '~') {
            Remove-ItemProperty -Path $layerKey -Name $exe -ErrorAction SilentlyContinue
        } else {
            New-ItemProperty -Path $layerKey -Name $exe -Value $layer -PropertyType String -Force | Out-Null
        }
    }
}
Write-Ok "Убрал режим, из-за которого вкладки поверх игры становятся чёрными"

function Set-AttrValue {
    param($Parent, [string]$Name, [string]$Value)
    $node = $null
    foreach ($child in @($Parent.ChildNodes)) {
        if ($child.NodeType -eq [System.Xml.XmlNodeType]::Element -and $child.LocalName -eq $Name) {
            $node = $child
            break
        }
    }
    if (-not $node) {
        $node = $Parent.OwnerDocument.CreateElement($Name)
        [void]$Parent.AppendChild($node)
    }
    $node.SetAttribute('value', $Value)
}

$settingsPath = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Rockstar Games\GTA V\settings.xml'
if (Test-Path -LiteralPath $settingsPath) {
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    Copy-Item -LiteralPath $settingsPath -Destination "$settingsPath.bak-$stamp" -Force
    attrib.exe -R $settingsPath | Out-Null
    try {
        $doc = New-Object System.Xml.XmlDocument
        $doc.PreserveWhitespace = $true
        $doc.Load($settingsPath)
        $video = $null
        foreach ($child in @($doc.DocumentElement.ChildNodes)) {
            if ($child.LocalName -eq 'video') { $video = $child; break }
        }
        if (-not $video) {
            $video = $doc.CreateElement('video')
            [void]$doc.DocumentElement.AppendChild($video)
        }
        Set-AttrValue -Parent $video -Name 'Windowed' -Value '2'
        Set-AttrValue -Parent $video -Name 'VSync' -Value '0'
        Set-AttrValue -Parent $video -Name 'PauseOnFocusLoss' -Value '0'
        $xml = $doc.OuterXml
        if ($xml -notmatch '(?s)^\s*<\?xml') {
            $xml = "<?xml version=`"1.0`" encoding=`"UTF-8`"?>`r`n" + $xml
        }
        $utf8 = New-Object System.Text.UTF8Encoding $false
        [System.IO.File]::WriteAllText($settingsPath, $xml, $utf8)
        Write-Ok "Режим экрана: на весь экран без рамок, не в окне"
    } catch {
        Write-Warn "settings.xml не смог поправить. Копия сохранена."
    }
} else {
    Write-Warn "settings.xml ещё нет. Запусти игру один раз через Rockstar или Steam, потом снова этот файл."
}

$utf8cmd = New-Object System.Text.UTF8Encoding $false
foreach ($exe in $found) {
    $cmdPath = Join-Path (Split-Path -Parent $exe) 'commandline.txt'
    $lines = @()
    if (Test-Path -LiteralPath $cmdPath) {
        if (-not (Test-Path -LiteralPath ($cmdPath + '.bak'))) {
            Copy-Item -LiteralPath $cmdPath -Destination ($cmdPath + '.bak') -Force
        }
        foreach ($line in @(Get-Content -LiteralPath $cmdPath -ErrorAction SilentlyContinue)) {
            $clean = [regex]::Replace($line, '(?i)(^|\s)-(fullscreen|windowed)(\s|$)', ' ')
            $clean = ([regex]::Replace($clean, '\s+', ' ')).Trim()
            if ($clean) { $lines += $clean }
        }
    }
    $flat = ($lines -join ' ')
    foreach ($flag in @('-DX11', '-borderless')) {
        if ($flat -notmatch [regex]::Escape($flag)) {
            $lines += $flag
            $flat = ($lines -join ' ')
        }
    }
    [System.IO.File]::WriteAllLines($cmdPath, $lines, $utf8cmd)
    Write-Ok "Убрал принудительное окно: $cmdPath"
}

if ($found.Count -eq 0) {
    Write-Warn "Игру не запустил: не нашёл файл GTA5.exe."
    exit 1
}

$steamExe = $found | Where-Object { $_ -match '\\steamapps\\' } | Select-Object -First 1
Write-Host ""
Write-Host "Запускаю игру обычным способом, без внедрения в процесс." -ForegroundColor Cyan
if ($steamExe) {
    Start-Process "steam://rungameid/271590"
    Write-Ok "Старт через Steam"
} else {
    $dir = Split-Path -Parent $found[0]
    $play = Join-Path $dir 'PlayGTAV.exe'
    if (Test-Path -LiteralPath $play) {
        Start-Process -FilePath $play
        Write-Ok "Старт через Rockstar Launcher"
    } else {
        Start-Process -FilePath $found[0]
        Write-Ok "Старт GTA5.exe"
    }
}
exit 0
