#!/usr/bin/env bash
# commit-msg e pre-push: bloqueia mensagem de commit com coautoria, assinatura
# de ferramenta ou link de sessão, que agentes de IA costumam acrescentar.
#
# Barra toda coautoria, não uma lista de ferramentas: a lista envelheceria. No
# push, verifica de novo os commits que o remoto ainda não tem, porque o
# commit-msg pode ter sido pulado.
#
# Coautoria legítima (programação em dupla): desligue a checagem naquele repo
#   git config --local hook.coautoria.enabled false
# ou só num comando
#   git -c hook.coautoria.enabled=false commit ...

set -uo pipefail
# shellcheck source-path=SCRIPTDIR source=lib.sh
. "$(dirname "$0")/lib.sh"

# Lê a mensagem no stdin e imprime "<prefixo>(mensagem)<TAB>linha<TAB>motivo".
# Só acusa a linha que é o próprio rodapé: citar o assunto no texto é permitido.
varrer() {
  LC_ALL=C awk -v onde="$1(mensagem)" '
    { t = tolower($0); motivo = "" }
    t ~ /^[ \t]*co-?authored-by[ \t]*:/ { motivo = "coautoria" }
    # O começo da linha pode ter emoji ou marcação antes do texto.
    t ~ /^[^a-z0-9]*generated (with|by) .*(claude|copilot|codex|gemini|cursor|chatgpt|openai|anthropic)/ {
      motivo = "assinatura de ferramenta" }
    t ~ /^[ \t]*(claude|copilot|codex|gemini|cursor)-session[ \t]*:/ ||
    t ~ /claude\.ai\/code\/session/ { motivo = "link de sessão" }
    motivo { print onde "\t" NR "\t" motivo }'
}

# $1: achados; demais: dicas próprias de cada etapa.
bloquear() {
  erro "coautoria ou assinatura de ferramenta na mensagem do commit"
  printf '%s\n' "$1" | achados
  shift
  dicas "$@" "$DICA_FALSO_POSITIVO"
  exit 1
}

# ─── commit-msg: um argumento, o arquivo da mensagem ─────────────────

if [ $# -lt 2 ]; then
  if ! mensagem=$(ler_mensagem "${1:-}"); then
    aviso "não foi possível ler a mensagem do commit; checagem pulada."
    exit 0
  fi
  encontrados=$(printf '%s\n' "$mensagem" | varrer "")
  [ -z "$encontrados" ] ||
    bloquear "$encontrados" "retire as linhas indicadas e refaça o commit"
  exit 0
fi

# ─── pre-push: remoto e URL, com as refs no stdin ────────────────────

if ! commits=$(commits_a_enviar "$1" "$2"); then
  erro "não foi possível listar os commits a enviar; push bloqueado."
  exit 1
fi
encontrados=""
while read -r c; do
  [ -n "$c" ] || continue
  if ! achado=$(git log -1 --format=%B "$c" | varrer "${c:0:7} "); then
    erro "não foi possível ler o commit ${c:0:7}; push bloqueado."
    exit 1
  fi
  [ -z "$achado" ] || encontrados+=$achado$'\n'
done <<<"$commits"
[ -z "$encontrados" ] ||
  bloquear "$encontrados" "reescreva a mensagem dos commits indicados (ex.: git rebase -i)"
exit 0
