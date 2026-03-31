[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [ValidateRange(1, 168)]
    [int]$HoursBack = 4,

    [Parameter(Mandatory = $false)]
    [string]$OutputRoot = "$env:USERPROFILE\Documents\NetworkDisconnectToolkit\logs",

    [Parameter(Mandatory = $false)]
    [string[]]$AdditionalEventLogs = @()
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Ensure-Directory {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) {
        New-Item -ItemType Directory -Path $Path -Force | Out-Null
    }
}

function Export-PlainEventLog {
    param(
        [string]$LogName,
        [datetime]$StartTime,
        [string]$OutputPath
    )

    try {
        Get-WinEvent -FilterHashtable @{ LogName = $LogName; StartTime = $StartTime } -ErrorAction Stop |
            Select-Object TimeCreated, Id, LevelDisplayName, ProviderName, Message |
            Format-Table -Wrap -AutoSize |
            Out-File -FilePath $OutputPath -Encoding UTF8
    }
    catch {
        "Unable to export log '{0}': {1}" -f $LogName, $_.Exception.Message |
            Out-File -FilePath $OutputPath -Encoding UTF8
    }
}

$dateFolder = Join-Path $OutputRoot (Get-Date -Format "yyyyMMdd")
Ensure-Directory -Path $dateFolder
$timestamp = Get-Date -Format "yyyyMMdd_HHmmss"
$startTime = (Get-Date).AddHours(-$HoursBack)

$sysInfoPath = Join-Path $dateFolder ("SystemInfo_{0}.txt" -f $timestamp)
$dnsCachePath = Join-Path $dateFolder ("DnsCache_{0}.txt" -f $timestamp)
$tcpConnPath = Join-Path $dateFolder ("TcpConnections_{0}.txt" -f $timestamp)
$netInfoPath = Join-Path $dateFolder ("NetworkInfo_{0}.txt" -f $timestamp)
$summaryPath = Join-Path $dateFolder ("CollectionSummary_{0}.txt" -f $timestamp)

"=== SYSTEM INFO ===" | Out-File -FilePath $sysInfoPath -Encoding UTF8
systeminfo | Out-File -FilePath $sysInfoPath -Encoding UTF8 -Append

"=== DNS CACHE ===" | Out-File -FilePath $dnsCachePath -Encoding UTF8
ipconfig /displaydns | Out-File -FilePath $dnsCachePath -Encoding UTF8 -Append

"=== TCP CONNECTIONS ===" | Out-File -FilePath $tcpConnPath -Encoding UTF8
netstat -ano | Out-File -FilePath $tcpConnPath -Encoding UTF8 -Append

"=== NETWORK CONFIGURATION ===" | Out-File -FilePath $netInfoPath -Encoding UTF8
Get-NetIPConfiguration | Format-List | Out-File -FilePath $netInfoPath -Encoding UTF8 -Append
Get-NetAdapter | Format-List | Out-File -FilePath $netInfoPath -Encoding UTF8 -Append

Export-PlainEventLog -LogName "System" -StartTime $startTime -OutputPath (Join-Path $dateFolder ("SystemLog_{0}.txt" -f $timestamp))
Export-PlainEventLog -LogName "Application" -StartTime $startTime -OutputPath (Join-Path $dateFolder ("ApplicationLog_{0}.txt" -f $timestamp))

foreach ($logName in $AdditionalEventLogs) {
    $safeName = ($logName -replace "[^A-Za-z0-9_-]", "_")
    $outPath = Join-Path $dateFolder ("{0}_{1}.txt" -f $safeName, $timestamp)
    Export-PlainEventLog -LogName $logName -StartTime $startTime -OutputPath $outPath
}

@(
    "Collection completed: $(Get-Date -Format s)"
    "HoursBack: $HoursBack"
    "Output folder: $dateFolder"
    "Included logs: System, Application$(if($AdditionalEventLogs.Count){', ' + ($AdditionalEventLogs -join ', ')}else{''})"
) | Out-File -FilePath $summaryPath -Encoding UTF8

Write-Host "Evidence collection complete."
Write-Host "Output folder: $dateFolder"
