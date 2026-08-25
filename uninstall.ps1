<#
.SYNOPSIS
    Desinstalador do GitGM para Windows (Nivel de Usuario).
.DESCRIPTION
    Remove o GitGM de %LOCALAPPDATA%\Programs\gitgm, remove do PATH do usuario
    e desfaz a integracao com o Git.
.PARAMETER Purge
    Remove tambem as configuracoes, chaves e remotes em ~/.gitgm.
#>
[CmdletBinding()]
param (
    [switch]$Purge
)

$ErrorActionPreference = "Stop"

function Write-Info([string]$Message) {
    Write-Host "[i] $Message" -ForegroundColor Cyan
}

function Write-Success([string]$Message) {
    Write-Host "[OK] $Message" -ForegroundColor Green
}

function Write-Warn([string]$Message) {
    Write-Host "[!] $Message" -ForegroundColor Yellow
}

Write-Host ""
Write-Host "=== Desinstalador do GitGM ===" -ForegroundColor Magenta
Write-Host ""

$UserHome = [Environment]::GetFolderPath("UserProfile")
$LocalAppData = [Environment]::GetFolderPath("LocalApplicationData")
$TargetAppDir = Join-Path (Join-Path $LocalAppData "Programs") "gitgm"
$TargetBaseDir = Join-Path $UserHome ".gitgm"

# 1. Remover do PATH do Usuario
$UserPath = [Environment]::GetEnvironmentVariable("Path", "User")
if (-not [string]::IsNullOrWhiteSpace($UserPath)) {
    $PathEntries = $UserPath -split ';' | Where-Object { 
        $entry = $_.TrimEnd('\')
        $entry -ne $TargetAppDir.TrimEnd('\') -and $entry -ne $PSScriptRoot.TrimEnd('\') -and -not [string]::IsNullOrWhiteSpace($_)
    }
    $NewPath = $PathEntries -join ';'
    [Environment]::SetEnvironmentVariable("Path", $NewPath, "User")
    Write-Success "GitGM removido do PATH do usuario."
}

# 2. Remover alias do Git
try {
    $currentAlias = git config --global --get alias.gm 2>$null
    if ($currentAlias -eq "!gitgm") {
        git config --global --unset alias.gm
        Write-Success "Alias 'git gm' removido do Git."
    }
} catch {}

# 3. Remover arquivos do App
if (Test-Path $TargetAppDir) {
    Remove-Item $TargetAppDir -Recurse -Force
    Write-Success "Arquivos da aplicacao removidos de $TargetAppDir."
}

# 4. Tratar dados de configuracao e remotes
if ($Purge) {
    if (Test-Path $TargetBaseDir) {
        Remove-Item $TargetBaseDir -Recurse -Force
        Write-Success "Diretorio de dados ~/.gitgm removido com sucesso."
    }
} else {
    Write-Info "Seus repositorios locais e configuracoes em '$TargetBaseDir' foram preservados."
    Write-Info "Caso deseje remover tudo, execute: .\uninstall.ps1 -Purge"
}

Write-Host ""
Write-Success "Desinstalacao concluida!"
Write-Host ""
