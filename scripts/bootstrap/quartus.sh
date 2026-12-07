# Loaded by setup.sh.
quartus_release=25.1std.0.1129
quartus_download_page=https://www.altera.com/downloads/fpga-development-tools/quartus-prime-lite-edition-design-software-version-25-1-windows

quartus_ready() {
    local bin=$1 tool version sta_version
    [[ -n $bin ]] || return 1
    for tool in quartus_sh quartus_sta quartus_pgm quartus_stp jtagconfig; do
        [[ -f $bin/$tool.exe ]] || return 1
    done
    [[ -d $bin/../common/devinfo/cyclonev ]] || return 1
    version=$(timeout --foreground 30 "$bin/quartus_sh.exe" --version) || return 1
    sta_version=$(timeout --foreground 30 "$bin/quartus_sta.exe" --version) || return 1
    [[ $version == *'Version 25.1std.0 Build 1129'*'Lite Edition'* &&
        $sta_version == *'Version 25.1std.0 Build 1129'*'Lite Edition'* ]]
}

windows_quartus() {
    "$powershell" -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned \
        -File "$(wslpath -w "$module_dir/quartus-windows.ps1")" "$@"
}

find_windows_powershell() {
    local candidate profile
    for candidate in "$(type -P powershell.exe || true)" \
        /mnt/[a-z]/Windows/System32/WindowsPowerShell/v1.0/powershell.exe; do
        [[ -x $candidate ]] || continue
        profile=$(timeout --foreground 15 "$candidate" -NoProfile -NonInteractive -Command \
            '[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false); [Console]::WriteLine($env:USERPROFILE)') || continue
        windows_profile=$(wslpath -u "${profile%$'\r'}") || continue
        powershell=$candidate
        return 0
    done
    return 1
}

find_quartus() {
    local candidate
    local -a saved_dirs=()
    IFS=: read -r -a saved_dirs <<< "$saved_tool_path"
    if [[ -n $quartus_install_dir ]]; then
        if quartus_ready "$quartus_install_dir/quartus/bin64"; then
            quartus_bin=$quartus_install_dir/quartus/bin64
            return
        fi
        return 1
    fi
    for candidate in "${saved_dirs[@]}" "$(type -P quartus_sh.exe || true)" \
        "$windows_profile"/altera_lite/25.1std*/quartus/bin64 \
        /mnt/[a-z]/{altera_lite,intelFPGA_lite}/{25.1std,25.1}/quartus/bin64; do
        if [[ $candidate == */quartus_sh.exe ]]; then
            candidate=${candidate%/*}
        fi
        if quartus_ready "$candidate"; then
            quartus_bin=$candidate
            return
        fi
    done
    return 1
}

quartus_download_error() {
    die "Could not obtain verified Quartus installation files. Download QuartusLiteSetup-$quartus_release-windows.exe and cyclonev-$quartus_release.qdz from $quartus_download_page. Then rerun with --accept-quartus-eula --quartus-files '/mnt/c/path/to/downloads'."
}

install_quartus() {
    local installer=QuartusLiteSetup-$quartus_release-windows.exe
    local device=cyclonev-$quartus_release.qdz
    local installer_sha=09e2c614d37d1553ae8c1e58e280b950460855da
    local device_sha=a7225ec1bd36ccfd6826ea6273df5d21dd95633b
    local target files=$quartus_files
    if [[ -z $files && -f $windows_profile/Downloads/$installer && -f $windows_profile/Downloads/$device ]]; then
        files=$windows_profile/Downloads
    fi
    if [[ -n $files ]]; then
        verify_digest "$files/$installer" sha1sum "$installer_sha" || quartus_download_error
        verify_digest "$files/$device" sha1sum "$device_sha" || quartus_download_error
    else
        local base=https://download.altera.com/akdlm/software/acdsinst/25.1std/1129/ib_installers
        files=$state_dir/downloads/quartus
        mkdir -p -- "$files"
        download_verified "$base/$installer" "$files/$installer" sha1sum "$installer_sha" || quartus_download_error
        download_verified "$base/$device" "$files/$device" sha1sum "$device_sha" || quartus_download_error
    fi

    target=${quartus_install_dir:-$windows_profile/altera_lite/25.1std}
    [[ $(wslpath -w "$files") =~ ^[A-Za-z]:\\ && $(wslpath -w "$target") =~ ^[A-Za-z]:\\ ]] ||
        die 'Use a Windows drive for the Quartus installer files and destination.'
    if [[ -e $target || -L $target ]]; then
        [[ -z $quartus_install_dir ]] ||
            die 'The requested Quartus directory already exists and failed verification. Choose a new destination with --quartus-dir.'
        target=${target}-rv32im-$(date +%Y%m%d-%H%M%S)-$$
        note "    Using a new destination to preserve the existing installation ($target)"
    fi

    note "    Installing Quartus in $target"
    windows_quartus -Action Install -Installer "$(wslpath -w "$files/$installer")" \
        -Destination "$(wslpath -w "$target")"
    quartus_bin=$target/quartus/bin64
    quartus_ready "$quartus_bin" ||
        die 'Quartus installation verification failed. See the setup log for tool and Cyclone V checks.'
}

prepare_quartus() {
    if ! find_quartus; then
        ((check_only == 0)) ||
            die 'Quartus Lite 25.1std.0 Build 1129 with Cyclone V is required. Use --quartus-dir for a custom installation.'
        ((accept_eula)) ||
            die "Review the license at $quartus_download_page, then rerun with --accept-quartus-eula. Use --quartus-files if you already downloaded the installation files."
        install_quartus
    fi
    note "    Quartus Lite 25.1std.0 Build 1129: $quartus_bin"

    if ! windows_quartus -Action CheckDriver; then
        ((check_only == 0)) ||
            die 'USB-Blaster II driver verification failed in Windows. Run setup.sh to install the driver.'
        local inf=$quartus_bin/../drivers/usb-blaster-ii/usbblasterii.inf output
        [[ -f $inf ]] || die 'usbblasterii.inf is missing from the Quartus installation.'
        note '    Windows will request permission to install the USB-Blaster II driver.'
        output=$(windows_quartus -Action InstallDriver -DriverInf "$(wslpath -w "$inf")")
        if [[ -n $output ]]; then
            note "$output"
        fi
        windows_quartus -Action CheckDriver || die 'Windows could not verify the USB-Blaster II driver after installation.'
    fi
}
