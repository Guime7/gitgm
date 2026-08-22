#!/bin/sh
# ==============================================================================
# GitGM - List Subcommand (Lista repositórios locais e no Cloud)
# ==============================================================================
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$SCRIPT_DIR/gitgm-common.sh"

show_help() {
    cat <<EOF
Uso: gitgm list [opções]
  ou: gitgm ls [opções]

Lista todos os repositórios gerenciados pelo GitGM, seu status local (Bare),
presença de backup no Cloud, tamanho e metadados do último commit.

Opções:
  --cloud-only     Lista apenas repositórios presentes no Cloud
  --local-only     Lista apenas repositórios presentes no servidor Bare local
  --json           Exibe o resultado em formato JSON estruturado
  -h, --help       Exibe esta mensagem de ajuda

Exemplos:
  gitgm list
  gitgm list --json
EOF
}

FILTER="all"
OUTPUT_JSON=0

while [ $# -gt 0 ]; do
    case "$1" in
        --cloud-only)
            FILTER="cloud"
            shift
            ;;
        --local-only)
            FILTER="local"
            shift
            ;;
        --json)
            OUTPUT_JSON=1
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

# Coleta todos os nomes de repositórios conhecidos
TEMP_DIR=$(get_temp_dir)
REPOS_FILE="${TEMP_DIR}/gitgm_repos_$$.tmp"
cleanup_list_temps() {
    rm -f "$REPOS_FILE" 2>/dev/null || true
}
trap cleanup_list_temps EXIT

touch "$REPOS_FILE"

# 1. Coleta do Bare
if [ -d "$GITGM_REMOTES_DIR" ] && [ "$FILTER" != "cloud" ]; then
    for dir in "$GITGM_REMOTES_DIR"/*.git; do
        if [ -d "$dir" ]; then
            name=$(basename "$dir" .git)
            echo "$name" >> "$REPOS_FILE"
        fi
    done
fi

# 2. Coleta do Cloud
if [ -d "$GITGM_CLOUD_DIR" ] && [ "$FILTER" != "local" ]; then
    for dir in "$GITGM_CLOUD_DIR"/*; do
        if [ -d "$dir" ]; then
            name=$(basename "$dir")
            echo "$name" >> "$REPOS_FILE"
        fi
    done
    # Legado
    for file in "$GITGM_CLOUD_DIR"/*.bundle.gpg "$GITGM_CLOUD_DIR"/*.bundle; do
        if [ -f "$file" ]; then
            name=$(basename "$file" .gpg)
            name=$(basename "$name" .bundle)
            echo "$name" >> "$REPOS_FILE"
        fi
    done
fi

UNIQUE_REPOS=$(sort -u "$REPOS_FILE" 2>/dev/null || true)

if [ -z "$UNIQUE_REPOS" ]; then
    if [ "$OUTPUT_JSON" -eq 1 ]; then
        echo "[]"
    else
        log_info "Nenhum repositório encontrado no GitGM."
    fi
    exit 0
fi

if [ "$OUTPUT_JSON" -eq 0 ]; then
    log_header "Repositórios Gerenciados pelo GitGM"
    printf "%-22s | %-7s | %-7s | %-10s | %-19s | %s\n" "REPOSITÓRIO" "LOCAL" "CLOUD" "TAMANHO" "ÚLTIMO BACKUP" "MENSAGEM / COMMIT"
    printf -- "-----------------------+---------+---------+------------+---------------------+------------------------------\n"
fi

JSON_ITEMS=""

for repo in $UNIQUE_REPOS; do
    BARE_PATH="$GITGM_REMOTES_DIR/${repo}.git"
    CLOUD_DIR="$GITGM_CLOUD_DIR/$repo"
    META_FILE="$CLOUD_DIR/metadata.json"
    
    HAS_LOCAL="não"
    HAS_CLOUD="não"
    SIZE="-"
    LAST_UPDATE="-"
    COMMIT_INFO="-"
    COMMIT_HASH=""
    COMMIT_MSG=""
    CLOUD_BACKUP=""

    if [ -d "$BARE_PATH" ]; then
        HAS_LOCAL="sim"
    fi

    CLOUD_BACKUP=$(find_cloud_backup "$repo")
    if [ -n "$CLOUD_BACKUP" ] && [ -f "$CLOUD_BACKUP" ]; then
        if [ -d "$CLOUD_DIR" ]; then
            HAS_CLOUD="sim"
        else
            HAS_CLOUD="legado"
        fi
    fi

    if [ -n "$CLOUD_BACKUP" ] && [ -f "$CLOUD_BACKUP" ]; then
        raw_size=$(wc -c < "$CLOUD_BACKUP" 2>/dev/null | tr -d ' ' || echo "0")
        if [ "$raw_size" -ge 1048576 ]; then
            SIZE="$(awk "BEGIN {printf \"%.1f MB\", $raw_size/1048576}")"
        elif [ "$raw_size" -ge 1024 ]; then
            SIZE="$(awk "BEGIN {printf \"%.1f KB\", $raw_size/1024}")"
        else
            SIZE="${raw_size} B"
        fi
    fi

    if [ -f "$META_FILE" ]; then
        LAST_UPDATE=$(grep '"updated_at":' "$META_FILE" | head -1 | sed 's/.*: "\(.*\)".*/\1/' || echo "-")
        COMMIT_HASH=$(grep '"commit_hash":' "$META_FILE" | head -1 | sed 's/.*: "\(.*\)".*/\1/' | cut -c1-7 || echo "")
        COMMIT_MSG=$(grep '"commit_msg":' "$META_FILE" | head -1 | sed 's/.*: "\(.*\)".*/\1/' || echo "")
        if [ -n "$COMMIT_HASH" ]; then
            COMMIT_INFO="[$COMMIT_HASH] $COMMIT_MSG"
        fi
    elif [ -d "$BARE_PATH" ]; then
        COMMIT_HASH=$(git --git-dir="$BARE_PATH" rev-parse --short HEAD 2>/dev/null || echo "")
        COMMIT_MSG=$(git --git-dir="$BARE_PATH" log -1 --pretty=format:"%s" 2>/dev/null || echo "")
        if [ -n "$COMMIT_HASH" ]; then
            COMMIT_INFO="[$COMMIT_HASH] $COMMIT_MSG"
        fi
    fi

    if [ "$OUTPUT_JSON" -eq 1 ]; then
        ITEM=$(cat <<EOF
    {
      "name": "$repo",
      "has_local_bare": "$HAS_LOCAL",
      "has_cloud_backup": "$HAS_CLOUD",
      "size": "$SIZE",
      "last_update": "$LAST_UPDATE",
      "commit_hash": "$COMMIT_HASH",
      "commit_msg": "$COMMIT_MSG"
    }
EOF
)
        if [ -z "$JSON_ITEMS" ]; then
            JSON_ITEMS="$ITEM"
        else
            JSON_ITEMS="$JSON_ITEMS,\n$ITEM"
        fi
    else
        # Trunca para visualização na tabela
        DISPLAY_NAME=$(echo "$repo" | cut -c1-22)
        DISPLAY_INFO=$(echo "$COMMIT_INFO" | cut -c1-30)
        
        printf "%-22s | %-7s | %-7s | %-10s | %-19s | %s\n" "$DISPLAY_NAME" "$HAS_LOCAL" "$HAS_CLOUD" "$SIZE" "$LAST_UPDATE" "$DISPLAY_INFO"
    fi
done

if [ "$OUTPUT_JSON" -eq 1 ]; then
    printf "[\n%b\n]\n" "$JSON_ITEMS"
else
    echo ""
fi
