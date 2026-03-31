[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string]$ApplicationHost = "hostedserver.domain.com",

    [Parameter(Mandatory = $false)]
    [int]$ApplicationPort = 443,

    [Parameter(Mandatory = $false)]
    [string[]]$PingTargets = @("8.8.8.8", "1.1.1.1"),

    [Parameter(Mandatory = $false)]
    [int]$IntervalSeconds = 5,

    [Parameter(Mandatory = $false)]
    [int]$PingsPerProbe = 4,

    [Parameter(Mandatory = $false)]
    [int]$DnsSlowThresholdMs = 100,

    [Parameter(Mandatory = $false)]
    [int]$TcpSlowThresholdMs = 500,

    [Parameter(Mandatory = $false)]
    [double]$JitterAlertMs = 30,

    [Parameter(Mandatory = $false)]
    [string]$OutputRoot = "$env:USERPROFILE\Documents\NetworkDisconnectToolkit\logs"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Ensure-Directory {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) {
        New-Item -ItemType Directory -Path $Path -Force | Out-Null
    }
}

function Test-TcpPort {
    param(
        [string]$Host,
        [int]$Port,
        [int]$TimeoutMs = 1000
    )

    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    $client = [System.Net.Sockets.TcpClient]::new()

    try {
        $async = $client.BeginConnect($Host, $Port, $null, $null)
        if (-not $async.AsyncWaitHandle.WaitOne($TimeoutMs)) {
            return @{
                Ok   = $false
                Ms   = $TimeoutMs
                Note = "timeout"
            }
        }

        $client.EndConnect($async)
        $watch.Stop()
        return @{
            Ok   = $true
            Ms   = $watch.ElapsedMilliseconds
            Note = "connected"
        }
    }
    catch {
        $watch.Stop()
        return @{
            Ok   = $false
            Ms   = $watch.ElapsedMilliseconds
            Note = $_.Exception.GetType().Name
        }
    }
    finally {
        $client.Close()
    }
}

function Measure-PingBurst {
    param(
        [string]$Target,
        [int]$Count = 4
    )

    $latencies = New-Object System.Collections.Generic.List[object]

    for ($i = 0; $i -lt $Count; $i++) {
        $result = Test-Connection -TargetName $Target -Count 1 -ErrorAction SilentlyContinue
        if ($result) {
            $latencies.Add($result.Latency)
        }
        else {
            $latencies.Add($null)
        }
        Start-Sleep -Milliseconds 150
    }

    $received = ($latencies | Where-Object { $_ -ne $null }).Count
    $loss = [math]::Round((1 - ($received / [double]$Count)) * 100, 2)
    $values = $latencies | Where-Object { $_ -ne $null }

    if ($values.Count -gt 0) {
        $avg = [math]::Round(($values | Measure-Object -Average).Average, 2)
        $min = [math]::Round(($values | Measure-Object -Minimum).Minimum, 2)
        $max = [math]::Round(($values | Measure-Object -Maximum).Maximum, 2)
        $jitter = [math]::Round($max - $min, 2)
    }
    else {
        $avg = $null
        $min = $null
        $max = $null
        $jitter = $null
    }

    [pscustomobject]@{
        Sent   = $Count
        Recv   = $received
        Loss   = $loss
        Avg    = $avg
        Min    = $min
        Max    = $max
        Jitter = $jitter
    }
}

function Write-ProbeLog {
    param(
        [string]$Path,
        [string]$Timestamp,
        [string]$Host,
        [string]$Metric,
        [object]$Value,
        [string]$Details
    )

    $line = "{0},{1},{2},{3},{4}" -f $Timestamp, $Host, $Metric, $Value, $Details
    Add-Content -Path $Path -Value $line -Encoding UTF8
}

$dateTag = Get-Date -Format "yyyy-MM-dd"
$baseDir = Join-Path $OutputRoot $dateTag
Ensure-Directory -Path $baseDir

$outFile = Join-Path $baseDir ("disconnect_probe_{0}.csv" -f $dateTag)
if (-not (Test-Path -LiteralPath $outFile)) {
    "utc_time,host,metric,value,details" | Out-File -FilePath $outFile -Encoding UTF8
}

Write-Host "Network disconnect probe running. Logging to $outFile"
Write-Host "Press Ctrl+C to stop."

while ($true) {
    $now = (Get-Date).ToUniversalTime().ToString("o")

    try {
        $dnsWatch = [System.Diagnostics.Stopwatch]::StartNew()
        [System.Net.Dns]::GetHostEntry($ApplicationHost) | Out-Null
        $dnsWatch.Stop()

        if ($dnsWatch.ElapsedMilliseconds -gt $DnsSlowThresholdMs) {
            Write-ProbeLog -Path $outFile -Timestamp $now -Host $ApplicationHost -Metric "dns_ms" -Value $dnsWatch.ElapsedMilliseconds -Details "slow"
        }
    }
    catch {
        Write-ProbeLog -Path $outFile -Timestamp $now -Host $ApplicationHost -Metric "dns_ms" -Value "NaN" -Details ("error:{0}" -f $_.Exception.GetType().Name)
    }

    $tcp = Test-TcpPort -Host $ApplicationHost -Port $ApplicationPort
    if ((-not $tcp.Ok) -or ($tcp.Ms -gt $TcpSlowThresholdMs)) {
        $tcpOk = if ($tcp.Ok) { 1 } else { 0 }
        Write-ProbeLog -Path $outFile -Timestamp $now -Host $ApplicationHost -Metric "tcp_ok" -Value $tcpOk -Details $tcp.Note
        Write-ProbeLog -Path $outFile -Timestamp $now -Host $ApplicationHost -Metric "tcp_ms" -Value $tcp.Ms -Details $tcp.Note
    }

    foreach ($target in $PingTargets) {
        $ping = Measure-PingBurst -Target $target -Count $PingsPerProbe
        if (($ping.Loss -gt 0) -or (($null -ne $ping.Jitter) -and ($ping.Jitter -gt $JitterAlertMs))) {
            Write-ProbeLog -Path $outFile -Timestamp $now -Host $target -Metric "icmp_loss_pct" -Value $ping.Loss -Details "-"
            $details = "min={0};max={1};jitter={2}" -f $ping.Min, $ping.Max, $ping.Jitter
            Write-ProbeLog -Path $outFile -Timestamp $now -Host $target -Metric "icmp_avg_ms" -Value $ping.Avg -Details $details
        }
    }

    $nic = Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway -ne $null } | Select-Object -First 1
    if ($nic) {
        Write-ProbeLog -Path $outFile -Timestamp $now -Host "local" -Metric "ip" -Value $nic.IPv4Address.IPAddress -Details ("if={0}" -f $nic.InterfaceAlias)
        Write-ProbeLog -Path $outFile -Timestamp $now -Host "local" -Metric "gateway" -Value $nic.IPv4DefaultGateway.NextHop -Details ("if={0}" -f $nic.InterfaceAlias)
    }

    Start-Sleep -Seconds $IntervalSeconds
}
