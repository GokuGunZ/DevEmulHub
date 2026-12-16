# Compiles DevEmulHub, installs it in the data folder and creates a desktop shortcut.
# Safe to run again after changes: projects, builds and sessions are kept.
param(
    [string]$Root = (Join-Path $HOME 'DevEmulHub'),
    [int]$Port = 8800
)

$ErrorActionPreference = 'Stop'
$binDir = Join-Path $Root 'bin'
$exe = Join-Path $binDir 'devemulhub.exe'

foreach ($tool in 'git', 'flutter', 'dart') {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
        throw "'$tool' non trovato nel PATH. I requisiti sono elencati nel README."
    }
}
New-Item -ItemType Directory -Force $binDir | Out-Null

Push-Location $PSScriptRoot
try {
    dart pub get | Out-Null
    dart compile exe bin\devemulhub.dart -o $exe
    if ($LASTEXITCODE -ne 0) { throw 'Compilazione fallita. Se DevEmulHub e'' aperto, chiudilo e riprova.' }
    Copy-Item web $binDir -Recurse -Force
    Copy-Item projects.example.json $Root -Force
    $icon = Join-Path $binDir 'devemulhub.ico'
    Copy-Item devemulhub.ico $icon -Force
} finally { Pop-Location }

# PowerShell only hides the console: closing the window ends everything.
$shortcutPath = Join-Path ([Environment]::GetFolderPath('Desktop')) 'DevEmulHub.lnk'
$shortcut = (New-Object -ComObject WScript.Shell).CreateShortcut($shortcutPath)
$shortcut.TargetPath = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
$shortcut.Arguments = "-NoProfile -WindowStyle Hidden -Command `"& '$exe' '--root=$Root' '--port=$Port'`""
$shortcut.WorkingDirectory = $Root
$shortcut.IconLocation = $icon
$shortcut.WindowStyle = 7
$shortcut.Save()

Write-Host "Installato in $Root, collegamento: $shortcutPath"
if (-not (Test-Path (Join-Path $Root 'projects.json'))) {
    Write-Host "Prossimo passo: crea $Root\projects.json partendo da projects.example.json."
}
