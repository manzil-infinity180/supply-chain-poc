# Shared helpers for the demo recordings: narrated comments + visible commands.
CYAN=$'\033[1;36m'; GREEN=$'\033[1;32m'; DIM=$'\033[2m'; RESET=$'\033[0m'

say() {          # a comment line, like a human explaining before typing
  echo
  echo "${CYAN}# $*${RESET}"
  sleep 1.2
}

run() {          # show the command, pause as if typing, then execute it
  echo "${GREEN}\$ $*${RESET}"
  sleep 0.8
  eval "$@"
  sleep 1.5
}
