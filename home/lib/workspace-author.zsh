#!/bin/zsh
# Whose commits these are, in an account people share (`workspaceAuthors` in local/config.json).
# Every zsh there sources this (home.nix, envExtra), agents' shells included, after setting
#   workspace_authors           person -> "Name <email>", from the settings
#   workspace_person_variable   the variable that names the person (an SSH key sets it, sshd's
#                               environment= in configuration.nix)
#
# The person is the one whose name starts this pane's herdr workspace label ("noah · portal" is
# noah's: herdr-workspace makes them), or outside herdr the one the person variable names. Git's
# author and committer are then that person, and the variable names them. With no person (a
# workspace named for nobody), commits are the account's own git identity.
() {
  emulate -L zsh
  local var=${workspace_person_variable:-WORKSPACE_PERSON} herdr=${HERDR_BIN_PATH:-/opt/homebrew/bin/herdr}
  local person= json id
  if [[ -n ${HERDR_WORKSPACE_ID:-} ]]; then
    # A pane takes the environment of whoever started herdr's server, so here only the label counts.
    if [[ -x $herdr ]] && json=$($herdr workspace get "$HERDR_WORKSPACE_ID" 2>/dev/null) &&
      [[ $json =~ '"label"[[:space:]]*:[[:space:]]*"([A-Za-z0-9_-]+)[ "]' ]]; then
      person=${(L)match[1]}
    fi
  else
    person=${(L)${(P)var:-}}
  fi
  if [[ -n $person ]] && (( ${+workspace_authors[$person]} )); then
    id=$workspace_authors[$person]
    export GIT_AUTHOR_NAME=${id% <*} GIT_AUTHOR_EMAIL=${${id##*<}%>}
    export GIT_COMMITTER_NAME=$GIT_AUTHOR_NAME GIT_COMMITTER_EMAIL=$GIT_AUTHOR_EMAIL
    export $var=$person WORKSPACE_AUTHOR_SET=1
  elif [[ -n ${WORKSPACE_AUTHOR_SET:-} ]]; then
    # Set by this file in a parent shell, for another person: not this one's.
    unset GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL WORKSPACE_AUTHOR_SET
    [[ -n ${HERDR_WORKSPACE_ID:-} ]] && unset $var
  fi
  return 0
}
