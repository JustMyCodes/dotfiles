# =====================================================================
# IMPLEMENTA CABEÇALHO E PROMPT LIMPO PARA USO NO BASH
# =====================================================================

color_prompt=yes

# ---- Cabeçalho user@host (uma vez + após clear)
__print_header() {
    local suffix=""
    [ -n "$WSL_DISTRO_NAME" ] && suffix=" (wsl:$WSL_DISTRO_NAME)"

    echo -e "\033[01;32m${debian_chroot:+($debian_chroot)}$USER@$HOSTNAME\033[00;32m${suffix}\033[00m"
}

# Imprime só em shells interativos
case $- in
    *i*) __print_header ;;
esac

# Reimprime após o comando clear
clear() {
    command clear
    __print_header
}

# Ctrl+L executa clear; o espaco extra evita bell/yank antigo com linha vazia
bind '"\C-l": "\C-e \C-a\C-k clear\C-m\C-y\C-h"' 2>/dev/null


# Carrega a função __git_ps1 (se existir)
if [ -f /usr/lib/git-core/git-sh-prompt ]; then
    . /usr/lib/git-core/git-sh-prompt
fi

# Configurações do __git_ps1
GIT_PS1_SHOWDIRTYSTATE=1      # * = modificado, + = staged
GIT_PS1_SHOWUNTRACKEDFILES=1  # % = arquivos não rastreados
GIT_PS1_SHOWUPSTREAM=auto     # < atrás, > à frente, <> divergiu, = sincronizado

# Define cores e símbolos
__my_git_ps1() {
    local out
    out=$(__git_ps1 " %s")
    [ -z "$out" ] && return

    # Cores (envoltas em \001/\002 = "largura zero" para o readline)
    local red=$'\001\033[31m\002'
    local green=$'\001\033[1;30m\002'
    local yellow=$'\001\033[1;37m\002'
    local magenta=$'\001\033[1;35m\002'
    local stash=$'\001\033[35m\002'
    local base=$'\001\033[32m\002'          # cor base (branch)
    local reset=$'\001\033[00m\002'

    out=${out//\*/${yellow}M${base}}        # modificado
    out=${out//+/${green}A${base}}          # staged
    out=${out//%/${magenta}U${base}}        # untracked
    out=${out//\$/${stash} STASH${base}}    # stash
    out=${out//</${red} ${base}}           # atrás
    out=${out//>/${green} ${base}}         # à frente
    out=${out//=/${green} 󰓦${base}}         # sincronizado

    printf '\n%s%s%s' "$base" "$out" "$reset"
}


# PS1
# Substitua \[\033[01;32m\] por 31m para o usuário root
PS1='${debian_chroot:+($debian_chroot)}\[\033[36m\] \w\[\033[00m\]$(__my_git_ps1)\n\[\033[01;32m\]└─\$ \[\033[00m\]'
