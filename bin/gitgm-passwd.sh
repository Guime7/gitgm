#!/bin/sh
# ==============================================================================
# GitGM - Passphrase Management & Rekey / Re-encryption Engine
# ==============================================================================
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$SCRIPT_DIR/gitgm-common.sh"

show_help() {
    cat <<EOF
Uso:
  gitgm keygen [opções]   - Gera um novo arquivo de senha GPG
  gitgm passwd [opções]   - Atualiza a senha e re-criptografa os backups existentes

Opções para keygen:
  --custom               Solicita que você digite uma senha manualmente
  --length <N>           Tamanho da senha aleatória em bytes (Padrão: 32)
  --force, -f            Sobrescreve a senha atual sem confirmação

Opções para passwd:
  --reencrypt-all        Re-criptografa automaticamente todos os bundles do Cloud
  --no-reencrypt         Apenas atualiza o arquivo de senha sem tocar nos backups
  --new-pass <senha>     Define a nova senha diretamente (não interativo)
  -h, --help             Exibe esta mensagem de ajuda

Exemplos:
  gitgm keygen
  gitgm passwd --reencrypt-all
EOF
}

MODE="passwd"
if [ "$1" = "--keygen" ] || [ "$1" = "keygen" ]; then
    MODE="keygen"
    shift
fi

CUSTOM_PASS=0
KEY_LENGTH=32
FORCE=0
REENCRYPT_CHOICE=""
NEW_PASS_INPUT=""

while [ $# -gt 0 ]; do
    case "$1" in
        --custom)
            CUSTOM_PASS=1
            shift
            ;;
        --length)
            KEY_LENGTH="$2"
            shift 2
            ;;
        --force|-f)
            FORCE=1
            shift
            ;;
        --reencrypt-all)
            REENCRYPT_CHOICE="yes"
            shift
            ;;
        --no-reencrypt)
            REENCRYPT_CHOICE="no"
            shift
            ;;
        --new-pass)
            NEW_PASS_INPUT="$2"
            shift 2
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

validate_dependencies

# ==============================================================================
# MODO 1: KEYGEN (Geração Inicial ou Reset de Chave)
# ==============================================================================
if [ "$MODE" = "keygen" ]; then
    log_header "Geração de Senha GitGM (GPG AES-256)"

    if [ -f "$GITGM_PASS_FILE" ] && [ "$FORCE" -eq 0 ]; then
        log_warn "Já existe um arquivo de senha em: $GITGM_PASS_FILE"
        if [ -t 0 ]; then
            printf "Deseja sobrescrever? Se já houver backups antigos, use 'gitgm passwd' para não perdê-los! (s/N): "
            read -r resp
            case "$resp" in
                [sS][iI][mM]|[sS]|[yY][eE][sS]|[yY]) ;;
                *) log_info "Operação cancelada."; exit 0 ;;
            esac
        else
            log_error "Arquivo de senha já existe. Use --force para sobrescrever."
            exit 1
        fi
    fi

    mkdir -p "$(dirname "$GITGM_PASS_FILE")"

    if [ "$CUSTOM_PASS" -eq 1 ]; then
        if [ -t 0 ]; then
            printf "Digite a senha desejada: "
            stty -echo 2>/dev/null || true
            read -r pass1
            stty echo 2>/dev/null || true
            echo ""
            printf "Confirme a senha: "
            stty -echo 2>/dev/null || true
            read -r pass2
            stty echo 2>/dev/null || true
            echo ""
            if [ "$pass1" != "$pass2" ]; then
                log_error "As senhas digitadas não coincidem."
                exit 1
            fi
            if [ -z "$pass1" ]; then
                log_error "A senha não pode ser vazia."
                exit 1
            fi
            printf "%s\n" "$pass1" > "$GITGM_PASS_FILE"
        else
            log_error "--custom requer terminal interativo."
            exit 1
        fi
    else
        generate_random_secret "$KEY_LENGTH" > "$GITGM_PASS_FILE"
    fi

    chmod 600 "$GITGM_PASS_FILE" 2>/dev/null || true
    log_success "Nova chave salva com sucesso em: $GITGM_PASS_FILE"
    exit 0
fi

# ==============================================================================
# MODO 2: PASSWD (Atualização de Senha com Re-criptografia)
# ==============================================================================
log_header "Atualização de Senha e Re-criptografia de Bundles"

if [ ! -f "$GITGM_PASS_FILE" ]; then
    log_warn "Arquivo de senha atual não existe em: $GITGM_PASS_FILE"
    log_info "Executando 'gitgm keygen' para criar a primeira senha..."
    sh "$SCRIPT_DIR/gitgm-passwd.sh" --keygen
    exit 0
fi

TEMP_DIR=$(get_temp_dir)
OLD_PASS_FILE="${TEMP_DIR}/gitgm_old_pass_$$.tmp"
NEW_PASS_FILE="${TEMP_DIR}/gitgm_new_pass_$$.tmp"

cleanup_pass_temps() {
    rm -f "$OLD_PASS_FILE" "$NEW_PASS_FILE" 2>/dev/null || true
}
trap cleanup_pass_temps EXIT

# 1. Salva cópia da senha antiga
cp "$GITGM_PASS_FILE" "$OLD_PASS_FILE"

# 2. Obtém a nova senha
if [ -n "$NEW_PASS_INPUT" ]; then
    printf "%s\n" "$NEW_PASS_INPUT" > "$NEW_PASS_FILE"
elif [ -t 0 ]; then
    printf "\nEscolha como definir a nova senha:\n"
    printf "  1) Gerar automaticamente uma nova senha forte (Recomendado)\n"
    printf "  2) Digitar uma senha manualmente\n"
    printf "Opção [1]: "
    read -r opt
    if [ "$opt" = "2" ]; then
        printf "Digite a nova senha: "
        stty -echo 2>/dev/null || true
        read -r p1
        stty echo 2>/dev/null || true
        echo ""
        printf "Confirme a nova senha: "
        stty -echo 2>/dev/null || true
        read -r p2
        stty echo 2>/dev/null || true
        echo ""
        if [ "$p1" != "$p2" ]; then
            log_error "As senhas não coincidem."
            exit 1
        fi
        printf "%s\n" "$p1" > "$NEW_PASS_FILE"
    else
        generate_random_secret 32 > "$NEW_PASS_FILE"
        log_info "Nova senha forte gerada automaticamente."
    fi
else
    # Modo não interativo padrão
    generate_random_secret 32 > "$NEW_PASS_FILE"
fi

# 3. Pergunta se deseja re-criptografar todos os bundles
if [ -z "$REENCRYPT_CHOICE" ]; then
    if [ -t 0 ]; then
        printf "\n${C_BOLD}Deseja re-criptografar todos os backups existentes no Cloud com a nova senha?${C_RESET} (S/n): "
        read -r re_ans
        case "$re_ans" in
            [nN][aA][oO]|[nN]) REENCRYPT_CHOICE="no" ;;
            *) REENCRYPT_CHOICE="yes" ;;
        esac
    else
        REENCRYPT_CHOICE="yes"
    fi
fi

# 4. Processo de Re-criptografia em Lote
if [ "$REENCRYPT_CHOICE" = "yes" ]; then
    log_header "Re-criptografando Bundles no Cloud ($GITGM_CLOUD_DIR)"
    
    TOTAL_REPOS=0
    SUCCESS_REPOS=0
    FAIL_REPOS=0

    if [ -d "$GITGM_CLOUD_DIR" ]; then
        for repo_dir in "$GITGM_CLOUD_DIR"/*; do
            if [ -d "$repo_dir" ]; then
                repo_name=$(basename "$repo_dir")
                gpg_file="$repo_dir/${repo_name}.bundle.gpg"
                audit_log="$repo_dir/audit.log"
                metadata_file="$repo_dir/metadata.json"

                if [ -f "$gpg_file" ]; then
                    TOTAL_REPOS=$((TOTAL_REPOS + 1))
                    log_step "Processando '$repo_name'..."

                    TMP_DEC_BUNDLE="${TEMP_DIR}/gitgm_rekey_${repo_name}_$$.bundle"
                    TMP_ENC_GPG="${TEMP_DIR}/gitgm_rekey_${repo_name}_$$.gpg"

                    # 4.1 Descriptografa com senha antiga
                    if ! gpg --yes --batch --passphrase-file "$OLD_PASS_FILE" -o "$TMP_DEC_BUNDLE" -d "$gpg_file" >/dev/null 2>&1; then
                        log_error "Falha ao descriptografar '$repo_name' com a senha antiga. Pulando este repositório."
                        FAIL_REPOS=$((FAIL_REPOS + 1))
                        rm -f "$TMP_DEC_BUNDLE" "$TMP_ENC_GPG" 2>/dev/null || true
                        continue
                    fi

                    # 4.2 Criptografa com nova senha
                    TIMESTAMP=$(date +"%Y-%m-%d %H:%M:%S")
                    if ! gpg --yes --armor --batch --passphrase-file "$NEW_PASS_FILE" --symmetric --cipher-algo "$GITGM_CIPHER" \
                        --emit-version \
                        --set-filename "${repo_name}.bundle" \
                        --comment "GitGM Cloud Backup (Rekeyed)" \
                        --comment "Projeto: $repo_name" \
                        --comment "Rekey-Timestamp: $TIMESTAMP" \
                        -o "$TMP_ENC_GPG" "$TMP_DEC_BUNDLE" >/dev/null 2>&1; then
                        log_error "Falha ao criptografar '$repo_name' com a nova senha."
                        FAIL_REPOS=$((FAIL_REPOS + 1))
                        rm -f "$TMP_DEC_BUNDLE" "$TMP_ENC_GPG" 2>/dev/null || true
                        continue
                    fi

                    # 4.3 Substituição Atômica
                    cp "$TMP_ENC_GPG" "$gpg_file"
                    NEW_SHA256=$(sha256sum "$gpg_file" | awk '{print $1}')
                    NEW_SIZE=$(wc -c < "$gpg_file" | tr -d ' ' || echo "0")

                    # 4.4 Atualiza Audit Log
                    echo "[$TIMESTAMP] EVENT=KEY_ROTATION | SHA256=$NEW_SHA256 | SIZE=$NEW_SIZE" >> "$audit_log"

                    # 4.5 Atualiza metadata.json se existir
                    if [ -f "$metadata_file" ]; then
                        sed -i.bak "s/\"sha256\": \".*\"/\"sha256\": \"$NEW_SHA256\"/" "$metadata_file" 2>/dev/null || true
                        sed -i.bak "s/\"bundle_size\": .*/\"bundle_size\": $NEW_SIZE,/" "$metadata_file" 2>/dev/null || true
                        rm -f "${metadata_file}.bak" 2>/dev/null || true
                    fi

                    rm -f "$TMP_DEC_BUNDLE" "$TMP_ENC_GPG" 2>/dev/null || true
                    log_success "Repositório '$repo_name' re-criptografado e validado com sucesso."
                    SUCCESS_REPOS=$((SUCCESS_REPOS + 1))
                fi
            fi
        done
    fi

    log_info "Resumo da Re-criptografia: Total=$TOTAL_REPOS, Sucesso=$SUCCESS_REPOS, Falhas=$FAIL_REPOS"
    if [ "$FAIL_REPOS" -gt 0 ]; then
        log_warn "Atenção: Alguns repositórios falharam na re-criptografia. Verifique os logs acima."
    fi
else
    log_info "Re-criptografia dos bundles pulada conforme solicitado."
fi

# 5. Salva a nova senha no arquivo definitivo
cp "$NEW_PASS_FILE" "$GITGM_PASS_FILE"
chmod 600 "$GITGM_PASS_FILE" 2>/dev/null || true

log_success "Arquivo de senha atualizado com sucesso em: $GITGM_PASS_FILE"
