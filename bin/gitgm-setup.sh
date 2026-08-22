#!/bin/sh
# ==============================================================================
# GitGM - Setup & Configuration Wizard
# ==============================================================================
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$SCRIPT_DIR/gitgm-common.sh"

show_help() {
    cat <<EOF
Uso: gitgm setup [opções]

Configura o ambiente do GitGM, validando dependências, criando as pastas
necessárias e configurando a criptografia e autenticação de backups.

Opções:
  --cloud-dir <caminho>     Define o diretório de backup no Google Drive
                            (Padrão: G:/Meu Drive/gitgm-cloud)
  --remotes-dir <caminho>   Define o diretório de Bare Repositories locais
                            (Padrão: \$HOME/.gitgm/remotes)
  --encrypt                 Habilita a criptografia dos backups (Padrão: ativado)
  --no-encrypt              Desabilita a criptografia (backups em .bundle puro)
  --pass-file <caminho>     Define o caminho do arquivo de senha GPG
                            (Padrão: \$HOME/.gitgm/passphrase)
  --no-pass-file            Não usa arquivo de senha (solicita senha interativa no GnuPG)
  --cipher <algoritmo>      Define o algoritmo de cifra (Padrão: AES256)
  --non-interactive         Executa sem solicitar confirmações interativas
  -h, --help                Exibe esta mensagem de ajuda

Exemplos:
  gitgm setup
  gitgm setup --no-encrypt --non-interactive
  gitgm setup --encrypt --no-pass-file
  gitgm setup --cloud-dir "D:/Meu Drive/gitgm-cloud" --non-interactive
EOF
}

NON_INTERACTIVE=0
CUSTOM_CLOUD_DIR=""
CUSTOM_REMOTES_DIR=""
CUSTOM_PASS_FILE=""
CUSTOM_ENCRYPTION=""
CUSTOM_USE_PASS=""
CUSTOM_CIPHER=""

while [ $# -gt 0 ]; do
    case "$1" in
        --cloud-dir)
            CUSTOM_CLOUD_DIR="$2"
            shift 2
            ;;
        --remotes-dir)
            CUSTOM_REMOTES_DIR="$2"
            shift 2
            ;;
        --pass-file)
            CUSTOM_PASS_FILE="$2"
            CUSTOM_USE_PASS="true"
            shift 2
            ;;
        --no-pass-file)
            CUSTOM_USE_PASS="false"
            CUSTOM_PASS_FILE=""
            shift
            ;;
        --encrypt)
            CUSTOM_ENCRYPTION="true"
            shift
            ;;
        --no-encrypt)
            CUSTOM_ENCRYPTION="false"
            shift
            ;;
        --cipher)
            CUSTOM_CIPHER="$2"
            shift 2
            ;;
        --non-interactive)
            NON_INTERACTIVE=1
            shift
            ;;
        -h|--help)
            show_help
            exit 0
            ;;
        *)
            log_error "Opção desconhecida: $1"
            show_help
            exit 1
            ;;
    esac
done

log_header "Assistente de Configuração do GitGM"

# 1. Definição de Preferências Iniciais
DEFAULT_CLOUD="${CUSTOM_CLOUD_DIR:-"$GITGM_CLOUD_DIR"}"
DEFAULT_REMOTES="${CUSTOM_REMOTES_DIR:-"$GITGM_REMOTES_DIR"}"
DEFAULT_PASS="${CUSTOM_PASS_FILE:-"$GITGM_PASS_FILE"}"
DEFAULT_ENCRYPTION="${CUSTOM_ENCRYPTION:-"$GITGM_ENCRYPTION"}"
DEFAULT_USE_PASS="${CUSTOM_USE_PASS:-"$GITGM_USE_PASS_FILE"}"
DEFAULT_CIPHER="${CUSTOM_CIPHER:-"$GITGM_CIPHER"}"

TARGET_CLOUD="$DEFAULT_CLOUD"
TARGET_REMOTES="$DEFAULT_REMOTES"
TARGET_PASS="$DEFAULT_PASS"
TARGET_ENCRYPTION="$DEFAULT_ENCRYPTION"
TARGET_USE_PASS="$DEFAULT_USE_PASS"
TARGET_CIPHER="$DEFAULT_CIPHER"

if [ "$NON_INTERACTIVE" -eq 0 ] && [ -t 0 ]; then
    printf "\n${C_BOLD}Diretório de Backup Cloud (Google Drive)${C_RESET} [%s]: " "$DEFAULT_CLOUD"
    read -r input_cloud
    [ -n "$input_cloud" ] && TARGET_CLOUD="$input_cloud"

    printf "${C_BOLD}Diretório de Servidores Bare Locais${C_RESET} [%s]: " "$DEFAULT_REMOTES"
    read -r input_remotes
    [ -n "$input_remotes" ] && TARGET_REMOTES="$input_remotes"

    # Pergunta sobre Criptografia
    enc_prompt="S/n"
    is_true "$TARGET_ENCRYPTION" || enc_prompt="s/N"
    printf "${C_BOLD}Habilitar criptografia dos backups no Cloud com GnuPG?${C_RESET} (%s) [%s]: " "$enc_prompt" "$(is_true "$TARGET_ENCRYPTION" && echo "S" || echo "N")"
    read -r input_enc
    if [ -n "$input_enc" ]; then
        case "$input_enc" in
            [sS][iI][mM]|[sS]|[yY][eE][sS]|[yY]) TARGET_ENCRYPTION="true" ;;
            *) TARGET_ENCRYPTION="false" ;;
        esac
    fi

    # Se criptografia ativada, pergunta sobre o arquivo de senha
    if is_true "$TARGET_ENCRYPTION"; then
        pass_prompt="S/n"
        is_true "$TARGET_USE_PASS" || pass_prompt="s/N"
        printf "${C_BOLD}Salvar senha em arquivo local para automação? (Se 'N', digitará a senha no GnuPG a cada push/clone)${C_RESET} (%s) [%s]: " "$pass_prompt" "$(is_true "$TARGET_USE_PASS" && echo "S" || echo "N")"
        read -r input_use_pass
        if [ -n "$input_use_pass" ]; then
            case "$input_use_pass" in
                [sS][iI][mM]|[sS]|[yY][eE][sS]|[yY]) TARGET_USE_PASS="true" ;;
                *) TARGET_USE_PASS="false" ;;
            esac
        fi

        if is_true "$TARGET_USE_PASS"; then
            printf "${C_BOLD}Caminho do Arquivo de Senha GPG${C_RESET} [%s]: " "$DEFAULT_PASS"
            read -r input_pass
            [ -n "$input_pass" ] && TARGET_PASS="$input_pass"
        else
            TARGET_PASS=""
        fi
    else
        TARGET_USE_PASS="false"
        TARGET_PASS=""
    fi
fi

if ! is_true "$TARGET_ENCRYPTION"; then
    TARGET_USE_PASS="false"
    TARGET_PASS=""
fi

TARGET_CLOUD=$(normalize_path "$TARGET_CLOUD")
TARGET_REMOTES=$(normalize_path "$TARGET_REMOTES")
if [ -n "$TARGET_PASS" ]; then
    TARGET_PASS=$(normalize_path "$TARGET_PASS")
fi

# 2. Validação de Dependências conforme configuração
GITGM_ENCRYPTION="$TARGET_ENCRYPTION"
log_step "Verificando dependências essenciais..."
validate_dependencies
if is_true "$TARGET_ENCRYPTION"; then
    log_success "Git e GnuPG detectados com sucesso."
else
    log_success "Git detectado com sucesso (Criptografia desabilitada)."
fi

# 3. Criação dos Diretórios
log_step "Criando diretórios necessários..."
mkdir -p "$GITGM_HOME_DIR"
mkdir -p "$TARGET_REMOTES"
mkdir -p "$TARGET_CLOUD" 2>/dev/null || log_warn "Não foi possível criar agora o diretório de nuvem: $TARGET_CLOUD (verifique se a unidade está montada)."

# 4. Geração / Verificação da Senha GPG (apenas se criptografia e arquivo de senha estiverem ativos)
if is_true "$TARGET_ENCRYPTION"; then
    if is_true "$TARGET_USE_PASS"; then
        mkdir -p "$(dirname "$TARGET_PASS")"
        log_step "Configurando arquivo de senha GPG..."
        if [ ! -f "$TARGET_PASS" ] || [ ! -s "$TARGET_PASS" ]; then
            log_info "Gerando nova senha de alta entropia (AES-256)..."
            generate_random_secret 32 > "$TARGET_PASS"
            chmod 600 "$TARGET_PASS" 2>/dev/null || true
            log_success "Senha gerada e protegida com permissão 600 em: $TARGET_PASS"
            log_warn "IMPORTANTE: Faça backup seguro deste arquivo ou da senha para recuperação de desastres!"
        else
            log_success "Arquivo de senha existente encontrado em: $TARGET_PASS"
        fi
    else
        log_info "Modo sem arquivo de senha configurado. O GnuPG solicitará sua senha a cada operação."
    fi
fi

# 5. Gravação da Configuração
log_step "Salvando arquivo de configuração em $GITGM_CONFIG_FILE ..."
cat <<EOF > "$GITGM_CONFIG_FILE"
# ==============================================================================
# Arquivo de Configuração do GitGM (~/.gitgm/config)
# Gerado em: $(date)
# ==============================================================================
GITGM_CLOUD_DIR="$TARGET_CLOUD"
GITGM_REMOTES_DIR="$TARGET_REMOTES"
GITGM_ENCRYPTION="$TARGET_ENCRYPTION"
GITGM_USE_PASS_FILE="$TARGET_USE_PASS"
GITGM_PASS_FILE="$TARGET_PASS"
GITGM_CIPHER="$TARGET_CIPHER"
EOF

log_success "Configuração concluída com sucesso!"

ENC_STATUS="Desativada (.bundle puro)"
PASS_STATUS="Não utilizado"
if is_true "$TARGET_ENCRYPTION"; then
    ENC_STATUS="Ativada (GnuPG $TARGET_CIPHER)"
    if is_true "$TARGET_USE_PASS"; then
        PASS_STATUS="$TARGET_PASS"
    else
        PASS_STATUS="Interativo (Prompt no GnuPG a cada operação)"
    fi
fi

cat <<EOF

${C_BOLD}${C_GREEN}✔ GitGM pronto para uso!${C_RESET}
Configurações ativas:
  • Cloud (Backup):    ${C_CYAN}$TARGET_CLOUD${C_RESET}
  • Bare Remotes:      ${C_CYAN}$TARGET_REMOTES${C_RESET}
  • Criptografia:      ${C_CYAN}$ENC_STATUS${C_RESET}
  • Arquivo de Senha:  ${C_CYAN}$PASS_STATUS${C_RESET}

Próximos passos:
  1. Vá até qualquer pasta de projeto e execute:
     ${C_BOLD}gitgm init${C_RESET}
  2. Faça commits normalmente e execute:
     ${C_BOLD}git push${C_RESET}
     (O backup será sincronizado automaticamente no Google Drive!)
EOF
