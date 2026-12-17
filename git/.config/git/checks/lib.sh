# shellcheck shell=bash
# Funções comuns às checagens dos git hooks. Uso: . "$(dirname "$0")/lib.sh"
#
# Regra das checagens: ferramenta ausente ou erro do ambiente -> aviso e segue;
# checagem que rodou e encontrou problema -> bloqueia (exit 1).

# Prefixo das mensagens: nome do script sem extensão (ex.: "segredos").
CHECAGEM=$(basename "$0" .sh)

aviso() { printf '[%s] aviso: %s\n' "$CHECAGEM" "$*" >&2; }
erro()  { printf '[%s] ERRO: %s\n' "$CHECAGEM" "$*" >&2; }
tem()   { command -v "$1" >/dev/null 2>&1; }
