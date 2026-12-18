// Apps whose icon is their maker's mark (a logo, a mascot, a letter of theirs). One list for two places: the icon packs
// refuse to draw these names (branding/icons.mjs imports it from here), and the shell's icon plates (R8-20,
// appgrid/plates.js) never put a plate behind them. Plain JavaScript with nothing of GNOME in it, so that node reads it
// when the packs are drawn and the tests run (build_files/shared/test-r89-look.mjs).

export const LOGOS = /^(firefox|org\.mozilla\..*|thunderbird|waydroid|io\.podman_desktop\..*|steam|com\.valvesoftware\..*|codium|vscodium|com\.vscodium\..*|code|com\.visualstudio\..*|google-chrome|com\.google\..*|chromium.*|org\.chromium\..*|brave.*|com\.brave\..*|com\.microsoft\..*|discord|com\.discordapp\..*|spotify.*|com\.spotify\..*|telegram.*|org\.telegram\..*|signal.*|org\.signal\..*|slack|com\.slack\..*|zoom|us\.zoom\..*|obsidian|md\.obsidian\..*|org\.flathub\..*|bottles|com\.usebottles\..*|io\.github\.flattool\.Ignition|libreoffice.*|org\.libreoffice\..*|vlc|org\.videolan\..*|obs|com\.obsproject\..*|blender|org\.blender\..*|gimp|org\.gimp\..*|inkscape|org\.inkscape\..*|krita|org\.kde\.krita|kdenlive|org\.kde\.kdenlive|kate|org\.kde\.kate|audacity|org\.audacityteam\..*|net\.lutris\..*|com\.heroicgameslauncher\..*|kitty|alacritty|org\.wezfurlong\..*|com\.mitchellh\..*|org\.qbittorrent\..*|org\.mozilla|com\.jetbrains\..*|jetbrains-.*|net\.opentabletdriver\..*|solaar|org\.fedoraproject\..*|fedora.*|goa-account-.+|org\.wireshark\..*|wireshark|qemu|com\.anydesk\..*|anydesk|com\.bitwarden\..*|bitwarden|com\.dropbox\..*|dropbox|com\.mojang\..*|minecraft|com\.nextcloud\..*|nextcloud|com\.opera\..*|opera|com\.vivaldi\..*|vivaldi.*|com\.rustdesk\..*|rustdesk|org\.darktable\..*|darktable|org\.filezillaproject\..*|filezilla|fr\.handbrake\..*|org\.keepassxc\..*|keepassxc|org\.onlyoffice\..*|onlyoffice.*|org\.prismlauncher\..*|org\.shotcut\..*|shotcut)$/i;

// Whether an app's icon is its maker's mark: by its id (without .desktop) or any of its icon's names
export function isLogo(id, names = []) {
    const plain = (id ?? '').replace(/\.desktop$/, '');
    return (plain !== '' && LOGOS.test(plain)) || names.some(name => LOGOS.test(name));
}
