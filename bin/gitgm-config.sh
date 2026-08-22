#!/bin/sh
# ==============================================================================
# GitGM - Config Subcommand (Leitura e Edição da Configuração Central)
# ==============================================================================
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$SCRIPT_DIR/gitgm-common.sh"

show_help() {
    cat <<EOF
Uso: gitgm config <comando> [argumentos]

Gerencia as variáveis de configuração do GitGM (~/.gitgm/config).

Comandos disponíveis:
  list, -l                  Lista todas as variáveis e caminhos ativos
  get <chave>               Obtém o valor de uma chave específica
  set <chave> <valor>       Define um novo valor para a chave

Chaves suportadas:
  cloud-dir, GITGM_CLOUD_DIR     Diretório do Google Drive (ex: G:/Meu Drive/gitgm-cloud)
  remotes-dir, GITGM_REMOTES_DIR Diretório dos Bare Repositories
  encryption, GITGM_ENCRYPTION   Habilitar criptografia (true/false)
  use-pass-file, GITGM_USE_PASS_FILE Usar arquivo de senha (true/false)
  pass-file, GITGM_PASS_FILE     Caminho do arquivo de senha GPG
  cipher, GITGM_CIPHER           Algoritmo de cifra (Padrão: AES256)

Exemplos:
  gitgm config list
  gitgm config get cloud-dir
  gitgm config set encryption false
  gitgm config set cloud-dir "G:/Meu Drive/gitgm-cloud"
EOF
}

normalize_key() {
    case "$1" in
        cloud-dir|cloud_dir|GITGM_CLOUD_DIR) echo "GITGM_CLOUD_DIR" ;;
        remotes-dir|remotes_dir|GITGM_REMOTES_DIR) echo "GITGM_REMOTES_DIR" ;;
        encryption|GITGM_ENCRYPTION) echo "GITGM_ENCRYPTION" ;;
        use-pass-file|use_pass_file|GITGM_USE_PASS_FILE) echo "GITGM_USE_PASS_FILE" ;;
        pass-file|pass_file|GITGM_PASS_FILE) echo "GITGM_PASS_FILE" ;;
        cipher|GITGM_CIPHER) echo "GITGM_CIPHER" ;;
        *) echo "" ;;
    esac
}

CMD="$1"
shift || true

case "$CMD" in
    list|-l|"")
        log_header "Configurações Ativas do GitGM"
        printf "Arquivo de Configuração: ${C_CYAN}%s${C_RESET}\n\n" "$GITGM_CONFIG_FILE"
        printf "  • %-20s = ${C_GREEN}%s${C_RESET}\n" "GITGM_CLOUD_DIR" "$GITGM_CLOUD_DIR"
        printf "  • %-20s = ${C_GREEN}%s${C_RESET}\n" "GITGM_REMOTES_DIR" "$GITGM_REMOTES_DIR"
        printf "  • %-20s = ${C_GREEN}%s${C_RESET}\n" "GITGM_ENCRYPTION" "$GITGM_ENCRYPTION"
        printf "  • %-20s = ${C_GREEN}%s${C_RESET}\n" "GITGM_USE_PASS_FILE" "$GITGM_USE_PASS_FILE"
        printf "  • %-20s = ${C_GREEN}%s${C_RESET}\n" "GITGM_PASS_FILE" "$GITGM_PASS_FILE"
        printf "  • %-20s = ${C_GREEN}%s${C_RESET}\n" "GITGM_CIPHER" "$GITGM_CIPHER"
        ;;

    get)
        KEY="$1"
        if [ -z "$KEY" ]; then
            log_error "Informe a chave a consultar."
            show_help
            exit 1
        fi
        NORM_KEY=$(normalize_key "$KEY")
        if [ -z "$NORM_KEY" ]; then
            log_error "Chave de configuração não reconhecida: $KEY"
            exit 1
        fi
        eval "VAL=\$$NORM_KEY"
        echo "$VAL"
        ;;

    set)
        KEY="$1"
        VAL="$2"
        if [ -z "$KEY" ] || [ -z "$VAL" ]; then
            log_error "Uso: gitgm config set <chave> <valor>"
            exit 1
        fi
        NORM_KEY=$(normalize_key "$KEY")
        if [ -z "$NORM_KEY" ]; then
            log_error "Chave de configuração não reconhecida: $KEY"
            exit 1
        fi
        VAL=$(normalize_path "$VAL")

        mkdir -p "$GITGM_HOME_DIR"
        
        # Atualiza ou insere a chave no arquivo de config
        if [ -f "$GITGM_CONFIG_FILE" ] && grep -q "^${NORM_KEY}=" "$GITGM_CONFIG_FILE"; then
            sed -i.bak "s|^${NORM_KEY}=.*|${NORM_KEY}=\"${VAL}\"|" "$GITGM_CONFIG_FILE"
            rm -f "${GITGM_CONFIG_FILE}.bak" 2>/dev/null || true
        else
            echo "${NORM_KEY}=\"${VAL}\"" >> "$GITGM_CONFIG_FILE"
        fi

        log_success "Configuração atualizada: $NORM_KEY = $VAL"
        ;;

    -h|--help|help)
        show_help
        exit 0
        ;;

    *)
        log_error "Comando de configuração desconhecido: $CMD"
        show_help
        exit 1
        ;;
esac
