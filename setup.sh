#!/usr/bin/env bash
set -euo pipefail
repo=MartialsArt82/rpm-repo
source_path=$(cd "$(dirname "$0")" && pwd)

for command in gh git gpg curl jq; do command -v "$command" >/dev/null || { echo "$command fehlt." >&2; exit 1; }; done
if [[ "$(gh api user --jq .login)" != MartialsArt82 ]]; then
  echo 'Melde dich mit gh auth login als MartialsArt82 an.' >&2
  exit 1
fi

if ! gh repo view "$repo" --json name >/dev/null 2>&1; then
  gh repo create "$repo" --public --add-readme --description 'Signierte RPM-Paketquelle für Nobara und Fedora'
fi
[[ "$(gh repo view "$repo" --json visibility --jq .visibility)" == PUBLIC ]]
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT

key_home="${XDG_DATA_HOME:-$HOME/.local/share}/martialsart82-rpm-signing"
mkdir -p -m 700 "$key_home"
export GNUPGHOME="$key_home"
identity='MartialsArt82 RPM Signing <rpm-signing@users.noreply.github.com>'
fingerprint=$(gpg --batch --with-colons --list-secret-keys "$identity" 2>/dev/null |
  awk -F: '$1=="sec"{want=1;next} want&&$1=="fpr"{print $10;want=0}' || true)
variables=$(gh variable list --repo "$repo" --json name,value)
previous=$(jq -r '.[]|select(.name=="RPM_SIGNING_FINGERPRINT")|.value' <<< "$variables")
if [[ -n "$previous" ]]; then
  [[ "$fingerprint" == "$previous" ]] || { echo 'Der vorhandene Signaturschlüssel liegt auf einem anderen Rechner.' >&2; exit 1; }
else
  secrets=$(gh secret list --repo "$repo" --json name)
  [[ "$(jq -r 'any(.[];.name=="RPM_SIGNING_KEY")' <<< "$secrets")" == false ]] ||
    { echo 'Ein Signaturschlüssel existiert bereits. Kläre zuerst seinen Fingerabdruck.' >&2; exit 1; }
fi
if [[ -z "$fingerprint" ]]; then
  gpg --batch --pinentry-mode loopback --passphrase '' --quick-generate-key "$identity" rsa3072 sign 0
  fingerprint=$(gpg --batch --with-colons --list-secret-keys "$identity" |
    awk -F: '$1=="sec"{want=1;next} want&&$1=="fpr"{print $10;want=0}')
fi
[[ "$fingerprint" =~ ^[A-F0-9]{40}$ ]]
# Transfer the key only via the encrypted GitHub Actions secret API.
gh variable set RPM_SIGNING_FINGERPRINT --repo "$repo" --body "$fingerprint"
gpg --batch --pinentry-mode loopback --passphrase '' --export-secret-keys "$fingerprint" |
  base64 -w 0 | gh secret set RPM_SIGNING_KEY --repo "$repo"

if ! gh api "repos/$repo/pages" --silent; then
  gh api --method POST "repos/$repo/pages" -f build_type=workflow --jq .html_url
fi
[[ "$(gh api "repos/$repo/pages" --jq .build_type)" == workflow ]] ||
  { echo 'Wähle unter Settings → Pages → Source die Option GitHub Actions.' >&2; exit 1; }

git -c 'credential.helper=!gh auth git-credential' clone "https://github.com/$repo.git" "$scratch/repo"
cd "$scratch/repo"
[[ "$(git branch --show-current)" == main ]]
mkdir -p .github/workflows scripts
cp "$source_path/.github/workflows/publish.yml" .github/workflows/
cp "$source_path/scripts/"*.sh scripts/
cp "$source_path/sources.tsv" .
if [[ ! -e README.md ]] || [[ "$(cat README.md)" == '# rpm-repo' ]]; then
  cp "$source_path/README.md" README.md
fi
git add .github/workflows/publish.yml scripts sources.tsv README.md
if ! git diff --cached --quiet; then
  git -c user.name=MartialsArt82 -c user.email=MartialsArt82@users.noreply.github.com commit -m 'Publish signed RPMs for Nobara and Fedora'
  git -c 'credential.helper=!gh auth git-credential' push origin main
else
  gh workflow run publish.yml --repo "$repo"
fi
printf 'Signatur-Fingerabdruck %s\n' "$fingerprint"
site=https://martialsart82.github.io/rpm-repo
for attempt in $(seq 1 75); do
  if [[ "$(curl -fsS --max-time 5 "$site/key-fingerprint.txt" 2>/dev/null || true)" == "$fingerprint" ]]; then
    break
  fi
  if [[ "$attempt" == 75 ]]; then
    echo "Die Veröffentlichung ist noch nicht erreichbar. Status unter https://github.com/$repo/actions" >&2
    exit 1
  fi
  sleep 4
done
if [[ "${1:-}" == --install ]]; then
  bash "$source_path/scripts/install-nobara.sh" "$fingerprint"
fi
