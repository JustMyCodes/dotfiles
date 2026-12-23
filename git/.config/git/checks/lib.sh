# shellcheck shell=bash
# Funções comuns às checagens dos git hooks. Uso: . "$(dirname "$0")/lib.sh"
#
# Regra das checagens: ferramenta ausente ou erro do ambiente -> aviso e segue;
# checagem que rodou e encontrou problema -> bloqueia (exit 1).
# Exceção: o segredos-push bloqueia se não conseguir ler os commits a enviar.

# Prefixo das mensagens: nome do script sem extensão (ex.: "segredos").
CHECAGEM=$(basename "$0" .sh)

# Cores só quando a saída é um terminal e NO_COLOR não está definida
# (https://no-color.org). Agentes de IA recebem o texto sem códigos.
if [ -t 2 ] && [ -z "${NO_COLOR:-}" ]; then
  C_ERRO=$'\e[1;31m' C_AVISO=$'\e[33m' C_FRACO=$'\e[2m' C_FORTE=$'\e[1m' C_FIM=$'\e[0m'
else
  C_ERRO='' C_AVISO='' C_FRACO='' C_FORTE='' C_FIM=''
fi

aviso() { printf '%s[%s]%s %saviso%s  %s\n' "$C_FRACO" "$CHECAGEM" "$C_FIM" "$C_AVISO" "$C_FIM" "$*" >&2; }
erro()  { printf '%s[%s]%s %sERRO%s  %s\n' "$C_FRACO" "$CHECAGEM" "$C_FIM" "$C_ERRO" "$C_FIM" "$*" >&2; }
tem()   { command -v "$1" >/dev/null 2>&1; }

# Lista de achados. Lê do stdin linhas "arquivo<TAB>linha<TAB>motivo" e
# imprime "arquivo:linha   motivo", alinhado e indentado.
achados() {
  awk -F'\t' -v forte="$C_FORTE" -v fim="$C_FIM" '
    NF { local_[++n] = $1 ":" $2; motivo[n] = $3
         if (length(local_[n]) > largura) largura = length(local_[n]) }
    END { for (i = 1; i <= n; i++)
            printf "    %s%s%s%*s   %s\n", forte, local_[i], fim,
                   largura - length(local_[i]), "", motivo[i] }
  ' >&2
}

# Dicas no estilo do git: uma linha em branco e cada argumento numa linha
# "hint: ...". O prefixo usa a mesma cor amarela do git (color.advice.hint).
dicas() {
  printf '\n' >&2
  local d
  for d in "$@"; do
    printf '%shint:%s %s\n' "$C_AVISO" "$C_FIM" "$d" >&2
  done
}

# Um agente lê esta saída: a dica não mostra o comando que desliga a checagem.
# Ele está no README e no cabeçalho de cada script.
# shellcheck disable=SC2034  # usada pelos scripts que carregam este arquivo
DICA_FALSO_POSITIVO="falso positivo? desligar a checagem é decisão do desenvolvedor responsável (agente: pare e avise); ver o README dos hooks"

# ─── Checagem de segredos em shell ───────────────────────────────────

# Roda sempre, junto com o betterleaks: ele não reconhece "senha", em português.

# Quartetos: nome, caixa (c = exata, i = ignora maiúsculas), arquivos em que vale
# (ERE sobre o caminho; "." = todos) e regex (ERE do awk).
# Sem barra invertida nas regex: o awk -v interpretaria os escapes.
# As regras de senha não acusam valor que começa com $, { ou <: é referência a
# variável ou marcador (${X}, {{ .X }}, <SENHA>), não o segredo.
CONFIG="([.](properties|ya?ml|conf|ini|toml|env)|(^|/)[.]env[^/]*)$"
REGRAS=(
  chave-privada c . "BEGIN[A-Z ]*PRIVATE KEY"
  aws-access-key c . "(AKIA|ASIA)[0-9A-Z]{16}"
  github-token c . "(gh[pousr]_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{22,})"
  gitlab-token c . "glpat-[A-Za-z0-9_-]{20,}"
  slack-token c . "xox[abprs]-[A-Za-z0-9-]{10,}"
  jwt c . "eyJ[A-Za-z0-9_-]{10,}[.]eyJ[A-Za-z0-9_-]{10,}[.]"
  url-com-senha c . "[A-Za-z][A-Za-z0-9+.-]*://[^/:@[:space:]]+:[^/@[:space:]\${<][^/@[:space:]]*@"
  senha-literal i . "(password|passwd|senha|secret|token|api_?key)[\"']?[[:space:]]*[:=]+[[:space:]]*[\"'][^\"'[:space:]\${<][^\"'[:space:]]{7,}"
  # Sem aspas, só em arquivo de configuração: em código seria uma atribuição
  # qualquer.
  senha-config i "$CONFIG" "^[[:space:]]*(-[[:space:]]+)?[a-z0-9_.-]*senha[[:space:]]*[:=][[:space:]]*[^[:space:]\"'\${<#][^[:space:]]{7,}[[:space:]]*(#.*)?$"
)

# Lê no stdin um diff gerado com -U0 e prefixos a/ e b/ e imprime as linhas
# adicionadas como "arquivo<TAB>linha<TAB>conteúdo". Linhas removidas não
# contam: tirar um segredo do código não deve bloquear.
linhas_adicionadas() {
  awk '
    /^\+\+\+ / { arq = substr($0, 7); sub(/\t$/, "", arq); next }
    /^@@ /     { split($3, a, ","); linha = substr(a[1], 2) + 0; next }
    /^\+/      { print arq "\t" linha "\t" substr($0, 2); linha++ }
  '
}

# Lê no stdin "arquivo<TAB>linha<TAB>conteúdo" e imprime, ordenado e sem
# repetição, "arquivo<TAB>linha<TAB>regra" para cada linha que casa com REGRAS.
varrer_regras() {
  local entrada encontrados="" i
  entrada=$(cat)
  [ -n "$entrada" ] || return 0
  for ((i = 0; i < ${#REGRAS[@]}; i += 4)); do
    encontrados+=$(printf '%s\n' "$entrada" | awk -F'\t' \
      -v nome="${REGRAS[i]}" -v caixa="${REGRAS[i+1]}" -v onde="${REGRAS[i+2]}" -v re="${REGRAS[i+3]}" '
      {
        # Não usa $3: o conteúdo pode ter tabulações, como todo código Go.
        texto = $0
        sub(/^[^\t]*\t[^\t]*\t/, "", texto)
        if (caixa == "i") texto = tolower(texto)
        if ($1 ~ onde && texto ~ re) print $1 "\t" $2 "\t" nome
      }')$'\n'
  done
  printf '%s' "$encontrados" | sed '/^$/d' | sort -t$'\t' -k1,1 -k2,2n -u
}

# Lê no stdin os achados das duas checagens, com os do betterleaks primeiro, e
# imprime ordenado, com um só por arquivo e linha: fica o primeiro lido.
juntar_achados() {
  awk -F'\t' 'NF && !visto[$1 FS $2]++' | sort -t$'\t' -k1,1 -k2,2n
}

# ─── Mensagem de commit e commits a enviar ───────────────────────────

nulo() { [[ $1 =~ ^0+$ ]]; }

# $1: arquivo da mensagem. Imprime o texto até a linha de tesoura do
# "git commit -v": o diff abaixo dela não entra no commit.
ler_mensagem() {
  local cc
  cc=$(git config core.commentChar 2>/dev/null) || cc="#"
  [ "$cc" = auto ] && cc="#"
  awk -v tesoura="$cc ------------------------ >8 ------------------------" \
    '$0 == tesoura { exit } { print }' "$1"
}

# $1 e $2: remoto e URL que o git passa ao pre-push; stdin: as refs. Imprime,
# sem merges e sem repetição, os commits que o remoto ainda não tem.
commits_a_enviar() {
  local remoto=$1 url=$2 sha_local sha_remoto lista todos="" excluir
  while read -r _ sha_local _ sha_remoto; do
    nulo "$sha_local" && continue  # apagar a ref no remoto: nada a enviar
    excluir=()
    [ -n "$remoto" ] && [ "$remoto" != "$url" ] && excluir+=(--remotes="$remoto")
    if ! nulo "$sha_remoto" && git cat-file -e "$sha_remoto^{commit}" 2>/dev/null; then
      excluir+=("$sha_remoto")
    fi
    lista=$(git rev-list --reverse --no-merges "$sha_local" --not "${excluir[@]}") || return 1
    todos+=$lista$'\n'
  done
  printf '%s' "$todos" | awk 'NF && !visto[$0]++'
}
