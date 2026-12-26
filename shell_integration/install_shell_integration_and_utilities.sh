#!/bin/bash
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License
# as published by the Free Software Foundation; either version 2
# of the License, or (at your option) any later version.
# 
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
# 
# You should have received a copy of the GNU General Public License
# along with this program; if not, write to the Free Software
# Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA  02110-1301, USA.


function die() {
  echo "${1}"
  exit 1
}

function join { 
  local IFS="$1";
  shift;
  echo "$*"
}

type printf > /dev/null 2>&1 || die "Shell integration requires the printf binary to be in your path."

UTILITIES=(imgcat imgls it2api it2attention it2check it2copy it2dl it2getvar it2git it2setcolor it2setkeylabel it2tip it2ul it2universion it2profile it2cat)

# Non-POSIX shells may leave POSIX shell path in the $SHELL; perform an additional check.
if [ -n "${XONSHRC}" ]; then
  SHELL=xonsh
else
  SHELL=${SHELL##*/}
fi

URL=""
HOME_PREFIX='${HOME}'
DOTDIR="$HOME"
SHELL_AND='&&'
QUOTE=''
# Set by shells that load the script from a directory instead of from a dotfile.
FILENAME_OVERRIDE=''
NO_DOTFILE=''
# Quote character for the path in the printed "source" hint.
SOURCE_HINT_QUOTE=''
if [ "${SHELL}" = tcsh ]
then
  URL="https://iterm2.com/shell_integration/v2/tcsh"
  SCRIPT="${HOME}/.login"
  QUOTE='"'
  ALIASES_ARRAY=()
  for U in "${UTILITIES[@]}"
  do
    ALIASES_ARRAY+=("alias $U ~/.iterm2/$U")
  done
  ALIASES=$(join "; " "${ALIASES_ARRAY[@]}")
fi
if [ "${SHELL}" = zsh ]
then
  URL="https://iterm2.com/shell_integration/v2/zsh"
  if [ -d "$ZDOTDIR" -a ! -f "${HOME}/.iterm2_shell_integration.${SHELL}" ]; then
    echo "Using ZDOTDIR of $ZDOTDIR"
    DOTDIR="$ZDOTDIR"
    HOME_PREFIX='${ZDOTDIR}'
  fi
  SCRIPT="${DOTDIR}/.zshrc"
  QUOTE='"'
  PATH_LINE="export PATH=\"$HOME_PREFIX/.iterm2:\$PATH\""
fi
if [ "${SHELL}" = bash ]
then
  URL="https://iterm2.com/shell_integration/v2/bash"
  test -f "${HOME}/.bash_profile" && SCRIPT="${HOME}/.bash_profile" || SCRIPT="${HOME}/.profile"
  QUOTE='"'
  PATH_LINE='export PATH="$HOME/.iterm2:$PATH"'
fi
if [ "${SHELL}" = fish ]
then
  echo "Make sure you have fish 2.3 or later. Your version is:"
  fish -v

  URL="https://iterm2.com/shell_integration/v2/fish"
  mkdir -p "${HOME}/.config/fish"
  SCRIPT="${HOME}/.config/fish/config.fish"
  HOME_PREFIX='{$HOME}'
  SHELL_AND='; and'
  ALIASES_ARRAY=()
  for U in "${UTILITIES[@]}"
  do
    ALIASES_ARRAY+=("alias $U=~/.iterm2/$U")
  done
  ALIASES=$(join "; " "${ALIASES_ARRAY[@]}")
fi
if [ "${SHELL}" = xonsh ]
then
  URL="https://iterm2.com/shell_integration/v2/xonsh"
  if [ -n "${XDG_CONFIG_HOME}" ]; then
    CONFIG_HOME="${XDG_CONFIG_HOME}"
  else
    CONFIG_HOME="${HOME}/.config"
  fi
  mkdir -p "${CONFIG_HOME}/xonsh/rc.d/"
  # xonsh runs every .xsh file in rc.d at startup, so the script goes there
  # directly and there is no dotfile to edit. This also replaces the source
  # line older installers wrote to this file, which never worked: xonsh keeps
  # the braces in "{$HOME}", and its source refuses a .xonsh extension.
  FILENAME_OVERRIDE="${CONFIG_HOME}/xonsh/rc.d/iterm2.xsh"
  NO_DOTFILE=1
  # shellcheck disable=SC2016 # xonsh code, $PATH and $HOME are for xonsh to expand
  PATH_LINE='$PATH.insert(0, $HOME + "/.iterm2")'
fi
if [ "${SHELL}" = nu ]
then
  URL="https://iterm2.com/shell_integration/v2/nu"
  # nushell sources every .nu file in its autoload directories at startup,
  # after config.nu, so there is no dotfile to edit -- dropping the script in
  # place is the whole installation. Ask nu which directory to use rather than
  # guessing. nushell 0.102 and later read the user autoload directory under
  # the config directory ($nu.user-autoload-dirs). 0.100 and 0.101 only read
  # the vendor autoload directories, so there the script goes into the per-user
  # one under the data directory, which every later version reads too.
  # shellcheck disable=SC2016 # nushell code, $nu is for nu to expand
  NU_AUTOLOAD_DIR=$(nu --no-config-file -c 'print ($nu.user-autoload-dirs? | default [($nu.data-dir | path join vendor autoload)] | first)' 2>/dev/null)
  if [ -z "${NU_AUTOLOAD_DIR}" ]; then
    # Only reached when nu itself cannot be run, so assume a current nushell
    # and its user autoload directory. nushell honors XDG_CONFIG_HOME on every
    # platform, but only when it is an absolute path -- that requirement came
    # in with XDG support in 0.92. Otherwise it uses the platform config
    # directory, which on macOS is ~/Library/Application Support, not ~/.config.
    NU_UNAME=$(uname 2>/dev/null) || NU_UNAME=""
    case "${XDG_CONFIG_HOME:-}" in
      /*)
        NU_CONFIG_DIR="${XDG_CONFIG_HOME}/nushell"
        ;;
      *)
        if [ "${NU_UNAME}" = Darwin ]; then
          NU_CONFIG_DIR="${HOME}/Library/Application Support/nushell"
        else
          # Also covers uname being absent or failing.
          NU_CONFIG_DIR="${HOME}/.config/nushell"
        fi
        ;;
    esac
    NU_AUTOLOAD_DIR="${NU_CONFIG_DIR}/autoload"
  fi
  mkdir -p "${NU_AUTOLOAD_DIR}"
  FILENAME_OVERRIDE="${NU_AUTOLOAD_DIR}/iterm2_shell_integration.nu"
  NO_DOTFILE=1
  # The path contains a space on macOS (~/Library/Application Support), and an
  # unquoted path is a parse error in nu. Single quotes, because nu does not
  # process escapes inside them.
  SOURCE_HINT_QUOTE="'"
  # shellcheck disable=SC2016 # nushell code, written to the script as is
  PATH_LINE='$env.PATH = ($env.PATH | prepend ($env.HOME | path join ".iterm2"))'
fi
if [ "${URL}" = "" ]
then
  die "Your shell, ${SHELL}, is not supported yet. Only bash, fish, nu, tcsh, xonsh and zsh are supported. Sorry!"
  exit 1
fi

FILENAME="${FILENAME_OVERRIDE:-${DOTDIR}/.iterm2_shell_integration.${SHELL}}"
RELATIVE_FILENAME="${HOME_PREFIX}/.iterm2_shell_integration.${SHELL}"
echo "Downloading script from ${URL} and saving it to ${FILENAME}..."
curl -SsL "${URL}" > "${FILENAME}" || die "Couldn't download script from ${URL}"
chmod +x "${FILENAME}"
if [ -z "${NO_DOTFILE}" ]; then
  echo "Checking if ${SCRIPT} contains iterm2_shell_integration..."
  if ! grep iterm2_shell_integration "${SCRIPT}" > /dev/null 2>&1; then
	echo "Appending source command to ${SCRIPT}..."
	cat <<-EOF >> "${SCRIPT}"

	test -e ${QUOTE}${RELATIVE_FILENAME}${QUOTE} ${SHELL_AND} source ${QUOTE}${RELATIVE_FILENAME}${QUOTE}

EOF
  fi
fi

test -d "$DOTDIR/.iterm2" || mkdir "$DOTDIR/.iterm2"
for U in "${UTILITIES[@]}"
do
  echo "Downloading $U..."
  curl -SsL "https://iterm2.com/utilities/$U" > "$DOTDIR/.iterm2/$U" && chmod +x "$DOTDIR/.iterm2/$U"
done

# An it2ssh in .iterm2 from iTerm2 3.7.10 or earlier doesn't send it2sshBind, so iTerm2 won't let
# Split Pane, Duplicate Session or workgroup peers reconnect to its sessions. It is on PATH (and
# may be aliased) ahead of the it2ssh bundled with iTerm2. Upgrade it to the current it2ssh from
# iterm2.com. A download that fails, or that is itself outdated, is not installed; then an
# outdated copy is removed so the bundled it2ssh is used. A current copy, or one that can't be
# read, is left alone. POSIX sh only, so it also works under dash.
IT2SSH_NEW=$(mktemp 2>/dev/null || mktemp -t it2ssh)
if [ -n "$IT2SSH_NEW" ] &&
   curl -SsfL "https://iterm2.com/utilities/it2ssh" > "$IT2SSH_NEW" &&
   grep -q -F it2sshBind "$IT2SSH_NEW"; then
  IT2SSH_CURRENT=1
else
  IT2SSH_CURRENT=''
fi
upgrade_outdated_it2ssh() {
  IT2SSH_PATH="$1/.iterm2/it2ssh"
  if [ -f "$IT2SSH_PATH" ] || [ -L "$IT2SSH_PATH" ]; then
    grep -q -F it2sshBind "$IT2SSH_PATH" 2>/dev/null
    # 1 means it was read and has no match. 2 means it couldn't be read.
    test $? -eq 1 || return 0
    if [ -n "$IT2SSH_CURRENT" ] &&
       rm -f "$IT2SSH_PATH" &&
       cp "$IT2SSH_NEW" "$IT2SSH_PATH" &&
       chmod +x "$IT2SSH_PATH"; then
      echo "Upgraded the outdated it2ssh in $1/.iterm2."
    elif rm -f "$IT2SSH_PATH"; then
      echo "Removed an outdated it2ssh from $1/.iterm2. The one bundled with iTerm2 will be used."
    fi
  fi
}
upgrade_outdated_it2ssh "$DOTDIR"
test "$DOTDIR" = "$HOME" || upgrade_outdated_it2ssh "$HOME"
test -n "$IT2SSH_NEW" && rm -f "$IT2SSH_NEW"

# iTerm2's it2 command: a wrapper at ~/.iterm2/bin/it2, which the shell-integration script puts
# first on PATH, and the Python program it runs, named by the hash the wrapper expects. Always
# under $HOME, whatever DOTDIR is, because the shell-integration scripts and Claude Code hooks
# look there. No alias: on a Mac the wrapper hands off to the native it2 iTerm2 puts on PATH.
# The two files must come from the same build, so a pair whose hashes disagree is skipped
# rather than leaving a wrapper that names a missing file.
echo "Downloading it2..."
IT2_TMP=$(mktemp -d 2>/dev/null || mktemp -d -t it2)
if [ -n "$IT2_TMP" ] &&
   curl -SsfL "https://iterm2.com/shell_integration/v2/it2-wrapper" > "$IT2_TMP/it2" &&
   curl -SsfL "https://iterm2.com/shell_integration/v2/it2.py" > "$IT2_TMP/it2.py"; then
  IT2_HASH=$(sed -n 's/.*it2\.\([0-9a-f]\{16\}\)\.py.*/\1/p' "$IT2_TMP/it2" | head -n 1)
  if command -v shasum > /dev/null 2>&1; then
    IT2_ACTUAL=$(shasum -a 256 "$IT2_TMP/it2.py" | cut -c1-16)
  elif command -v sha256sum > /dev/null 2>&1; then
    IT2_ACTUAL=$(sha256sum "$IT2_TMP/it2.py" | cut -c1-16)
  else
    IT2_ACTUAL="$IT2_HASH"
  fi
  if [ -n "$IT2_HASH" ] && [ "$IT2_HASH" = "$IT2_ACTUAL" ]; then
    mkdir -p "$HOME/.iterm2/bin" &&
      mv "$IT2_TMP/it2.py" "$HOME/.iterm2/it2.$IT2_HASH.py" &&
      chmod +x "$IT2_TMP/it2" &&
      mv "$IT2_TMP/it2" "$HOME/.iterm2/bin/it2" ||
      echo "Skipping it2: couldn't install it."
  else
    echo "Skipping it2: the downloaded files don't match each other."
  fi
else
  echo "Skipping it2: couldn't download it."
fi
test -n "$IT2_TMP" && rm -rf "$IT2_TMP"

echo "Configuring utilities..."
echo "$ALIASES" >> "${FILENAME}"
test -n "$PATH_LINE" && echo "$PATH_LINE" >> "${FILENAME}"
echo ""
echo "--------------------------------------------------------------------------------"
echo ""
echo "Done."
echo "iTerm2 shell integration was installed!"
echo ""
echo "A script was installed to ${FILENAME}"
echo "Utilities were installed to ${DOTDIR}/.iterm2 and configured in ${FILENAME}."
echo ""
echo "To make it work right now, do:"
echo "  source ${SOURCE_HINT_QUOTE}${FILENAME}${SOURCE_HINT_QUOTE}"
echo
if [ -z "${NO_DOTFILE}" ]; then
  echo "This line was also added to ${SCRIPT}, so the next time you log in it will be loaded automatically."
else
  echo "It went into a directory ${SHELL} loads at startup, so the next time you log in it will be loaded automatically."
fi
echo ""
echo "--------------------------------------------------------------------------------"
echo ""
echo "You will also have these commands:"
echo "imgcat filename"
echo "  Displays the image inline."
echo "imgls"
echo "  Shows a directory listing with image thumbnails."
echo "it2api"
echo "  Command-line utility to manipulate iTerm2."
echo "it2attention start|stop|fireworks"
echo "  Gets your attention."
echo "it2cat filename"
echo "  Prints a file and renders it natively"
echo "it2check"
echo "  Checks if the terminal is iTerm2."
echo "it2copy [filename]"
echo "  Copies to the pasteboard."
echo "it2dl filename"
echo "  Downloads the specified file, saving it in your Downloads folder."
echo "it2setcolor ..."
echo "  Changes individual color settings or loads a color preset."
echo "it2setkeylabel ..."
echo "  Changes Touch Bar function key labels."
echo "it2tip"
echo "  iTerm2 usage tips"
echo "it2ul"
echo "  Uploads a file."
echo "it2universion"
echo "  Sets the current unicode version."
echo "it2profile"
echo "  Change iTerm2 session profile on the fly."
