set -eu
export TZ=UTC LC_ALL=C
# Use identical archive metadata on the editor machine and on the release runner.
set -- FrontierCorp.exe FrontierCorp.pck FrontierEditor.cmd Benchmark.cmd runtime/linux_release.x86_64 runtime/FrontierLauncher.exe runtime/linux_release.x86_32 runtime/install58.sh runtime/Deploy58.ps1 sound/*.mp3
touch -t 202501010000 "$@"
chmod 644 "$@"
chmod 755 runtime/linux_release.x86_32 FrontierCorp.exe runtime/linux_release.x86_64 runtime/FrontierLauncher.exe
zip -1Xq "$ARCHIVE" "$@"
