#!/usr/bin/env bash
# pre-push: bloqueia o push se algum commit que o remoto ainda não tem
# adiciona uma linha que parece conter um segredo ou tem um segredo na
# mensagem (que também vai para o remoto).
#
# Complementa o "segredos" (pre-commit): pega commits feitos com --no-verify,
# por outras ferramentas ou por um agente. Cada commit é varrido sozinho, então
# um segredo adicionado num commit e removido no seguinte também bloqueia: ele
# continua no histórico.
#
# Junta os achados do betterleaks (com jq) e das REGRAS em shell do lib.sh. Sem
# o betterleaks, ou se ele falhar, valem só as REGRAS. Nunca exibe o valor encontrado.
#
# Se nem os commits puderem ser lidos, bloqueia: é a última checagem antes de
# o segredo sair da máquina.
#
# Falso positivo: desligue a checagem só naquele repo:
#   git config --local hook.segredos-push.enabled false

set -uo pipefail
# shellcheck source-path=SCRIPTDIR source=lib.sh
. "$(dirname "$0")/lib.sh"

# Argumentos do git: nome do remoto e URL. Sem remoto com nome (push direto
# para uma URL), os dois são iguais.
remoto=${1:-}
url=${2:-}

# $1: achados no formato "commit arquivo<TAB>linha<TAB>regra".
bloquear() {
  erro "possível segredo nos commits a enviar"
  printf '%s\n' "$1" | achados
  dicas \
    "o segredo continua no histórico mesmo que um commit seguinte o remova: reescreva o commit indicado (ex.: git rebase -i)" \
    "se o segredo já foi exposto em algum lugar, revogue-o" \
    "$DICA_FALSO_POSITIVO"
  exit 1
}

nulo() { [[ $1 =~ ^0+$ ]]; }

# ─── Commits a varrer ────────────────────────────────────────────────

# stdin: uma linha por ref, "<ref local> <sha local> <ref remota> <sha remoto>".
# Varre o que é alcançável pelo sha local e não está no remoto: nem no sha
# remoto da ref, nem em nenhuma ref já conhecida desse remoto (refs/remotes/).
# Merges ficam de fora: o que eles trazem já é varrido nos commits de origem.
# Comparar o merge com o primeiro pai acusaria de novo conteúdo que já está no
# remoto. Limite aceito: um segredo escrito só na resolução de conflito passa.
commits=""
while read -r _ sha_local _ sha_remoto; do
  nulo "$sha_local" && continue  # apagar a ref no remoto: nada a enviar
  excluir=()
  [ -n "$remoto" ] && [ "$remoto" != "$url" ] && excluir+=(--remotes="$remoto")
  if ! nulo "$sha_remoto" && git cat-file -e "$sha_remoto^{commit}" 2>/dev/null; then
    excluir+=("$sha_remoto")
  fi
  if ! lista=$(git rev-list --reverse --no-merges "$sha_local" --not "${excluir[@]}"); then
    erro "não foi possível listar os commits a enviar; push bloqueado."
    exit 1
  fi
  commits+=$lista$'\n'
done
commits=$(printf '%s' "$commits" | awk 'NF && !visto[$0]++')
[ -n "$commits" ] || exit 0

# ─── Com betterleaks ─────────────────────────────────────────────────

# Mesmas opções do "segredos": --exit-code 2 separa "encontrou segredo" (2) de
# erro ou varredura incompleta (1); validação e análise desligadas; o jq
# devolve só commit, arquivo, linha e a descrição da regra, nunca o valor.
# --include=commit-messages: a mensagem também vai para o remoto, e o padrão
# do betterleaks só varre o conteúdo. Achado na mensagem vem sem caminho e é
# mostrado como "(mensagem)", com a linha contada dentro da mensagem.
achados_betterleaks=""
com_betterleaks() {
  local relatorio rc lista
  relatorio=$(printf '%s\n' "$commits" |
    betterleaks git --commit-list-file - --include=commit-messages \
      --redact --no-allow-signatures \
      --validate=false --analyze=false --no-banner --log-level error \
      --exit-code 2 --jsonl --output -)
  rc=$?
  case $rc in
    0) return ;;
    2) ;;
    *) aviso "betterleaks falhou (código $rc); só a checagem em shell."
       return ;;
  esac
  lista=$(printf '%s\n' "$relatorio" | jq -r 'select(.finding) | .finding
    | [(.attributes["git.sha"] // "?")[0:7] + " "
        + (if .attributes.resource == "git.commit_message" then "(mensagem)"
           else .location.path // "?" end),
       .location.start_line, (.description // .rule_id)]
    | @tsv') || {
    aviso "não foi possível ler o relatório do betterleaks; só a checagem em shell."
    return
  }
  achados_betterleaks=$lista
}

if tem betterleaks && tem jq; then
  com_betterleaks
elif tem betterleaks; then
  aviso "jq não instalado; só a checagem em shell, que detecta menos."
else
  aviso "betterleaks não instalado; só a checagem em shell, que detecta menos."
fi

# ─── Checagem em shell, sempre (REGRAS e funções no lib.sh) ──────────

encontrados=""
while read -r c; do
  curto=${c:0:7}  # mesmo tamanho usado acima, para juntar os achados
  # Linhas adicionadas no commit e linhas da mensagem ("(mensagem)", linha).
  if ! do_commit=$( {
      git -c core.quotePath=false show --format= -U0 --no-color \
        --no-ext-diff --no-textconv --diff-filter=ACMR \
        --src-prefix=a/ --dst-prefix=b/ "$c" | linhas_adicionadas &&
      git log -1 --format=%B "$c" |
        awk -v OFS='\t' '{ print "(mensagem)", NR, $0 }'
    } | varrer_regras); then
    erro "não foi possível ler o commit $curto; push bloqueado."
    exit 1
  fi
  [ -z "$do_commit" ] ||
    encontrados+=$(printf '%s\n' "$do_commit" | sed "s/^/$curto /")$'\n'
done <<<"$commits"
encontrados=$(printf '%s\n' "$achados_betterleaks" "$encontrados" | juntar_achados)

[ -z "$encontrados" ] || bloquear "$encontrados"
exit 0
