# Construit le dossier WallPlay de Mari0 : dist\mari0
#   game.json, world.json, cover.svg   le manifeste, le monde d'exemple, la jaquette
#   bin\                               LÖVE 11.5 et toutes ses DLL (WallPlay ne fournit rien)
#   game\                              le code et les ressources de Mari0
# Puis, dans WallPlay : « Installer depuis un dossier… » et choisir dist\mari0 (ou le .zip).

param(
    [string]$LovePath = "C:\Program Files\LOVE",
    [switch]$Zip
)

$ErrorActionPreference = "Stop"
$here = $PSScriptRoot
$source = Join-Path (Split-Path $here -Parent) "mari0"
$dist = Join-Path $here "dist\mari0"

if (-not (Test-Path (Join-Path $LovePath "love.exe"))) {
    throw "LÖVE 11.5 introuvable dans $LovePath (winget install Love2d.Love2d --version 11.5)"
}

if (Test-Path $dist) { Remove-Item -Recurse -Force $dist }
New-Item -ItemType Directory -Force (Join-Path $dist "bin") | Out-Null
New-Item -ItemType Directory -Force (Join-Path $dist "game") | Out-Null

Copy-Item (Join-Path $here "game.json"), (Join-Path $here "world.json"), (Join-Path $here "cover.svg") $dist

# LÖVE : l'exécutable, ses DLL et sa licence
Get-ChildItem $LovePath -File | Where-Object { $_.Extension -in ".exe", ".dll", ".txt" -and $_.Name -notlike "Uninstall*" } |
    Copy-Item -Destination (Join-Path $dist "bin")

# Mari0 : tout sauf l'historique git et les fichiers de développement
Get-ChildItem $source -Force | Where-Object { $_.Name -notin ".git", "_DO_NOT_INCLUDE", ".github", "makelove.toml" } |
    Copy-Item -Destination (Join-Path $dist "game") -Recurse

Write-Host "Jeu WallPlay construit dans $dist"

if ($Zip) {
    $zipPath = Join-Path $here "dist\mari0-wallplay.zip"
    if (Test-Path $zipPath) { Remove-Item -Force $zipPath }
    Compress-Archive -Path (Join-Path $dist "*") -DestinationPath $zipPath
    Write-Host "Archive : $zipPath"
}
