<#
.SYNOPSIS
    Instalador do GitGM para Windows (Nivel de Usuario).
.DESCRIPTION
    Instala o GitGM em %LOCALAPPDATA%\Programs\gitgm, adiciona ao PATH do usuario
    e configura a integracao com o Git (git gm). Nao requer privilegios de administrador.
.PARAMETER InPlace
    Se especificado, nao copia arquivos e usa a pasta atual como local de instalacao no PATH.
.PARAMETER NoSetup
    Nao executa o assistente 'gitgm setup' ao finalizar.
.PARAMETER NoAlias
    Nao cria o alias 'git gm' no git global.
#>
[CmdletBinding()]
param (
    [switch]$InPlace,
    [switch]$NoSetup,
    [switch]$NoAlias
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

function Write-ErrorMsg([string]$Message) {
    Write-Host "[GitGM Erro] $Message" -ForegroundColor Red
}

Write-Host ""
Write-Host "=== Instalador do GitGM (Nivel de Usuario) ===" -ForegroundColor Magenta
Write-Host ""

# 1. Verificar Git
try {
    $null = Get-Command git -ErrorAction Stop
} catch {
    Write-ErrorMsg "Git nao encontrado no PATH. Instale o Git for Windows antes de continuar."
    exit 1
}

# 2. Definir pastas de origem e destino
$SourceDir = $PSScriptRoot
$LocalAppData = [Environment]::GetFolderPath("LocalApplicationData")
$TargetAppDir = Join-Path (Join-Path $LocalAppData "Programs") "gitgm"

if ($InPlace) {
    $InstallDir = $SourceDir
    Write-Info "Modo In-Place ativado: usando '$InstallDir'"
} else {
    $InstallDir = $TargetAppDir
    Write-Info "Instalando em '$InstallDir'..."
    
    if (-not (Test-Path $TargetAppDir)) {
        $null = New-Item -ItemType Directory -Path $TargetAppDir -Force
    }

    # Copia arquivos raiz
    Copy-Item (Join-Path $SourceDir "gitgm.cmd") -Destination $TargetAppDir -Force
    Copy-Item (Join-Path $SourceDir "gitgm.sh") -Destination $TargetAppDir -Force
    Copy-Item (Join-Path $SourceDir "gitgm") -Destination $TargetAppDir -Force
    if (Test-Path (Join-Path $SourceDir "README.md")) {
        Copy-Item (Join-Path $SourceDir "README.md") -Destination $TargetAppDir -Force
    }
    if (Test-Path (Join-Path $SourceDir "LICENSE")) {
        Copy-Item (Join-Path $SourceDir "LICENSE") -Destination $TargetAppDir -Force
    }

    # Copia pasta bin
    $TargetBinDir = Join-Path $TargetAppDir "bin"
    if (-not (Test-Path $TargetBinDir)) {
        $null = New-Item -ItemType Directory -Path $TargetBinDir -Force
    }
    Copy-Item (Join-Path $SourceDir "bin\*") -Destination $TargetBinDir -Recurse -Force
    
    Write-Success "Arquivos instalados com sucesso."
}

# 3. Adicionar ao PATH do Usuario (Sem precisar de Admin)
Write-Info "Configurando PATH do usuario..."
$UserPath = [Environment]::GetEnvironmentVariable("Path", "User")
if ($null -eq $UserPath) { $UserPath = "" }

$PathEntries = $UserPath -split ';' | Where-Object { $_ -ne "" }
$NormalizedInstall = $InstallDir.TrimEnd('\')

$AlreadyInPath = $false
foreach ($Entry in $PathEntries) {
    if ($Entry.TrimEnd('\').Equals($NormalizedInstall, [System.StringComparison]::OrdinalIgnoreCase)) {
        $AlreadyInPath = $true
        break
    }
}

if (-not $AlreadyInPath) {
    $NewPath = if ([string]::IsNullOrWhiteSpace($UserPath)) { $NormalizedInstall } else { "$UserPath;$NormalizedInstall" }
    [Environment]::SetEnvironmentVariable("Path", $NewPath, "User")
    $env:Path = "$env:Path;$NormalizedInstall"
    Write-Success "Adicionado ao PATH do usuario: $NormalizedInstall"
} else {
    Write-Success "Diretorio ja esta configurado no PATH do usuario."
}

# 4. Configurar alias do Git (git gm ...)
if (-not $NoAlias) {
    try {
        git config --global alias.gm "!gitgm"
        Write-Success "Alias do Git configurado: 'git gm' -> 'gitgm'"
    } catch {
        Write-Warn "Nao foi possivel configurar o alias 'git gm' globalmente."
    }
}

Write-Host ""
Write-Success "Instalacao do GitGM concluida com sucesso!"
Write-Host "Voce ja pode usar 'gitgm' ou 'git gm' no seu terminal." -ForegroundColor Green
Write-Host ""

# 5. Executar setup inicial se desejado
if (-not $NoSetup) {
    Write-Info "Iniciando assistente de configuracao do GitGM (setup)..."
    & (Join-Path $InstallDir "gitgm.cmd") setup
}
