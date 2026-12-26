HISTFILE=~/.zsh_history
HISTSIZE=10000
SAVEHIST=10000
setopt share_history hist_ignore_dups

bindkey -e
bindkey '^[[3~' delete-char
autoload -Uz compinit && compinit


eval "$(starship init zsh)"
source /usr/share/zsh-autosuggestions/zsh-autosuggestions.zsh
source /usr/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh
export PATH="$PATH:/usr/sbin"

# gargantua-fetch-start
# show system info once in every new kitty window; type "sys" to see it again
sys() {
  local logo=()
  [[ $TERM == xterm-kitty ]] && (( COLUMNS >= 78 )) || logo=(--logo none)
  fastfetch -c "$HOME/.config/gargantua/fastfetch.jsonc" $logo
}
if [[ -o interactive && $TERM == xterm-kitty && $GARGANTUA_SEEN != "$KITTY_PID:$KITTY_WINDOW_ID" ]]; then
  export GARGANTUA_SEEN="$KITTY_PID:$KITTY_WINDOW_ID"
  # a new window can start small and grow a moment later, so wait for the real size
  # (at most 0.7 s, and only about 0.1 s when the window is already wide)
  sleep 0.1
  for _ in {1..12}; do (( COLUMNS >= 78 )) && break; sleep 0.05; done
  sys
fi
# gargantua-fetch-end

# gargantua-prompt-start
eval "$(starship init zsh)"
# gargantua-prompt-end

# Gargantua Environment Modes
alias test-web='gargantua-mode web'
alias test-android='gargantua-mode android'
alias test-linux='gargantua-mode linux'
alias battery-mode='gargantua-mode battery'
alias geek-mode='gargantua-mode geek'
alias mode-reset='gargantua-mode reset'

export PATH="$HOME/.local/bin:$PATH"

# Android SDK & Flutter paths
export ANDROID_HOME="$HOME/Android/Sdk"
export PATH="$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$HOME/development/flutter/bin:$PATH"

# Gargantua Telemetry & Guard

alias gstat='$HOME/.local/bin/gargantua-stat'
alias gclean='$HOME/.local/bin/gargantua-guard clean'

# dotnetup: begin
if [ -x '$HOME/.dotnetup/dotnetup' ]; then
    eval "$('$HOME/.dotnetup/dotnetup' env script --shell zsh --dotnet --dotnetup)"
fi
# dotnetup: end
source ~/.config/gargantua.sh
bindkey '^I' expand-or-complete
bindkey '^I' autosuggest-accept
