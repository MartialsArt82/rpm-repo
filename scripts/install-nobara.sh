#!/usr/bin/env bash
set -euo pipefail

fingerprint=${1:?Erwarteter Signatur-Fingerabdruck fehlt}
[[ "$fingerprint" =~ ^[A-F0-9]{40}$ ]]
[[ "$(uname -m)" == x86_64 ]] || { echo 'Die Paketquelle ist für x86_64 vorgesehen.' >&2; exit 1; }
site=https://martialsart82.github.io/rpm-repo
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export GNUPGHOME="$tmp"
key="$tmp/RPM-GPG-KEY-martialsart82"
content="$tmp/martialsart82.repo"
curl --fail --location --silent --show-error "$site/RPM-GPG-KEY-martialsart82" --output "$key"
actual=$(gpg --batch --show-keys --with-colons "$key" | awk -F: '$1=="pub"{want=1;next} want&&$1=="fpr"{print $10;want=0}')
[[ "$actual" == "$fingerprint" ]] || { echo 'Der veröffentlichte Schlüssel hat einen anderen Fingerabdruck.' >&2; exit 1; }
gpg --batch --import "$key"
curl --fail --location --silent --show-error "$site/rpm/x86_64/repodata/repomd.xml" --output "$tmp/repomd.xml"
curl --fail --location --silent --show-error "$site/rpm/x86_64/repodata/repomd.xml.asc" --output "$tmp/repomd.xml.asc"
gpg --batch --verify "$tmp/repomd.xml.asc" "$tmp/repomd.xml"
key_path=/etc/pki/rpm-gpg/RPM-GPG-KEY-martialsart82
repo_path=/etc/yum.repos.d/martialsart82.repo
cat > "$content" <<'REPO'
[martialsart82]
name=MartialsArt82 RPM-Pakete
baseurl=https://martialsart82.github.io/rpm-repo/rpm/$basearch/
enabled=1
gpgcheck=1
repo_gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-martialsart82
metadata_expire=30m
REPO
for pair in "$key:$key_path" "$content:$repo_path"; do
  source_file=${pair%%:*}
  dest=${pair#*:}
  if [[ -e "$dest" ]] && ! cmp -s "$source_file" "$dest"; then
    echo "Die vorhandene Datei $dest unterscheidet sich. Prüfe sie vor dem Einbinden." >&2
    exit 1
  fi
done
sudo install -m 0644 "$key" "$key_path"
sudo install -m 0644 "$content" "$repo_path"
sudo dnf -y --disablerepo='*' --enablerepo=martialsart82 makecache --refresh
