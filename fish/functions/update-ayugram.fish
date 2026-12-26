function update-ayugram --description 'Update the AyuGram Desktop Flatpak'
    set -l installed_version (flatpak list --user --app --columns=application,branch,version \
        | awk '$1 == "com.ayugram.desktop" && $2 == "master" {print $3; exit}')
    if test -z "$installed_version"
        echo 'Could not find the AyuGram Flatpak in your user installation.' >&2
        return 1
    end

    set -l release_asset (curl -fsSL --connect-timeout 10 --max-time 30 \
        https://api.github.com/repos/0FL01/AyuGramDesktop-flatpak/releases/latest \
        | jq -er 'first(.assets[]
            | (.name | capture("^ayugram-desktop-(?<version>[0-9]+([.][0-9]+)+)[.]flatpak$").version) as $version
            | select(.digest | strings | test("^sha256:[a-f0-9]{64}$"))
            | [$version, .browser_download_url, (.digest | ltrimstr("sha256:"))]
            | @tsv)')
    if test -z "$release_asset"
        echo 'Could not find the latest AyuGram Flatpak and its checksum.' >&2
        return 1
    end

    set -l release_fields (string split \t -- "$release_asset")
    set -l release_version $release_fields[1]
    if test (vercmp "$installed_version" "$release_version") -ge 0
        printf 'AyuGram %s is up to date.\n' "$installed_version"
        return 0
    end

    set -l bundle (mktemp --suffix=.flatpak); or return 1
    printf 'Downloading AyuGram %s.\n' "$release_version"
    curl -fL --progress-bar --connect-timeout 15 --max-time 300 --output "$bundle" "$release_fields[2]"
    and printf '%s  %s\n' "$release_fields[3]" "$bundle" | sha256sum --check --quiet
    and flatpak install --user --noninteractive --no-related --bundle --or-update "$bundle"
    set -l update_status $status
    command rm -- "$bundle"

    if test $update_status -ne 0
        return $update_status
    end
    printf 'Updated AyuGram to %s. If AyuGram is open, quit and reopen it.\n' "$release_version"
end
