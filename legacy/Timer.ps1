# ============================================================
#  Timer 9.0 by CanOnder
#  Since 9.0 Timer is a program (Timer.exe), not a PowerShell script.
#  This small file is what Timer.bat users get with the update to 9.0:
#  it downloads Timer.exe into the same folder once (settings, profiles
#  and the log are kept), checks it, then starts it.
# ============================================================
Add-Type -AssemblyName System.Windows.Forms
$root = $(if ($env:TIMER_ROOT) { $env:TIMER_ROOT } else { $PSScriptRoot })
$exe = Join-Path $root 'Timer.exe'
$page = 'https://github.com/COnderTR/Timer/releases/latest'

if (-not (Test-Path -LiteralPath $exe)) {
    $tmp = $exe + '.new'
    try {
        try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor 3072 } catch { }
        $wc = New-Object Net.WebClient
        $wc.Headers.Add('User-Agent', 'Timer-by-CNDER')
        $rel = $wc.DownloadString('https://api.github.com/repos/COnderTR/Timer/releases/latest') | ConvertFrom-Json
        $asset = @($rel.assets | Where-Object { $_.name -eq 'Timer.exe' })[0]
        if (-not $asset -or [string]$asset.digest -notmatch '^sha256:([0-9a-fA-F]{64})$') { throw 'The release has no Timer.exe.' }
        $want = $Matches[1].ToLower()
        $wc.Headers.Add('User-Agent', 'Timer-by-CNDER')
        $wc.DownloadFile([string]$asset.browser_download_url, $tmp)
        # A broken or half-downloaded file is never used
        $sha = [Security.Cryptography.SHA256]::Create()
        $fs = [IO.File]::OpenRead($tmp)
        try { $got = [BitConverter]::ToString($sha.ComputeHash($fs)).Replace('-', '').ToLower() } finally { $fs.Close(); $sha.Dispose() }
        if ($got -ne $want) { throw 'The downloaded file is damaged.' }
        Move-Item -LiteralPath $tmp -Destination $exe -Force
    } catch {
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
        [void][System.Windows.Forms.MessageBox]::Show(
            "Timer 9.0 is a program (Timer.exe) now, not a PowerShell script.`n`n" +
            "Timer.exe could not be downloaded:`n$($_.Exception.Message)`n`n" +
            "The download page opens now. Put Timer.exe into this folder:`n$root", 'Timer')
        Start-Process $page
        exit
    }
}

if ($args.Count -gt 0) { Start-Process -FilePath $exe -WorkingDirectory $root -ArgumentList $args }
else { Start-Process -FilePath $exe -WorkingDirectory $root }
