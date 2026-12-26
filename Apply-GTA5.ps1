#requires -Version 5.1
$ErrorActionPreference = 'Continue'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}

function Write-Step([string]$Text) {
    Write-Host ""
    Write-Host "== $Text" -ForegroundColor Cyan
}

function Write-Ok([string]$Text) {
    Write-Host "  OK  $Text" -ForegroundColor Green
}

function Write-Warn([string]$Text) {
    Write-Host "  !!  $Text" -ForegroundColor Yellow
}

Write-Host ""
Write-Host "GTA 5 Legacy: высокая картинка и больше FPS" -ForegroundColor White
Write-Host "Игра должна быть закрыта. Ноутбук — от зарядки." -ForegroundColor DarkGray

$running = Get-Process -Name 'GTA5','GTA5_Enhanced' -ErrorAction SilentlyContinue
if ($running) {
    Write-Warn "GTA 5 сейчас запущена. Закрой игру и запусти этот файл ещё раз."
    exit 1
}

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

function New-BaseDocument {
    $doc = New-Object System.Xml.XmlDocument
    $decl = $doc.CreateXmlDeclaration('1.0', 'UTF-8', $null)
    [void]$doc.AppendChild($decl)
    $settings = $doc.CreateElement('Settings')
    [void]$doc.AppendChild($settings)
    $ver = $doc.CreateElement('version')
    $ver.SetAttribute('value', '27')
    [void]$settings.AppendChild($ver)
    $src = $doc.CreateElement('configSource')
    $src.InnerText = 'SMC_AUTO'
    [void]$settings.AppendChild($src)
    foreach ($section in @('graphics', 'system', 'audio', 'video')) {
        [void]$settings.AppendChild($doc.CreateElement($section))
    }
    [void]$settings.AppendChild($doc.CreateElement('VideoCardDescription'))
    return $doc
}

function Get-ChildElement($Parent, [string]$Name) {
    foreach ($child in @($Parent.ChildNodes)) {
        if ($child.NodeType -eq [System.Xml.XmlNodeType]::Element -and $child.LocalName -eq $Name) {
            return $child
        }
    }
    return $null
}

Write-Step "Ищу GTA5.exe (Legacy)"

$found = New-Object System.Collections.Generic.List[string]

function Add-Exe([string]$Path) {
    if (-not $Path) { return }
    $full = $Path
    try { $full = [System.IO.Path]::GetFullPath($Path) } catch { return }
    if ($full -match 'Enhanced') { return }
    if (-not (Test-Path -LiteralPath $full)) { return }
    if ([System.IO.Path]::GetFileName($full) -ne 'GTA5.exe') { return }
    if (-not $found.Contains($full)) { [void]$found.Add($full) }
}

$fixed = @(
    "${env:ProgramFiles}\Rockstar Games\Grand Theft Auto V\GTA5.exe",
    "${env:ProgramFiles(x86)}\Rockstar Games\Grand Theft Auto V\GTA5.exe",
    "${env:ProgramFiles}\Epic Games\GTAV\GTA5.exe",
    "${env:ProgramFiles(x86)}\Steam\steamapps\common\Grand Theft Auto V\GTA5.exe",
    "${env:ProgramFiles}\Steam\steamapps\common\Grand Theft Auto V\GTA5.exe"
)
foreach ($p in $fixed) { Add-Exe $p }

$vdfList = @(
    "${env:ProgramFiles(x86)}\Steam\steamapps\libraryfolders.vdf",
    "${env:ProgramFiles}\Steam\steamapps\libraryfolders.vdf",
    "$env:USERPROFILE\Steam\steamapps\libraryfolders.vdf"
)
foreach ($vdf in $vdfList) {
    if (-not (Test-Path -LiteralPath $vdf)) { continue }
    $text = Get-Content -LiteralPath $vdf -Raw -ErrorAction SilentlyContinue
    if (-not $text) { continue }
    $vdfHits = [regex]::Matches($text, '"path"\s+"([^"]+)"')
    foreach ($m in $vdfHits) {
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
    if ($app.InstallLocation) {
        Add-Exe (Join-Path $app.InstallLocation 'GTA5.exe')
    }
}

$drives = @(Get-PSDrive -PSProvider FileSystem | Where-Object { $_.Root -match '^[A-Z]:\\$' -and $_.Used -gt 0 })
$tails = @(
    'SteamLibrary\steamapps\common\Grand Theft Auto V\GTA5.exe',
    'Steam\steamapps\common\Grand Theft Auto V\GTA5.exe',
    'Games\Grand Theft Auto V\GTA5.exe',
    'Games\Steam\steamapps\common\Grand Theft Auto V\GTA5.exe',
    'Program Files\Rockstar Games\Grand Theft Auto V\GTA5.exe',
    'Program Files (x86)\Steam\steamapps\common\Grand Theft Auto V\GTA5.exe'
)
foreach ($d in $drives) {
    foreach ($tail in $tails) {
        Add-Exe (Join-Path $d.Root $tail)
    }
}

if ($found.Count -eq 0) {
    Write-Warn "GTA5.exe не найден. Настройки игры всё равно запишу, но видеокарту Windows сам не переключу."
    Write-Warn "Если игра стоит в необычной папке, напиши путь к GTA5.exe."
} else {
    foreach ($exe in $found) { Write-Ok $exe }
}

Write-Step "Видеокарта NVIDIA и питание"

$gpuReg = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
if (-not (Test-Path $gpuReg)) { New-Item -Path $gpuReg -Force | Out-Null }
foreach ($exe in $found) {
    $current = ''
    try {
        $prop = (Get-ItemProperty -Path $gpuReg -ErrorAction SilentlyContinue).PSObject.Properties[$exe]
        if ($prop) { $current = [string]$prop.Value }
    } catch {}
    if ($current -match 'GpuPreference=\d') {
        $updated = [regex]::Replace($current, 'GpuPreference=\d', 'GpuPreference=2')
    } elseif ([string]::IsNullOrWhiteSpace($current)) {
        $updated = 'GpuPreference=2;'
    } else {
        $updated = ($current.TrimEnd(';') + ';GpuPreference=2;')
    }
    if ($updated -match 'SwapEffectUpgradeEnable=\d') {
        $updated = [regex]::Replace($updated, 'SwapEffectUpgradeEnable=\d', 'SwapEffectUpgradeEnable=0')
    } else {
        $updated = $updated.TrimEnd(';') + ';SwapEffectUpgradeEnable=0;'
    }
    New-ItemProperty -Path $gpuReg -Name $exe -Value $updated -PropertyType String -Force | Out-Null
    Write-Ok "Windows будет запускать игру на дискретной NVIDIA, без чёрных окон"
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
Write-Ok "Выключена оптимизация оконных игр Windows, из-за неё GTA вылетает"

$layerKey = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers'
if (-not (Test-Path $layerKey)) { New-Item -Path $layerKey -Force | Out-Null }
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
    Write-Ok "Убрал режим, из-за которого вкладки поверх игры чернеют"
}

foreach ($exe in $found) {
    $dir = Split-Path -Parent $exe
    $cmdPath = Join-Path $dir 'commandline.txt'
    $wanted = @('-DX11', '-borderless', '-ignoreDifferentVideoCard')
    $lines = @()
    if (Test-Path -LiteralPath $cmdPath) {
        Copy-Item -LiteralPath $cmdPath -Destination ($cmdPath + '.bak') -Force
        $rawLines = @(Get-Content -LiteralPath $cmdPath -ErrorAction SilentlyContinue)
        foreach ($line in $rawLines) {
            $clean = [regex]::Replace($line, '(?i)(^|\s)-(fullscreen|windowed)(\s|$)', ' ')
            $clean = ([regex]::Replace($clean, '\s+', ' ')).Trim()
            if ($clean) { $lines += $clean }
        }
    }
    $flat = ($lines -join ' ')
    foreach ($flag in $wanted) {
        if ($flat -notmatch [regex]::Escape($flag)) {
            $lines += $flag
            $flat = ($lines -join ' ')
        }
    }
    $utf8 = New-Object System.Text.UTF8Encoding $false
    [System.IO.File]::WriteAllLines($cmdPath, $lines, $utf8)
    Write-Ok "Параметры запуска: $cmdPath"
}

$powerOk = $true
& powercfg.exe /setactive SCHEME_MAX | Out-Null
if ($LASTEXITCODE -ne 0) {
    & powercfg.exe /setactive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c | Out-Null
    if ($LASTEXITCODE -ne 0) { $powerOk = $false }
}
& powercfg.exe /setacvalueindex SCHEME_CURRENT SUB_PROCESSOR PROCTHROTTLEMIN 100 | Out-Null
& powercfg.exe /setacvalueindex SCHEME_CURRENT SUB_PROCESSOR PROCTHROTTLEMAX 100 | Out-Null
& powercfg.exe /setacvalueindex SCHEME_CURRENT SUB_PCIEXPRESS ASPM 0 | Out-Null
& powercfg.exe /setactive SCHEME_CURRENT | Out-Null
if ($powerOk) {
    Write-Ok "От сети: высокая производительность, процессор не занижается"
} else {
    Write-Warn "Схему питания не сменил. Запусти файл от имени администратора, если FPS всё ещё упирается в питание."
}

$gameBar = 'HKCU:\Software\Microsoft\GameBar'
if (-not (Test-Path $gameBar)) { New-Item -Path $gameBar -Force | Out-Null }
New-ItemProperty -Path $gameBar -Name 'AutoGameModeEnabled' -Value 1 -PropertyType DWord -Force | Out-Null
Write-Ok "Игровой режим Windows включён"

$dvr1 = 'HKCU:\System\GameConfigStore'
$dvr2 = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR'
if (-not (Test-Path $dvr1)) { New-Item -Path $dvr1 -Force | Out-Null }
if (-not (Test-Path $dvr2)) { New-Item -Path $dvr2 -Force | Out-Null }
New-ItemProperty -Path $dvr1 -Name 'GameDVR_Enabled' -Value 0 -PropertyType DWord -Force | Out-Null
New-ItemProperty -Path $dvr2 -Name 'AppCaptureEnabled' -Value 0 -PropertyType DWord -Force | Out-Null
Write-Ok "Фоновая запись Xbox выключена"

Write-Step "Настройки графики GTA 5 Legacy"

$docs = [Environment]::GetFolderPath('MyDocuments')
$gtaDir = Join-Path $docs 'Rockstar Games\GTA V'
if (-not (Test-Path -LiteralPath $gtaDir)) { New-Item -ItemType Directory -Path $gtaDir -Force | Out-Null }
$settingsPath = Join-Path $gtaDir 'settings.xml'

$graphicsValues = [ordered]@{
    Tessellation              = '2'
    LodScale                  = '0.800000'
    PedLodBias                = '0.200000'
    VehicleLodBias            = '0.000000'
    ShadowQuality             = '2'
    ReflectionQuality         = '2'
    ReflectionMSAA            = '0'
    SSAO                      = '2'
    AnisotropicFiltering      = '16'
    MSAA                      = '0'
    MSAAFragments             = '0'
    MSAAQuality               = '0'
    SamplingMode              = '0'
    TextureQuality            = '2'
    ParticleQuality           = '2'
    WaterQuality              = '2'
    GrassQuality              = '2'
    ShaderQuality             = '2'
    Shadow_SoftShadows        = '2'
    UltraShadows_Enabled      = 'false'
    Shadow_ParticleShadows    = 'true'
    Shadow_Distance           = '0.000000'
    Shadow_LongShadows        = 'false'
    Shadow_SplitZStart        = '0.930000'
    Shadow_SplitZEnd          = '0.890000'
    Shadow_aircraftExpWeight  = '0.990000'
    Shadow_DisableScreenSizeCheck = 'false'
    Reflection_MipBlur        = 'true'
    FXAA_Enabled              = 'true'
    TXAA_Enabled              = 'false'
    Lighting_FogVolumes       = 'false'
    Shader_SSA                = 'true'
    DX_Version                = '2'
    CityDensity               = '0.800000'
    PedVarietyMultiplier      = '0.800000'
    VehicleVarietyMultiplier  = '0.800000'
    PostFX                    = '2'
    DoF                       = 'false'
    HdStreamingInFlight       = 'true'
    MaxLodScale               = '0.000000'
    MotionBlurStrength        = '0.000000'
}

$createdNew = $false
$doc = $null
if (Test-Path -LiteralPath $settingsPath) {
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $bak = "$settingsPath.bak-$stamp"
    Copy-Item -LiteralPath $settingsPath -Destination $bak -Force
    Write-Ok "Резервная копия: $bak"
    try {
        Unblock-File -LiteralPath $settingsPath -ErrorAction SilentlyContinue
        attrib.exe -R $settingsPath | Out-Null
        $doc = New-Object System.Xml.XmlDocument
        $doc.PreserveWhitespace = $true
        $doc.Load($settingsPath)
    } catch {
        Write-Warn "Старый settings.xml не читается, запишу новый. Копия уже сохранена."
        $doc = $null
    }
}

if (-not $doc -or -not $doc.DocumentElement) {
    $doc = New-BaseDocument
    $createdNew = $true
}

$settings = $doc.DocumentElement
$graphics = Get-ChildElement $settings 'graphics'
if (-not $graphics) {
    $graphics = $doc.CreateElement('graphics')
    [void]$settings.AppendChild($graphics)
}
foreach ($key in $graphicsValues.Keys) {
    Set-AttrValue -Parent $graphics -Name $key -Value $graphicsValues[$key]
}

$video = Get-ChildElement $settings 'video'
if (-not $video) {
    $video = $doc.CreateElement('video')
    [void]$settings.AppendChild($video)
}
Set-AttrValue -Parent $video -Name 'VSync' -Value '0'
Set-AttrValue -Parent $video -Name 'Windowed' -Value '2'
Set-AttrValue -Parent $video -Name 'PauseOnFocusLoss' -Value '0'

if ($createdNew) {
    $nv = Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match 'NVIDIA' } |
        Select-Object -First 1
    $width = 1920
    $height = 1080
    $refresh = 60
    $gpuName = 'NVIDIA'
    if ($nv) {
        if ($nv.CurrentHorizontalResolution) { $width = [int]$nv.CurrentHorizontalResolution }
        if ($nv.CurrentVerticalResolution) { $height = [int]$nv.CurrentVerticalResolution }
        if ($nv.CurrentRefreshRate -and [int]$nv.CurrentRefreshRate -gt 1) { $refresh = [int]$nv.CurrentRefreshRate }
        if ($nv.Name) { $gpuName = [string]$nv.Name }
    }
    Set-AttrValue -Parent $video -Name 'AdapterIndex' -Value '0'
    Set-AttrValue -Parent $video -Name 'OutputIndex' -Value '0'
    Set-AttrValue -Parent $video -Name 'ScreenWidth' -Value "$width"
    Set-AttrValue -Parent $video -Name 'ScreenHeight' -Value "$height"
    Set-AttrValue -Parent $video -Name 'RefreshRate' -Value "$refresh"
    Set-AttrValue -Parent $video -Name 'Stereo' -Value '0'
    Set-AttrValue -Parent $video -Name 'Convergence' -Value '0.100000'
    Set-AttrValue -Parent $video -Name 'Separation' -Value '1.000000'
    Set-AttrValue -Parent $video -Name 'AspectRatio' -Value '0'
    $card = Get-ChildElement $settings 'VideoCardDescription'
    if (-not $card) {
        $card = $doc.CreateElement('VideoCardDescription')
        [void]$settings.AppendChild($card)
    }
    $card.InnerText = $gpuName
    $system = Get-ChildElement $settings 'system'
    if ($system -and -not $system.HasChildNodes) {
        Set-AttrValue -Parent $system -Name 'numBytesPerReplayBlock' -Value '9000000'
        Set-AttrValue -Parent $system -Name 'numReplayBlocks' -Value '30'
        Set-AttrValue -Parent $system -Name 'maxSizeOfStreamingReplay' -Value '1024'
        Set-AttrValue -Parent $system -Name 'maxFileStoreSize' -Value '65536'
    }
    $audio = Get-ChildElement $settings 'audio'
    if ($audio) { Set-AttrValue -Parent $audio -Name 'Audio3d' -Value 'false' }
    Write-Ok "Новый конфиг: ${width}x${height} @ ${refresh} Гц, карта $gpuName"
} else {
    Write-Ok "Разрешение и герцовку не трогал. Режим: на весь экран без окна, VSync выключен"
}

$settingsXml = $doc.OuterXml
if ($settingsXml -notmatch '(?s)^\s*<\?xml') {
    $settingsXml = "<?xml version=`"1.0`" encoding=`"UTF-8`"?>`r`n" + $settingsXml
}
$utf8bom = New-Object System.Text.UTF8Encoding $false
[System.IO.File]::WriteAllText($settingsPath, $settingsXml, $utf8bom)
attrib.exe -R $settingsPath | Out-Null
Write-Ok $settingsPath

Write-Step "Готово"
Write-Host "  Картинка остаётся высокой: текстуры, шейдеры, вода, FXAA, трава, тени." -ForegroundColor White
Write-Host "  Снято то, что режет FPS почти без пользы: MSAA, VSync, дальняя дальность, длинные тени." -ForegroundColor White
Write-Host ""
Write-Host "Остался один пункт, его файл нажать не может:" -ForegroundColor Yellow
Write-Host "  NVIDIA App -> Графика -> GTA5.exe -> электропитание -> максимальная производительность." -ForegroundColor Yellow
Write-Host "Играй от зарядки. Первые 10 минут после этого возможны мелкие рывки (шейдеры)." -ForegroundColor DarkGray
exit 0
