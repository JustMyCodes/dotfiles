#!/usr/bin/env bash
# pre-commit: bloqueia o commit se alguma linha adicionada no stage parece
# conter um segredo (token, chave privada, senha em URL...).
#
# Usa o gitleaks se estiver instalado. Sem ele, ou se ele falhar, cai para uma
# lista curta de padrões em shell, que detecta menos. Nenhum dos dois exibe o
# valor encontrado.
#
# Falso positivo: acrescente o comentário "gitleaks:allow" na linha, ou
# desligue a checagem só naquele repo:
#   git config --local hook.segredos.enabled false

set -uo pipefail
# shellcheck source-path=SCRIPTDIR source=lib.sh
. "$(dirname "$0")/lib.sh"

DICA="Tire o segredo do stage (git restore --staged <arquivo>). Se for falso positivo, acrescente o comentário 'gitleaks:allow' na linha."

if tem gitleaks; then
  # --exit-code 2 separa "encontrou segredo" (2) de erro do gitleaks (1).
  gitleaks git --staged --redact --no-banner --log-level warn --exit-code 2 -v
  rc=$?
  case $rc in
    0) exit 0 ;;
    2) erro "possível segredo no stage (valores ocultos acima). $DICA"; exit 1 ;;
    *) aviso "gitleaks falhou (código $rc); usando a checagem em shell." ;;
  esac
else
  aviso "gitleaks não instalado; usando a checagem em shell, que detecta menos."
fi

# ─── Checagem em shell ───────────────────────────────────────────────

# Trios: nome, caixa (c = exata, i = ignora maiúsculas) e regex (ERE do awk).
# Sem barra invertida nas regex: o awk -v interpretaria os escapes.
REGRAS=(
  chave-privada c "BEGIN[A-Z ]*PRIVATE KEY"
  aws-access-key c "(AKIA|ASIA)[0-9A-Z]{16}"
  github-token c "(gh[pousr]_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{22,})"
  gitlab-token c "glpat-[A-Za-z0-9_-]{20,}"
  slack-token c "xox[abprs]-[A-Za-z0-9-]{10,}"
  jwt c "eyJ[A-Za-z0-9_-]{10,}[.]eyJ[A-Za-z0-9_-]{10,}[.]"
  url-com-senha c "[A-Za-z][A-Za-z0-9+.-]*://[^/:@[:space:]]+:[^/@[:space:]]+@"
  senha-literal i "(password|passwd|senha|secret|token|api_?key)[\"']?[[:space:]]*[:=][[:space:]]*[\"'][^\"'[:space:]]{8,}"
)

# Linhas adicionadas no stage, no formato "arquivo<TAB>linha<TAB>conteúdo".
# Linhas removidas não contam: tirar um segredo do código não deve bloquear.
if ! adicionadas=$(git -c core.quotePath=false diff --cached -U0 --no-color \
    --no-ext-diff --diff-filter=ACMR | awk '
  /^\+\+\+ / { arq = substr($0, 7); sub(/\t$/, "", arq); next }
  /^@@ /     { split($3, a, ","); linha = substr(a[1], 2) + 0; next }
  /^\+/      { print arq "\t" linha "\t" substr($0, 2); linha++ }
'); then
  aviso "não foi possível ler o diff do stage; checagem pulada."
  exit 0
fi
[ -n "$adicionadas" ] || exit 0

achados=""
for ((i = 0; i < ${#REGRAS[@]}; i += 3)); do
  achados+=$(printf '%s\n' "$adicionadas" | awk -F'\t' \
    -v nome="${REGRAS[i]}" -v caixa="${REGRAS[i+1]}" -v re="${REGRAS[i+2]}" '
    {
      texto = (caixa == "i") ? tolower($3) : $3
      if (texto ~ re && $3 !~ /gitleaks:allow/) print "  " $1 ":" $2 "  (" nome ")"
    }')$'\n'
done
achados=$(printf '%s' "$achados" | sed '/^$/d')

if [ -n "$achados" ]; then
  erro "possível segredo no stage (valor oculto):"
  printf '%s\n' "$achados" >&2
  erro "$DICA"
  exit 1
fi
exit 0
