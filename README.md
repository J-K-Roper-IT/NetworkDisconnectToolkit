# NetworkDisconnectToolkit

PowerShell toolkit for investigating intermittent application disconnects in Windows environments.

This project was built around a real support problem: a line-of-business application was disconnecting sporadically over a cloud/private-network path, and the goal was to catch symptoms close to the event instead of relying on vague user reports after the fact.

The toolkit includes two main scripts:

- `Start-NetworkDisconnectProbe.ps1`
  Runs a lightweight continuous probe loop and logs DNS, TCP, ICMP, and local gateway context with timestamps.
- `Collect-NetworkDisconnectEvidence.ps1`
  Gathers system, network, DNS, TCP, and event-log evidence into a dated folder for escalation and root-cause analysis.

## What It Measures

- DNS resolution timing for an application endpoint
- TCP connectivity to a target host and port
- ICMP packet loss and jitter to multiple targets
- Active local IP and default gateway context
- Windows system, application, and optional application-specific event logs

## Typical Use Case

Use this toolkit when:

- users report intermittent disconnects or latency spikes
- the issue may involve local networking, internet reachability, or a hosted application path
- you need timestamped evidence to compare user complaints against actual connectivity behavior
- you want a repeatable evidence bundle before escalating to networking, infrastructure, or application teams

## Files

- `Start-NetworkDisconnectProbe.ps1`
- `Collect-NetworkDisconnectEvidence.ps1`
- `Install-NetworkDisconnectProbeScheduledTask.ps1`

## Example Probe Run

```powershell
.\Start-NetworkDisconnectProbe.ps1 `
  -ApplicationHost "hostedserver.domain.com" `
  -ApplicationPort 443 `
  -PingTargets "8.8.8.8","1.1.1.1" `
  -OutputRoot "$env:USERPROFILE\Documents\NetworkDisconnectToolkit\logs"
```

## Example Evidence Collection

```powershell
.\Collect-NetworkDisconnectEvidence.ps1 `
  -HoursBack 4 `
  -OutputRoot "$env:USERPROFILE\Documents\NetworkDisconnectToolkit\logs" `
  -AdditionalEventLogs "Microsoft-Windows-DNS-Client/Operational"
```

## Scheduled Task Example

```powershell
.\Install-NetworkDisconnectProbeScheduledTask.ps1 `
  -ScriptPath ".\Start-NetworkDisconnectProbe.ps1" `
  -TaskName "NetworkDisconnectProbe"
```

## Notes

- The public version uses generic names and paths only.
- Packet capture is not included directly in this repo, but the toolkit pairs well with Wireshark when deeper trace data is needed.
- Output is plain text and CSV so it can be reviewed quickly or attached to tickets and escalations.
