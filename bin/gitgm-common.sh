#!/bin/sh
# ==============================================================================
# GitGM - Common Library & Configuration Manager
# ==============================================================================

# Cores e Formatação para Terminal
if [ -t 1 ] && [ -z "$NO_COLOR" ]; then
    C_RESET="\033[0m"
    C_BOLD="\033[1m"
    C_DIM="\033[2m"
    C_RED="\033[31m"
    C_GREEN="\033[32m"
    C_YELLOW="\033[33m"
    C_BLUE="\033[34m"
    C_MAGENTA="\033[35m"
    C_CYAN="\033[36m"
else
    C_RESET=""
    C_BOLD=""
    C_DIM=""
    C_RED=""
    C_GREEN=""
    C_YELLOW=""
    C_BLUE=""
    C_MAGENTA=""
    C_CYAN=""
fi

log_info() {
    printf "${C_BLUE}ℹ %s${C_RESET}\n" "$*"
}

log_step() {
    printf "${C_CYAN}➜ %s${C_RESET}\n" "$*"
}

log_success() {
    printf "${C_GREEN}✔ %s${C_RESET}\n" "$*"
}

log_warn() {
    printf "${C_YELLOW}⚠ %s${C_RESET}\n" "$*" >&2
}

log_error() {
    printf "${C_RED}${C_BOLD}✖ [GitGM ERRO] %s${C_RESET}\n" "$*" >&2
}

log_header() {
    printf "\n${C_BOLD}${C_MAGENTA}=== %s ===${C_RESET}\n" "$*"
}

# Normaliza caminhos (converte barras invertidas do Windows para barras normais)
normalize_path() {
    echo "$1" | tr '\\' '/' | sed 's:/*$::'
}

# Função utilitária para avaliar booleanos
is_true() {
    case "$1" in
        [tT][rR][uU][eE]|1|[yY][eE][sS]|[sS][iI][mM]|[sS]|[yY]) return 0 ;;
        *) return 1 ;;
    esac
}

# Diretório base do GitGM (~/.gitgm por padrão ou customizado via variável de ambiente)
GITGM_HOME_DIR="${GITGM_HOME_DIR:-"${HOME}/.gitgm"}"
GITGM_CONFIG_FILE="${GITGM_CONFIG_FILE:-"${GITGM_HOME_DIR}/config"}"

# Se estiver dentro de um repositório Git com config dedicada configurada
if command -v git >/dev/null 2>&1; then
    _GIT_CUSTOM_CONFIG=$(git config gitgm.configfile 2>/dev/null || true)
    if [ -n "$_GIT_CUSTOM_CONFIG" ] && [ -f "$_GIT_CUSTOM_CONFIG" ]; then
        GITGM_CONFIG_FILE="$_GIT_CUSTOM_CONFIG"
    fi
fi

# Salva variáveis passadas explicitamente pelo ambiente para manter precedência
_ENV_HOME="$GITGM_HOME_DIR"
_ENV_CONFIG="$GITGM_CONFIG_FILE"
_ENV_CLOUD="$GITGM_CLOUD_DIR"
_ENV_REMOTES="$GITGM_REMOTES_DIR"
_ENV_PASS="$GITGM_PASS_FILE"
_ENV_CIPHER="$GITGM_CIPHER"
_ENV_ENCRYPTION="$GITGM_ENCRYPTION"
_ENV_USE_PASS="$GITGM_USE_PASS_FILE"

# Carrega arquivo de configuração se existir
if [ -f "$GITGM_CONFIG_FILE" ]; then
    # shellcheck source=/dev/null
    . "$GITGM_CONFIG_FILE"
fi

# Restaura variáveis de ambiente explícitas (ambiente tem precedência)
[ -n "$_ENV_HOME" ] && GITGM_HOME_DIR="$_ENV_HOME"
[ -n "$_ENV_CONFIG" ] && GITGM_CONFIG_FILE="$_ENV_CONFIG"
[ -n "$_ENV_CLOUD" ] && GITGM_CLOUD_DIR="$_ENV_CLOUD"
[ -n "$_ENV_REMOTES" ] && GITGM_REMOTES_DIR="$_ENV_REMOTES"
[ -n "$_ENV_PASS" ] && GITGM_PASS_FILE="$_ENV_PASS"
[ -n "$_ENV_CIPHER" ] && GITGM_CIPHER="$_ENV_CIPHER"
[ -n "$_ENV_ENCRYPTION" ] && GITGM_ENCRYPTION="$_ENV_ENCRYPTION"
[ -n "$_ENV_USE_PASS" ] && GITGM_USE_PASS_FILE="$_ENV_USE_PASS"

# Define valores padrão caso não estejam no config nem no ambiente
GITGM_CLOUD_DIR="${GITGM_CLOUD_DIR:-"G:/Meu Drive/gitgm-cloud"}"
GITGM_REMOTES_DIR="${GITGM_REMOTES_DIR:-"${GITGM_HOME_DIR}/remotes"}"
GITGM_PASS_FILE="${GITGM_PASS_FILE:-"${GITGM_HOME_DIR}/passphrase"}"
GITGM_CIPHER="${GITGM_CIPHER:-"AES256"}"
GITGM_ENCRYPTION="${GITGM_ENCRYPTION:-"true"}"
GITGM_USE_PASS_FILE="${GITGM_USE_PASS_FILE:-"true"}"

GITGM_HOME_DIR=$(normalize_path "$GITGM_HOME_DIR")
GITGM_CONFIG_FILE=$(normalize_path "$GITGM_CONFIG_FILE")
GITGM_CLOUD_DIR=$(normalize_path "$GITGM_CLOUD_DIR")
GITGM_REMOTES_DIR=$(normalize_path "$GITGM_REMOTES_DIR")
if [ -n "$GITGM_PASS_FILE" ]; then
    GITGM_PASS_FILE=$(normalize_path "$GITGM_PASS_FILE")
fi

# Obtém diretório temporário compatível
get_temp_dir() {
    if [ -n "$TMPDIR" ] && [ -d "$TMPDIR" ]; then
        normalize_path "$TMPDIR"
    elif [ -n "$TEMP" ] && [ -d "$TEMP" ]; then
        normalize_path "$TEMP"
    elif [ -n "$TMP" ] && [ -d "$TMP" ]; then
        normalize_path "$TMP"
    elif [ -d "/tmp" ]; then
        echo "/tmp"
    else
        echo "."
    fi
}

# Validação de dependências obrigatórias
validate_dependencies() {
    if ! command -v git >/dev/null 2>&1; then
        log_error "Git não foi encontrado no sistema ou não está no PATH."
        exit 1
    fi

    if is_true "$GITGM_ENCRYPTION"; then
        if ! command -v gpg >/dev/null 2>&1; then
            log_error "GnuPG (gpg) não foi encontrado. Instale o GPG para habilitar a criptografia."
            exit 1
        fi
    fi
}

# Gera segredo aleatório com alta entropia
generate_random_secret() {
    _len="${1:-32}"
    if command -v openssl >/dev/null 2>&1; then
        openssl rand -base64 "$_len"
    else
        date +%s%N | sha256sum | head -c "$_len"
        echo ""
    fi
}

# Localiza arquivo de backup no Cloud (retorna caminho do arquivo se existir)
find_cloud_backup() {
    _repo="$1"
    if [ -f "$GITGM_CLOUD_DIR/$_repo/${_repo}.bundle.gpg" ]; then
        echo "$GITGM_CLOUD_DIR/$_repo/${_repo}.bundle.gpg"
    elif [ -f "$GITGM_CLOUD_DIR/$_repo/${_repo}.bundle" ]; then
        echo "$GITGM_CLOUD_DIR/$_repo/${_repo}.bundle"
    elif [ -f "$GITGM_CLOUD_DIR/${_repo}.bundle.gpg" ]; then
        echo "$GITGM_CLOUD_DIR/${_repo}.bundle.gpg"
    elif [ -f "$GITGM_CLOUD_DIR/${_repo}.bundle" ]; then
        echo "$GITGM_CLOUD_DIR/${_repo}.bundle"
    fi
}

# Validação e criação do arquivo de senha
ensure_passphrase_exists() {
    if ! is_true "$GITGM_ENCRYPTION"; then
        return 0
    fi
    if ! is_true "$GITGM_USE_PASS_FILE"; then
        return 0
    fi

    if [ ! -f "$GITGM_PASS_FILE" ]; then
        log_warn "Arquivo de senha não encontrado em: $GITGM_PASS_FILE"
        log_info "Executando 'gitgm keygen' para criar sua chave de criptografia..."
        
        SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
        if [ -f "$SCRIPT_DIR/gitgm-passwd.sh" ]; then
            sh "$SCRIPT_DIR/gitgm-passwd.sh" --keygen
        else
            mkdir -p "$(dirname "$GITGM_PASS_FILE")"
            generate_random_secret 32 > "$GITGM_PASS_FILE"
            chmod 600 "$GITGM_PASS_FILE" 2>/dev/null || true
            log_success "Chave gerada automaticamente em: $GITGM_PASS_FILE"
        fi
    fi

    if [ ! -s "$GITGM_PASS_FILE" ]; then
        log_error "Arquivo de senha existe mas está vazio: $GITGM_PASS_FILE"
        exit 1
    fi
}

# Sanitização do nome do repositório
sanitize_repo_name() {
    echo "$1" | tr -cd 'a-zA-Z0-9._-'
}

