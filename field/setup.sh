#!/bin/bash
# Fetches one of the two apps at the commit the trial was made on, and prepares it to run Proven from this repository.
#   field/setup.sh campfire|fizzy
# Both apps ask for Ruby 4.0.10 (.ruby-version). If that Ruby is not the one on PATH, give its bin directory:
#   FIELD_RUBY_BIN=/opt/rbenv/versions/4.0.10/bin field/setup.sh campfire
set -e
case "$1" in
  campfire) url=https://github.com/basecamp/once-campfire; sha=2581117b9a4e02200b33a02a711bdaecfa89e510 ;;
  fizzy)    url=https://github.com/basecamp/fizzy;         sha=5652a9902d96a00c8803e5f7221550ef3b6646cd ;;
  *) echo "usage: $0 campfire|fizzy" >&2; exit 2 ;;
esac
root="$(dirname "$(readlink -f "$0")")/$1"
export LANG=C.UTF-8
[ -n "$FIELD_RUBY_BIN" ] && export PATH="$FIELD_RUBY_BIN:$PATH"

# The app itself is not kept in this repository: it is fetched, at the pinned commit, and never changed.
[ -d "$root/app/.git" ] || git clone -q "$url" "$root/app"
git -C "$root/app" checkout -q "$sha"
cd "$root/app"
bundle install --quiet                                   # the app's own gems, by its own lock file
cp Gemfile.lock "$root/Gemfile.proven.lock"              # the same versions ...
BUNDLE_GEMFILE="$root/Gemfile.proven" bundle install --quiet   # ... plus Proven from this repository
RAILS_ENV=test bin/rails db:test:prepare
echo "ready: $root/app at $(git rev-parse --short HEAD), $(ruby -v | cut -d' ' -f1-2)"
