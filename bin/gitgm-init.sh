#!/bin/sh
# ==============================================================================
# GitGM - Init Subcommand (Inicializa Bare Local e Vincula ao Workspace)
# ==============================================================================
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$SCRIPT_DIR/gitgm-common.sh"

show_help() {
    cat <<EOF
Uso: gitgm init [nome-do-repositorio] [opções]

Inicializa um servidor Bare local para o repositório, instala o hook de
backup automático no Google Drive, inicializa o workspace e vincula o remote 'origin'.

Opções:
  -b, --branch <nome>    Nome da branch inicial padrão (Padrão: main)
  --bare-only            Cria apenas o Bare remoto sem modificar a pasta atual
  -h, --help             Exibe esta mensagem de ajuda

Exemplos:
  gitgm init                 # Usa o nome da pasta atual
  gitgm init financas        # Inicializa com nome explícito
  gitgm init meu-app -b master
EOF
}

REPO_NAME=""
DEFAULT_BRANCH="main"
BARE_ONLY=0

while [ $# -gt 0 ]; do
    case "$1" in
        -b|--branch)
            DEFAULT_BRANCH="$2"
            shift 2
            ;;
        --bare-only)
            BARE_ONLY=1
            shift
            ;;
        -h|--help)
            show_help
            exit 0
            ;;
        -*)
            log_error "Opção desconhecida: $1"
            show_help
            exit 1
            ;;
        *)
            if [ -z "$REPO_NAME" ]; then
                REPO_NAME="$1"
            fi
            shift
            ;;
    esac
done

validate_dependencies
ensure_passphrase_exists

if [ -z "$REPO_NAME" ]; then
    REPO_NAME=$(basename "$PWD")
fi
REPO_NAME=$(sanitize_repo_name "$REPO_NAME")

if [ -z "$REPO_NAME" ]; then
    log_error "Nome do repositório inválido ou vazio."
    exit 1
fi

BARE_DIR="$GITGM_REMOTES_DIR/${REPO_NAME}.git"
HOOK_SRC="$SCRIPT_DIR/post-receive.sh"
COMMON_SRC="$SCRIPT_DIR/gitgm-common.sh"

log_header "Inicializando GitGM para '$REPO_NAME'"

# 1. Criação do Bare Repository
log_step "Configurando Bare Repository em: $BARE_DIR"
if [ ! -d "$BARE_DIR" ]; then
    mkdir -p "$BARE_DIR"
    git init --bare "$BARE_DIR" >/dev/null
    git --git-dir="$BARE_DIR" symbolic-ref HEAD "refs/heads/$DEFAULT_BRANCH" 2>/dev/null || true
    log_success "Bare repository criado com sucesso (HEAD -> $DEFAULT_BRANCH)."
else
    log_info "Bare repository já existe em: $BARE_DIR"
fi

# 2. Instalação do Hook post-receive
log_step "Instalando hook de backup post-receive..."
mkdir -p "$BARE_DIR/hooks"
cp "$HOOK_SRC" "$BARE_DIR/hooks/post-receive"
if [ -f "$COMMON_SRC" ]; then
    cp "$COMMON_SRC" "$BARE_DIR/hooks/gitgm-common.sh"
fi
chmod +x "$BARE_DIR/hooks/post-receive"
git --git-dir="$BARE_DIR" config gitgm.configfile "$GITGM_CONFIG_FILE"
log_success "Hook de backup automático ativado."

if [ "$BARE_ONLY" -eq 1 ]; then
    log_success "Bare repository '$REPO_NAME' inicializado com sucesso (modo --bare-only)."
    exit 0
fi

# 3. Inicialização do Workspace Local
if [ ! -d ".git" ]; then
    log_step "Inicializando repositório Git local na pasta atual..."
    git init -b "$DEFAULT_BRANCH" >/dev/null 2>&1 || git init >/dev/null
    log_success "Repositório local inicializado."
fi

# 4. Vinculação do Remote 'origin'
log_step "Configurando remote 'origin' -> $BARE_DIR ..."
if git remote | grep -q "^origin$"; then
    git remote set-url origin "$BARE_DIR"
else
    git remote add origin "$BARE_DIR"
fi
log_success "Remote 'origin' vinculado."

# 5. Commit e Push Inicial se o repositório estiver vazio
if ! git rev-parse --verify HEAD >/dev/null 2>&1; then
    log_step "Repositório sem commits. Criando commit inicial..."
    git commit --allow-empty -m "chore: initial commit (gitgm init)" --quiet
    
    # Descobre branch atual
    CURRENT_BRANCH=$(git branch --show-current 2>/dev/null || echo "$DEFAULT_BRANCH")
    log_step "Enviando branch inicial '$CURRENT_BRANCH' para o Bare e Cloud..."
    git push -u origin "$CURRENT_BRANCH" --quiet
    log_success "Branch '$CURRENT_BRANCH' sincronizada com o Bare e Cloud!"
fi

log_success "Repositório '$REPO_NAME' pronto para uso com backup automático no Google Drive!"
