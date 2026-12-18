#!/usr/bin/env bash
# pre-commit: bloqueia o commit se alguma linha adicionada no stage parece
# conter um segredo (token, chave privada, senha em URL...).
#
# Usa o betterleaks (com jq) se estiver instalado. Sem ele, ou se ele falhar,
# cai para uma lista curta de padrões em shell, que detecta menos. Nenhum dos
# dois exibe o valor encontrado: a saída lista só arquivo, linha e regra.
#
# Comentários de liberação ("betterleaks:allow", "gitleaks:allow") são
# ignorados de propósito. Falso positivo: desligue a checagem só naquele repo:
#   git config --local hook.segredos.enabled false

set -uo pipefail
# shellcheck source-path=SCRIPTDIR source=lib.sh
. "$(dirname "$0")/lib.sh"

# $1: achados no formato "arquivo<TAB>linha<TAB>regra".
bloquear() {
  erro "possível segredo no stage"
  printf '%s\n' "$1" | achados
  dicas \
    "tire do stage com 'git restore --staged <arquivo>'" \
    "falso positivo? desligue neste repo com 'git config hook.segredos.enabled false'"
  exit 1
}

if tem betterleaks && tem jq; then
  # Opções do git diff conforme a documentação do betterleaks: sem helpers de
  # diff do repo, sem cor e com prefixos fixos para os caminhos saírem certos.
  # --exit-code 2 separa "encontrou segredo" (2) de erro ou varredura
  # incompleta (1). Validação e análise desligadas: não enviar nada para fora.
  # O jq devolve só arquivo, linha e a descrição da regra, nunca o valor.
  com_betterleaks() {
    local diff relatorio rc lista
    diff=$(git diff --cached --no-ext-diff --no-textconv --no-color \
      --src-prefix=a/ --dst-prefix=b/) || {
      aviso "não foi possível ler o diff do stage; usando a checagem em shell."
      return
    }
    [ -n "$diff" ] || exit 0
    relatorio=$(printf '%s\n' "$diff" |
      betterleaks stdin --git-diff --redact --no-allow-signatures \
        --validate=false --analyze=false --no-banner --log-level error \
        --exit-code 2 --jsonl --output -)
    rc=$?
    case $rc in
      0) exit 0 ;;
      2) ;;
      *) aviso "betterleaks falhou (código $rc); usando a checagem em shell."
         return ;;
    esac
    lista=$(printf '%s\n' "$relatorio" | jq -r 'select(.finding) | .finding
      | [.location.path, .location.start_line, (.description // .rule_id)]
      | @tsv') || {
      aviso "não foi possível ler o relatório do betterleaks; usando a checagem em shell."
      return
    }
    bloquear "$(printf '%s\n' "$lista" | sort -t$'\t' -k1,1 -k2,2n -u)"
  }
  com_betterleaks
elif tem betterleaks; then
  aviso "jq não instalado; usando a checagem em shell, que detecta menos."
else
  aviso "betterleaks não instalado; usando a checagem em shell, que detecta menos."
fi

# ─── Checagem em shell (REGRAS e funções no lib.sh) ──────────────────

if ! adicionadas=$(git -c core.quotePath=false diff --cached -U0 --no-color \
    --no-ext-diff --diff-filter=ACMR --src-prefix=a/ --dst-prefix=b/ |
    linhas_adicionadas); then
  aviso "não foi possível ler o diff do stage; checagem pulada."
  exit 0
fi
[ -n "$adicionadas" ] || exit 0

encontrados=$(printf '%s\n' "$adicionadas" | varrer_regras)

[ -z "$encontrados" ] || bloquear "$encontrados"
exit 0