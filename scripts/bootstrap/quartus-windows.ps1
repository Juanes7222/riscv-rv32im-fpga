param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('Install', 'CheckDriver', 'InstallDriver')]
    [string] $Action,
    [string] $Installer,
    [string] $Destination,
    [string] $DriverInf
)

$ErrorActionPreference = 'Stop'

switch ($Action) {
    'Install' {
        $arguments = '--mode unattended --accept_eula 1 --installdir "{0}"' -f $Destination
        $process = Start-Process -FilePath $Installer -ArgumentList $arguments `
            -WorkingDirectory (Split-Path -Parent $Installer) -Wait -PassThru
        if ($process.ExitCode -ne 0) {
            throw "Quartus installer exit code: $($process.ExitCode)"
        }
    }
    'CheckDriver' {
        $drivers = & "$env:SystemRoot\System32\pnputil.exe" /enum-drivers
        if ($LASTEXITCODE -ne 0 -or ($drivers -join "`n") -notmatch '\busbblasterii\.inf\b') {
            exit 1
        }
    }
    'InstallDriver' {
        $arguments = '/add-driver "{0}" /install' -f $DriverInf
        $process = Start-Process -FilePath "$env:SystemRoot\System32\pnputil.exe" `
            -ArgumentList $arguments -Verb RunAs -Wait -PassThru
        if ($process.ExitCode -eq 3010) {
            Write-Output 'Windows requires a restart to load the USB-Blaster II driver.'
        } elseif ($process.ExitCode -ne 0) {
            throw "USB-Blaster II driver installer exit code: $($process.ExitCode)"
        }
    }
}
