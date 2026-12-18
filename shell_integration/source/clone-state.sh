# Reads the state `it2 clone` sends to a new shell, for the shells whose own syntax can't take it
# apart (fish, nushell, xonsh and tcsh). Their scripts carry this file in base64 and run it with
# sh -s, so the rules for which variables to take live in one place; zsh and bash do the same in
# their own syntax.
#
# Usage: ITERM2_CLONE_STATE=STATE sh -s -- FORMAT
#
# STATE is single-quoted shell words in base64 (with - and _ for + and /, unpadded), the other
# shell's directory and then NAME=VALUE for each of its exported variables, which may well hold
# secrets. So it comes in the environment, which only its owner can read, and never goes in an
# argument, to this or any command this runs: any user can read a process's arguments. Values go
# to other commands only on their input.
# FORMAT says how to print what to take:
#   nul   the directory, then each name and its value, each followed by a NUL byte
#   tcsh  a setenv command for each variable, then one setting _iterm2_clone_directory
# The directory is the other shell's own name for it, through symbolic links, if it's still it.
# Variables that belong to a session, a connection, a terminal or a shell aren't taken.
# Exits nonzero, printing nothing, if STATE can't be read; otherwise zero, whichever variables
# were taken. Says nothing on stderr: the shell that runs this shows it.

# Names are matched byte by byte: in another locale some shells take letters outside ASCII for
# ones in A-Z.
LC_ALL=C
export LC_ALL
exec 2>/dev/null

format=$1
state=${ITERM2_CLONE_STATE-}
unset ITERM2_CLONE_STATE
# Values are printed with printf, which must be the shell's own: an external one would get them as
# arguments. Built into dash, bash, busybox and zsh, but not every ksh.
case $(command -v printf) in
  printf) ;;
  *) exit 1 ;;
esac
encoded=$(printf '%s' "$state" | tr -- '-_' '+/')
case $encoded in
  ''|*[!A-Za-z0-9+/]*) exit 1 ;;
esac
while [ $(( ${#encoded} % 4 )) -ne 0 ]; do encoded="$encoded="; done
decoded=$(printf '%s' "$encoded" | base64 -d 2>/dev/null) || exit 1
# Only quoted words, which iTerm2 wrote, so eval just splits them.
eval "set -- $decoded" 2>/dev/null || exit 1
[ $# -gt 0 ] || exit 1
directory=$1
shift

# Whether NAME=VALUE in $1 is to be taken; sets name and value.
take() {
  case $1 in
    *=*) ;;
    *) return 1 ;;
  esac
  name=${1%%=*}
  value=${1#*=}
  # The same as zsh.in and bash.1 leave out, plus fish's, nushell's and xonsh's own: keep the
  # three lists in step.
  case $name in
    ''|[0-9]*|*[!A-Za-z0-9_]*) return 1 ;;
    PWD|_|OLDPWD|SHLVL|TERM|TERM_PROGRAM|TERM_PROGRAM_VERSION|TERM_FEATURES|TERM_SESSION_ID) return 1 ;;
    COLORTERM|LC_TERMINAL|LC_TERMINAL_VERSION|COLUMNS|LINES|WINDOWID|GPG_TTY) return 1 ;;
    TMUX|TMUX_PANE|STY|WINDOW|ZELLIJ|ZELLIJ_*|XDG_SESSION_ID) return 1 ;;
    SSH_CONNECTION|SSH_CLIENT|SSH_TTY|SSH_AUTH_SOCK|SSH_AGENT_PID|DISPLAY) return 1 ;;
    PS1|PS2|PS3|PS4|PROMPT|PROMPT_COMMAND|VIRTUAL_ENV_PROMPT|_OLD_VIRTUAL_*|_OLD_FISH_PROMPT_OVERRIDE) return 1 ;;
    BASH|BASH_*|BASHOPTS|SHELLOPTS|EUID|UID|PPID|HOSTNAME|HOSTTYPE|MACHTYPE|OSTYPE) return 1 ;;
    FISH_VERSION|NU_VERSION|XONSH*|CURRENT_FILE|FILE_PWD|LAST_EXIT_CODE|CMD_DURATION_MS) return 1 ;;
    IT2_*|ITERM_*) return 1 ;;
    ITERM2_SQUELCH_*) ;;
    ITERM2_*) return 1 ;;
  esac
  return 0
}

for entry in "$@"; do
  case $entry in
    PWD=*)
      if [ "${entry#PWD=}" -ef "$directory" ]; then
        directory=${entry#PWD=}
      fi
      ;;
  esac
done

# Sets reply to $1 as a single-quoted tcsh word. tcsh expands history even in single quotes, and
# a newline in them needs a backslash. One sed pass does all three, so a long value with many of
# them doesn't take long; most values have none. The x keeps the value's trailing newlines from
# command substitution, and the newline printf adds is taken back off.
tcsh_quote() {
  case $1 in
    *[\'!]*|*"
"*)
      reply=$(printf '%s\n' "$1" | sed -e "s/'/'\\\\''/g" -e 's/!/\\!/g' -e '$!s/$/\\/'; printf x)
      reply=${reply%x}
      reply=${reply%"
"}
      ;;
    *) reply=$1 ;;
  esac
  reply="'$reply'"
}

case $format in
  nul)
    printf '%s\0' "$directory"
    for entry in "$@"; do
      if take "$entry"; then
        printf '%s\0%s\0' "$name" "$value"
      fi
    done
    ;;
  tcsh)
    for entry in "$@"; do
      if take "$entry"; then
        tcsh_quote "$value"
        printf 'setenv %s %s\n' "$name" "$reply"
      fi
    done
    tcsh_quote "$directory"
    printf 'set _iterm2_clone_directory = %s\n' "$reply"
    ;;
  *)
    exit 1
    ;;
esac
