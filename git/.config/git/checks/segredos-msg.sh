#!/usr/bin/env bash
# commit-msg: bloqueia o commit se a mensagem parece conter um segredo. A
# mensagem vai para o remoto junto com o commit, e o pre-commit não a vê.
#
# Roda depois do editor (ou do -m) e antes de o commit ser criado: se bloquear,
# nada entra no histórico. O texto continua no arquivo da mensagem
# (.git/COMMIT_EDITMSG) até o próximo commit.
#
# Junta os achados do betterleaks (com jq) e das REGRAS em shell do lib.sh. Sem
# o betterleaks, ou se ele falhar, valem só as REGRAS. Nunca exibe o valor encontrado.
#
# Falso positivo: desligue a checagem só naquele repo:
#   git config --local hook.segredos-msg.enabled false

set -uo pipefail
# shellcheck source-path=SCRIPTDIR source=lib.sh
. "$(dirname "$0")/lib.sh"

arquivo=${1:-}

# $1: achados no formato "(mensagem)<TAB>linha<TAB>regra".
bloquear() {
  erro "possível segredo na mensagem do commit"
  printf '%s\n' "$1" | achados
  dicas \
    "corrija e refaça com 'git commit -e -F $arquivo'" \
    "$DICA_FALSO_POSITIVO"
  exit 1
}

# A mensagem até a linha de tesoura do "git commit -v": o diff abaixo dela não
# entra no commit (e o conteúdo já é checado pelo pre-commit). Os comentários
# ficam: com -m, uma linha que começa com o caractere de comentário é gravada.
cc=$(git config core.commentChar 2>/dev/null) || cc="#"
[ "$cc" = auto ] && cc="#"
if ! mensagem=$(awk -v tesoura="$cc ------------------------ >8 ------------------------" \
    '$0 == tesoura { exit } { print }' "$arquivo"); then
  aviso "não foi possível ler a mensagem do commit; checagem pulada."
  exit 0
fi
[ -n "$mensagem" ] || exit 0

# ─── Com betterleaks ─────────────────────────────────────────────────

# Mesmas opções do "segredos", sem --git-diff: a entrada é texto puro. A linha
# do achado é a linha na mensagem.
achados_betterleaks=""
com_betterleaks() {
  local relatorio rc lista
  relatorio=$(printf '%s\n' "$mensagem" |
    betterleaks stdin --redact --no-allow-signatures \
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
    | ["(mensagem)", .location.start_line, (.description // .rule_id)]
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

encontrados=$( {
    printf '%s\n' "$achados_betterleaks"
    printf '%s\n' "$mensagem" |
      awk -v OFS='\t' '{ print "(mensagem)", NR, $0 }' | varrer_regras
  } | juntar_achados)

[ -z "$encontrados" ] || bloquear "$encontrados"
exit 0
