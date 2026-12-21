$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot
$address = Read-Host 'VPS IPv4 or hostname (SSH as root)'
if ($address -notmatch '^[A-Za-z0-9][A-Za-z0-9.-]*$') { throw 'Invalid hostname' }
$target = "root@$address"
$dest = '/root/frontier-' + [guid]::NewGuid().ToString('N')
Write-Host 'This will restart Frontier on the VPS. Do not close this window.'
$files = @('FrontierServer.pck','FrontierServer.x86_64','FrontierServer.x86_32','balance.frontier.json','server.defaults.cfg','install58.sh','SHA256SUMS')
if (Test-Path updates) { $files += 'updates' }
& ssh $target "mkdir -m 700 $dest"
if ($LASTEXITCODE) { throw 'SSH connection failed' }
& scp -r @files "${target}:$dest/"
if ($LASTEXITCODE) { throw "Upload failed. Check $dest" }
& ssh $target "cd $dest && bash install58.sh"
if ($LASTEXITCODE) { throw "Check the server log. Files kept in $dest" }
& ssh $target "rm -rf -- $dest"
Write-Host 'Server installed. Keep the updates directory available via HTTPS.'
