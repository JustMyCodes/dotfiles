# =====================================================================
# TROCA AUTOMÁTICA DA VERSÃO DO NODE (NVM) AO MUDAR DE DIRETÓRIO
# =====================================================================
# - Com .nvmrc no diretório atual: usa a versão indicada nele.
# - Em projeto Node sem .nvmrc: volta para a versão default do nvm.
# Pode ser carregado antes do nvm.sh: o nvm só é procurado a cada prompt.

__nvm_auto() {
    # Só age quando o diretório muda (nvm use é lento)
    [[ "$PWD" == "${__NVM_LAST_PWD-}" ]] && return
    __NVM_LAST_PWD=$PWD

    command -v nvm >/dev/null || return

    if [[ -f .nvmrc ]]; then
        nvm use --silent >/dev/null
    elif [[ -f index.ts || -f index.js || -f package.json || -d node_modules ]]; then
        nvm use default --silent >/dev/null
    fi
}

# Equivalente ao hook chpwd do zsh: roda antes de cada prompt, o que cobre
# cd, pushd, popd e autocd (e também a abertura do terminal)
case ";${PROMPT_COMMAND-};" in
    *";__nvm_auto;"*) ;;
    *) PROMPT_COMMAND="__nvm_auto${PROMPT_COMMAND:+;$PROMPT_COMMAND}" ;;
esac
