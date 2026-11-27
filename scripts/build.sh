#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
output=$(realpath -m "${1:?Ausgabeverzeichnis fehlt}")
export GNUPGHOME
GNUPGHOME=$(mktemp -d)
trap 'gpgconf --kill all 2>/dev/null || true; rm -rf -- "$GNUPGHOME"' EXIT
fingerprint=${RPM_SIGNING_FINGERPRINT:?Signatur-Fingerabdruck fehlt}
[[ "$fingerprint" =~ ^[A-F0-9]{40}$ ]]
[[ ! -e "$output" ]]
mkdir -p "$output/rpm/x86_64/Packages"
packages="$output/rpm/x86_64/Packages"

inventory="$GNUPGHOME/inventory"
while IFS=$'\t' read -r repo pattern name architecture; do
  [[ -z "$repo" || "$repo" == '#'* ]] && continue
  [[ "$repo" =~ ^MartialsArt82/[A-Za-z0-9._-]+$ && "$name" =~ ^[a-z0-9-]+$ ]]
  [[ "$architecture" == x86_64 || "$architecture" == noarch ]]
  [[ $(gh api "repos/$repo" --jq '.visibility') == public ]]
  release=$(gh api "repos/$repo/releases/latest")
  matches=0
  while IFS=$'\t' read -r asset digest url; do
    [[ "$asset" == $pattern ]] || continue
    [[ "$asset" =~ ^[A-Za-z0-9][A-Za-z0-9._+-]*\.rpm$ ]]
    [[ "$digest" =~ ^sha256:[a-f0-9]{64}$ && "$url" == "https://github.com/$repo/releases/download/"* ]]
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$repo" "$name" "$architecture" "$asset" "${digest#sha256:}" "$url" >> "$inventory"
    ((matches+=1))
  done < <(jq -r '.assets[] | select(.state=="uploaded") | [.name,.digest,.browser_download_url] | @tsv' <<< "$release")
  [[ "$matches" == 1 ]] || { echo "Erwartete genau ein RPM für $repo, gefunden $matches." >&2; exit 1; }
done < sources.tsv
test -s "$inventory"
[[ $(cut -f4 "$inventory" | sort | uniq -d | wc -l) == 0 ]]
site=https://martialsart82.github.io/rpm-repo
build_id=$({ cat "$inventory"; cat scripts/build.sh; echo "$fingerprint"; } | sha256sum | cut -d' ' -f1)
if [[ "${GITHUB_EVENT_NAME:-}" == schedule ]] && [[ "$(curl --fail --silent --max-time 15 "$site/build-id.txt" || true)" == "$build_id" ]]; then
  printf 'changed=false\n' >> "${GITHUB_OUTPUT:?}"
  echo 'Die Paketquelle enthält bereits diese Releases.'
  exit 0
fi

printf '%s' "${RPM_SIGNING_KEY:?Signaturschlüssel fehlt}" | base64 --decode | gpg --batch --import
test "$(gpg --batch --with-colons --list-secret-keys | awk -F: '$1=="sec"{want=1; next} want && $1=="fpr"{print $10;want=0}')" = "$fingerprint"
gpg --batch --armor --export "$fingerprint" > "$output/RPM-GPG-KEY-martialsart82"
rpmdb="$GNUPGHOME/rpmdb"
mkdir "$rpmdb"
rpmkeys --dbpath "$rpmdb" --import "$output/RPM-GPG-KEY-martialsart82"

while IFS=$'\t' read -r repo name architecture asset digest url; do
  file="$packages/$asset"
  curl --fail --location --silent --show-error --retry 3 --max-time 300 "$url" --output "$file"
  echo "$digest  $file" | sha256sum --check
  test "$(rpm -qp --qf '%{NAME} %{ARCH}' "$file")" = "$name $architecture"
  rpmsign --dbpath "$rpmdb" --define "_gpg_name $fingerprint" --define "_gpg_path $GNUPGHOME" --define "_openpgp_sign gpg" --addsign "$file"
  verification=$(LC_ALL=C rpmkeys --dbpath "$rpmdb" --checksig --verbose "$file")
  printf '%s\n' "$verification"
  grep -Eq "Signature, key ID [[:xdigit:]]+: OK" <<< "$verification"
done < "$inventory"

repository="$output/rpm/x86_64"
createrepo_c "$repository"
gpg --batch --local-user "$fingerprint" --armor --detach-sign "$repository/repodata/repomd.xml"
gpg --batch --verify "$repository/repodata/repomd.xml.asc" "$repository/repodata/repomd.xml"
printf '%s\n' "$fingerprint" > "$output/key-fingerprint.txt"
printf '%s\n' "$build_id" > "$output/build-id.txt"
cut -f1-5 "$inventory" > "$output/releases.tsv"
cat > "$output/martialsart82.repo" <<'REPO'
[martialsart82]
name=MartialsArt82 RPM-Pakete
baseurl=https://martialsart82.github.io/rpm-repo/rpm/$basearch/
enabled=1
gpgcheck=1
repo_gpgcheck=1
gpgkey=https://martialsart82.github.io/rpm-repo/RPM-GPG-KEY-martialsart82
metadata_expire=30m
REPO
if [[ -n "${GITHUB_OUTPUT:-}" ]]; then printf 'changed=true\n' >> "$GITHUB_OUTPUT"; fi
