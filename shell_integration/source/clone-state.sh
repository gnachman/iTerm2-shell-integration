# Reads the state `it2 clone` sends to a new shell, for the shells whose own syntax can't take it
# apart (fish, nushell, xonsh and tcsh). Their scripts carry this file in base64 and run it with
# sh -s, so the rules for which variables to take live in one place; zsh and bash do the same in
# their own syntax.
#
# Usage: ITERM2_CLONE_STATE=STATE sh -s -- FORMAT
#        sh -s -- baseline
#        ITERM2_CLONE_BASELINE=BASELINE sh -s -- report
#
# STATE is single-quoted shell words in base64 (with - and _ for + and /, unpadded), the other
# shell's directory and then NAME=VALUE for each of its exported variables (or a bare NAME, from
# Clone Session, for one the other shell unset), which may well hold
# secrets. So it comes in the environment, which only its owner can read, and never goes in an
# argument, to this or any command this runs: any user can read a process's arguments. Values go
# to other commands only on their input.
# FORMAT says how to print what to take:
#   nul   the directory, then each name and its value, each followed by a NUL byte; a name to
#         unset comes as -NAME with an empty value
#   tcsh  a setenv or unsetenv command for each variable, then one setting
#         _iterm2_clone_directory
# The directory is the other shell's own name for it, through symbolic links, if it's still it.
# Variables that belong to a session, a connection, a terminal or a shell aren't taken.
# Exits nonzero, printing nothing, if STATE can't be read; otherwise zero, whichever variables
# were taken. Says nothing on stderr: the shell that runs this shows it.
#
# baseline and report are for tcsh, which can't compare its variables itself, to report its state
# for Clone Session (see iterm2_shell_integration.zsh). baseline prints, in base64 on one line,
# the exported variables this was started with. report prints STATE, in the form above and in
# base64url, for the exported variables changed since ITERM2_CLONE_BASELINE, which baseline
# printed: the directory, NAME=VALUE for each one added or changed, and a bare NAME for each one
# removed. With ITERM2_CLONE_ID it also sends that to iTerm2 on stderr when it differs from
# ITERM2_CLONE_REPORTED.

# report writes to the shell's stderr, kept as 3.
exec 3>&2 2>/dev/null

# Values are printed with printf, which must be the shell's own: an external one would get them as
# arguments. Built into dash, bash, busybox and zsh, but not every ksh.
case $(command -v printf) in
  printf) ;;
  *) exit 1 ;;
esac

# Whether a variable belongs to a session, a connection, a terminal or a shell, so a clone neither
# takes nor sends it. Every shell's script leaves out the same names, so a state goes to a clone
# in another shell the same: keep the lists in step.
skips() {
  case $1 in
    ''|[0-9]*|*[!A-Za-z0-9_]*) return 0 ;;
    PWD|_|OLDPWD|SHLVL|TERM|TERM_PROGRAM|TERM_PROGRAM_VERSION|TERM_FEATURES|TERM_SESSION_ID) return 0 ;;
    COLORTERM|LC_TERMINAL|LC_TERMINAL_VERSION|COLUMNS|LINES|WINDOWID|GPG_TTY|XPC_SERVICE_NAME|XPC_FLAGS) return 0 ;;
    TMUX|TMUX_PANE|STY|WINDOW|ZELLIJ|ZELLIJ_*|XDG_SESSION_ID) return 0 ;;
    SSH_CONNECTION|SSH_CLIENT|SSH_TTY|SSH_AUTH_SOCK|SSH_AGENT_PID|DISPLAY) return 0 ;;
    PS1|PS2|PS3|PS4|PROMPT|PROMPT_COMMAND|RPROMPT|RPS1|RPS2|VIRTUAL_ENV_PROMPT|_OLD_VIRTUAL_*|_OLD_FISH_PROMPT_OVERRIDE) return 0 ;;
    BASH|BASH_*|BASHOPTS|SHELLOPTS|EUID|UID|PPID|HOSTNAME|HOSTTYPE|MACHTYPE|OSTYPE) return 0 ;;
    FISH_VERSION|NU_VERSION|XONSH*|CURRENT_FILE|FILE_PWD|LAST_EXIT_CODE|LAST_RETURN_CODE|CMD_DURATION_MS) return 0 ;;
    IT2_*|ITERM_*|iterm2_*|__iterm2_*|_iterm2_*|__bp_*) return 0 ;;
    ITERM2_SQUELCH_*) return 1 ;;
    ITERM2_*) return 0 ;;
  esac
  return 1
}

# baseline and report read the variables this was started with, so everything they set is
# prefixed, which the names above leave out, rather than overwrite one of them.
case $1 in
  baseline|report)
    # Sets __iterm2_reply to $1 in single quotes, without starting a process.
    __iterm2_quote() {
      __iterm2_rest=$1
      __iterm2_reply=
      while :; do
        case $__iterm2_rest in
          *\'*) __iterm2_reply="$__iterm2_reply${__iterm2_rest%%\'*}'\\''"; __iterm2_rest=${__iterm2_rest#*\'} ;;
          *) __iterm2_reply="'$__iterm2_reply$__iterm2_rest'"; break ;;
        esac
      done
    }
    # Taken first, so the commands this runs don't get them.
    __iterm2_baseline=${ITERM2_CLONE_BASELINE-}
    __iterm2_id=${ITERM2_CLONE_ID-}
    __iterm2_reported=${ITERM2_CLONE_REPORTED-}
    unset ITERM2_CLONE_BASELINE ITERM2_CLONE_ID ITERM2_CLONE_REPORTED
    # The names of the variables this was started with. A line of a value can look like one of
    # export -p's, so only the names of variables that are set count.
    __iterm2_names=
    for __iterm2_name in $(export -p | LC_ALL=C sed -n 's/^export \([A-Za-z_][A-Za-z0-9_]*\).*/\1/p'); do
      eval "[ -n \"\${$__iterm2_name+x}\" ]" && __iterm2_names="$__iterm2_names
$__iterm2_name"
    done
    if [ "$1" = baseline ]; then
      # Shell code that sets __iterm2_b_NAME for each and __iterm2_baseline_names to the names.
      {
        for __iterm2_name in $__iterm2_names; do
          eval "__iterm2_quote \"\${$__iterm2_name}\""
          printf '__iterm2_b_%s=%s\n' "$__iterm2_name" "$__iterm2_reply"
        done
        __iterm2_quote "$__iterm2_names"
        printf '__iterm2_baseline_names=%s\n' "$__iterm2_reply"
      } | base64 | tr -d '\n'
      exit 0
    fi
    # Only assignments of quoted words, which baseline wrote, so eval just sets them.
    __iterm2_baseline=$(printf '%s' "$__iterm2_baseline" | base64 -d 2>/dev/null) || exit 1
    eval "$__iterm2_baseline" || exit 1
    # The integration script moves it2's directory to the front of PATH after the baseline is
    # taken, which shouldn't count as a change.
    __iterm2_bin=$HOME/.iterm2/bin
    if [ -n "${__iterm2_b_PATH+x}" ] && [ -d "$__iterm2_bin" ]; then
      __iterm2_rest=$__iterm2_b_PATH
      __iterm2_b_PATH=$__iterm2_bin
      while [ -n "$__iterm2_rest" ]; do
        __iterm2_dir=${__iterm2_rest%%:*}
        case $__iterm2_rest in *:*) __iterm2_rest=${__iterm2_rest#*:} ;; *) __iterm2_rest= ;; esac
        [ "$__iterm2_dir" = "$__iterm2_bin" ] || __iterm2_b_PATH=$__iterm2_b_PATH:$__iterm2_dir
      done
    fi
    __iterm2_directory=$PWD
    [ -n "$__iterm2_directory" ] && [ "$__iterm2_directory" -ef . ] || __iterm2_directory=$(pwd -P)
    __iterm2_quote "$__iterm2_directory"
    __iterm2_words=$__iterm2_reply
    for __iterm2_name in $__iterm2_names; do
      skips "$__iterm2_name" && continue
      eval "__iterm2_value=\${$__iterm2_name}; __iterm2_was=\${__iterm2_b_$__iterm2_name-}; __iterm2_had=\${__iterm2_b_$__iterm2_name+x}"
      [ -n "$__iterm2_had" ] && [ "$__iterm2_was" = "$__iterm2_value" ] && continue
      __iterm2_quote "$__iterm2_name=$__iterm2_value"
      __iterm2_words="$__iterm2_words $__iterm2_reply"
    done
    for __iterm2_name in ${__iterm2_baseline_names-}; do
      skips "$__iterm2_name" && continue
      case "
$__iterm2_names
" in
        *"
$__iterm2_name
"*) ;;
        *) __iterm2_words="$__iterm2_words '$__iterm2_name'" ;;
      esac
    done
    __iterm2_encoded=$(printf '%s' "$__iterm2_words" | base64 | tr -d '\n=' | tr '+/' '-_')
    # ITERM2_CLONE_ID is the token and key, TOKEN:KEY, given here in the environment rather than
    # as arguments, which any user can read. The report goes out only if the state changed since
    # ITERM2_CLONE_REPORTED, the last one, and in any case the state is printed to be that next
    # time.
    if [ -n "$__iterm2_id" ] && [ -n "$__iterm2_encoded" ] && [ "$__iterm2_encoded" != "$__iterm2_reported" ]; then
      printf '\033]1337;CloneState=%s:%s\007' "$__iterm2_id" "$__iterm2_encoded" >&3
    fi
    printf '%s' "$__iterm2_encoded"
    exit 0
    ;;
esac
format=$1

# Names are matched byte by byte: in another locale some shells take letters outside ASCII for
# ones in A-Z.
LC_ALL=C
export LC_ALL
state=${ITERM2_CLONE_STATE-}
unset ITERM2_CLONE_STATE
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

# Whether NAME=VALUE or a bare NAME in $1 is to be taken; sets name, and value for NAME=VALUE.
# Leaves unsetting empty for NAME=VALUE and sets it to 1 for NAME.
take() {
  name=${1%%=*}
  case $1 in
    *=*) value=${1#*=}; unsetting= ;;
    *) value=; unsetting=1 ;;
  esac
  ! skips "$name"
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
      if ! take "$entry"; then
        :
      elif [ -n "$unsetting" ]; then
        printf -- '-%s\0\0' "$name"
      else
        printf '%s\0%s\0' "$name" "$value"
      fi
    done
    ;;
  tcsh)
    for entry in "$@"; do
      if ! take "$entry"; then
        :
      elif [ -n "$unsetting" ]; then
        printf 'unsetenv %s\n' "$name"
      else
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
