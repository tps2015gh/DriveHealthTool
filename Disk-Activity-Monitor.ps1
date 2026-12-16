<#
.SYNOPSIS
    Small real-time disk activity dashboard.

.DESCRIPTION
    Samples PhysicalDisk performance counters once per second (read/write
    throughput, busy %, queue, transfers, CPU) and serves a live web page at
    http://localhost:<port>/. Useful for watching I/O while chkdsk or another
    repair is running. The monitor is read-only and does not touch the drive.

.PARAMETER DriveLetter
    Drive to monitor. Default: D

.PARAMETER Port
    Local HTTP port. Default: 8765 (tries the next ports if busy).

.PARAMETER HistorySize
    Number of seconds kept in the chart. Default: 60

.EXAMPLE
    .\Disk-Activity-Monitor.ps1 -DriveLetter D

.EXAMPLE
    .\Disk-Activity-Monitor.ps1 -DriveLetter D -Port 8765
#>
[CmdletBinding()]
param(
    [string]$DriveLetter = 'D',
    [int]$Port = 8765,
    [int]$HistorySize = 60
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$DriveLetter = ($DriveLetter -replace '[^A-Za-z]', '').ToUpperInvariant()
if ($DriveLetter.Length -ne 1) { throw 'DriveLetter must be a single letter, e.g. -DriveLetter D.' }

# ---------------------------------------------------------------------------
# 1. Drive discovery and switchable sampler
# ---------------------------------------------------------------------------
# WMI performance classes are used instead of Get-Counter/PDH because PDH can
# fail in non-interactive/background sessions (error c0000bb8).
$dataPath = Join-Path $env:TEMP "disk-activity-monitor-${Port}.json"
$script:samplerJob = $null

function Resolve-DiskInstance {
    param([string]$Letter)
    $inst = Get-CimInstance -ClassName Win32_PerfFormattedData_PerfDisk_PhysicalDisk -ErrorAction Stop |
            Where-Object { @([regex]::Matches($_.Name, '([A-Z]):') | ForEach-Object { $_.Groups[1].Value }) -contains $Letter } |
            Select-Object -First 1
    if ($inst) {
        return [pscustomobject]@{ Found=$true; Instance=$inst.Name; Scope="Win32_PerfFormattedData_PerfDisk_PhysicalDisk / $($inst.Name)" }
    }
    return [pscustomobject]@{ Found=$false; Instance='_Total'; Scope='Win32_PerfFormattedData_PerfDisk_PhysicalDisk / _Total' }
}

function Stop-Sampler {
    if ($null -eq $script:samplerJob) { return }
    try { $script:samplerJob.PS.Stop() } catch {}
    try { $null = $script:samplerJob.PS.EndInvoke($script:samplerJob.Async) } catch {}
    $script:samplerJob.PS.Dispose()
    $script:samplerJob = $null
}

function Start-Sampler {
    param([string]$Letter, [string]$Instance, [string]$Scope)
    Stop-Sampler
    Remove-Item -LiteralPath $dataPath -Force -ErrorAction SilentlyContinue
    $ps = [powershell]::Create()
    $null = $ps.AddScript($sampler).AddArgument($dataPath).AddArgument($Instance).AddArgument($Letter).AddArgument($HistorySize).AddArgument($Scope)
    $script:samplerJob = @{ PS=$ps; Async=$ps.BeginInvoke(); Drive=$Letter; Scope=$Scope; Instance=$Instance }
}

function Get-DriveList {
    $drives = @()
    $all = @(Get-CimInstance -ClassName Win32_PerfFormattedData_PerfDisk_PhysicalDisk -ErrorAction Stop)
    foreach ($d in $all) {
        # An instance can be named like "0 C: D:" when one disk has several partitions.
        foreach ($m in [regex]::Matches($d.Name, '([A-Z]):')) {
            $letter = $m.Groups[1].Value
            $existing = @($drives | ForEach-Object { $_.letter })
            if ($letter -notin $existing) {
                $drives += [pscustomobject]@{ letter=$letter; drive="${letter}:" }
            }
        }
    }
    return @($drives | Sort-Object letter)
}

# ---------------------------------------------------------------------------
# 2. Sampler runs in a separate runspace so the web server stays responsive
# ---------------------------------------------------------------------------
$sampler = @'
param($DataPath, $InstanceName, $Drive, $Keep, $ScopeText)
$history = @()
$startedAt = Get-Date
$startedText = $startedAt.ToString('HH:mm:ss')
$sumRead = 0.0; $sumWrite = 0.0; $sumTotal = 0.0; $sumBusy = 0.0; $sampleCount = 0
function Write-Snapshot {
    param([string]$Path, [string]$Text)
    $tmp = "$Path.tmp"
    for ($attempt = 0; $attempt -lt 6; $attempt++) {
        try {
            [System.IO.File]::WriteAllText($tmp, $Text)
            [System.IO.File]::Move($tmp, $Path, $true)
            return
        } catch [System.IO.IOException] {
            Start-Sleep -Milliseconds 80
        }
    }
}
while ($true) {
    try {
        $disk = Get-CimInstance -ClassName Win32_PerfFormattedData_PerfDisk_PhysicalDisk -ErrorAction Stop |
                Where-Object { $_.Name -eq $InstanceName } | Select-Object -First 1
        $cpuSample = Get-CimInstance -ClassName Win32_PerfFormattedData_PerfOS_Processor -ErrorAction Stop |
                Where-Object { $_.Name -eq '_Total' } | Select-Object -First 1
        $readMB  = [math]::Round([double]$disk.DiskReadBytesPersec  / 1MB, 2)
        $writeMB = [math]::Round([double]$disk.DiskWriteBytesPersec / 1MB, 2)
        $totalMB = [math]::Round([double]$disk.DiskBytesPersec      / 1MB, 2)
        $busy    = [math]::Round([math]::Min([double]$disk.PercentDiskTime, 100), 1)
        $queue   = [math]::Round([double]$disk.CurrentDiskQueueLength, 2)
        $xfer    = [math]::Round([double]$disk.DiskTransfersPersec, 1)
        $cpu     = [math]::Round([math]::Min([double]$cpuSample.PercentProcessorTime, 100), 1)
        $stamp   = Get-Date -Format 'HH:mm:ss'

        # Cumulative stats for "started since" and per-minute averages.
        $sumRead += $readMB; $sumWrite += $writeMB; $sumTotal += $totalMB; $sumBusy += $busy
        $sampleCount++
        $elapsed = [math]::Round(((Get-Date) - $startedAt).TotalSeconds)
        $hh = [int][math]::Floor($elapsed / 3600)
        $mm = [int][math]::Floor(($elapsed % 3600) / 60)
        $ss = [int]($elapsed % 60)
        $uptime = '{0:D2}:{1:D2}:{2:D2}' -f $hh, $mm, $ss
        # Use real elapsed time (each loop is ~950 ms + CIM query), not a fixed 1 s.
        if ($elapsed -gt 0) {
            $avgReadMin  = [math]::Round(($sumRead  / $elapsed) * 60, 1)
            $avgWriteMin = [math]::Round(($sumWrite / $elapsed) * 60, 1)
            $avgTotalMin = [math]::Round(($sumTotal / $elapsed) * 60, 1)
        } else {
            $avgReadMin = 0.0; $avgWriteMin = 0.0; $avgTotalMin = 0.0
        }
        $avgBusy     = [math]::Round($sumBusy / $sampleCount, 1)

        $history += [pscustomobject]@{ t = $stamp; r = $readMB; w = $writeMB }
        if ($history.Count -gt $Keep) { $history = @($history | Select-Object -Last $Keep) }

        $payload = [ordered]@{
            drive       = "${Drive}:"
            scope       = $ScopeText
            time        = $stamp
            readMB      = $readMB
            writeMB     = $writeMB
            totalMB     = $totalMB
            busy        = $busy
            queue       = $queue
            transfers   = $xfer
            cpu         = $cpu
            active      = ($totalMB -gt 0.5)
            started     = $startedText
            uptime      = $uptime
            samples     = $sampleCount
            avgReadMin  = $avgReadMin
            avgWriteMin = $avgWriteMin
            avgTotalMin = $avgTotalMin
            avgBusy     = $avgBusy
            history     = $history
        }
        Write-Snapshot -Path $DataPath -Text ($payload | ConvertTo-Json -Depth 6 -Compress)
    } catch {
        Write-Snapshot -Path $DataPath -Text ('{"error":"' + ($_.Exception.Message -replace '"', "'") + '"}')
    }
    Start-Sleep -Milliseconds 950
}
'@

$target = Resolve-DiskInstance -Letter $DriveLetter
Start-Sampler -Letter $DriveLetter -Instance $target.Instance -Scope $target.Scope

# ---------------------------------------------------------------------------
# 3. Tiny local web server
# ---------------------------------------------------------------------------
$listener = $null
for ($p = $Port; $p -lt $Port + 12; $p++) {
    $candidate = [System.Net.HttpListener]::new()
    $candidate.Prefixes.Add("http://localhost:${p}/")
    try {
        $candidate.Start()
        $listener = $candidate
        $Port = $p
        break
    } catch {
        $candidate.Close()
    }
}
if (-not $listener) { Stop-Sampler; throw "Could not bind a local HTTP port starting at $Port." }

$html = @'
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Disk Activity - {{DRIVE}}:</title>
<style>
  :root { color-scheme: dark; }
  * { box-sizing:border-box; }
  body { margin:0; padding:22px; background:#0f172a; color:#e2e8f0;
         font:14px/1.5 "Segoe UI", Tahoma, Arial, sans-serif; }
  .wrap { max-width:1000px; margin:0 auto; }
  h1 { margin:0; font-size:22px; }
  .sub { color:#94a3b8; margin-bottom:16px; font-size:13px; }
  .meta { color:#94a3b8; font-size:12px; margin:-8px 0 12px; }
  .meta strong { color:#e2e8f0; }
  .bar { height:8px; border-radius:6px; background:#1e293b; overflow:hidden; margin-top:8px; }
  .fill { height:100%; width:0%; background:linear-gradient(90deg,#22d3ee,#3b82f6); transition:width .4s; }
  .grid { display:grid; grid-template-columns:repeat(auto-fit,minmax(150px,1fr)); gap:12px; margin:16px 0; }
  .tile { background:#1e293b; border:1px solid #334155; border-radius:10px; padding:14px 16px; }
  .label { color:#94a3b8; font-size:12px; text-transform:uppercase; letter-spacing:.06em; }
  .value { font-size:26px; font-weight:700; margin-top:4px; font-variant-numeric:tabular-nums; }
  .unit { font-size:13px; color:#94a3b8; font-weight:400; }
  .read { color:#22d3ee; } .write { color:#f59e0b; } .busy { color:#a3e635; }
  canvas { width:100%; height:220px; background:#1e293b; border:1px solid #334155; border-radius:10px; }
  .legend { display:flex; gap:18px; margin:10px 0 4px; font-size:13px; }
  .dot { display:inline-block; width:10px; height:10px; border-radius:50%; margin-right:6px; }
  #status { font-weight:700; }
  .idle { color:#64748b; } .active { color:#22d3ee; }
  .desc { color:#94a3b8; font-size:11px; margin-top:6px; line-height:1.4; }
  #langBtn { float:right; font:600 12px "Segoe UI",sans-serif; color:#e2e8f0;
             background:#334155; border:1px solid #475569; border-radius:6px;
             padding:4px 10px; cursor:pointer; }
  #langBtn:hover { background:#475569; }
  #driveSel { float:right; margin-right:8px; font:600 13px "Segoe UI",sans-serif;
              min-width:110px; color:#e2e8f0; background:#334155;
              border:1px solid #64748b; border-radius:6px;
              padding:4px 8px; cursor:pointer; }
  footer { color:#64748b; font-size:12px; margin-top:14px; }
  code { background:#0b1220; padding:2px 5px; border-radius:4px; }
</style>
</head>
<body>
<div class="wrap">
  <h1><span data-i18n="title">Disk Activity</span> &mdash; <span data-i18n="driveWord">Drive</span> <span id="curDrive">{{DRIVE}}</span>:
    <select id="driveSel" onchange="switchDrive()" title="Select drive / เลือกไดรฟ์"></select>
    <button id="langBtn" type="button" onclick="toggleLang()" title="Switch language / เปลี่ยนภาษา">TH</button></h1>
  <div class="sub"><span data-i18n="subtitle">Live performance counters, updated every second</span> &middot; <span id="status" class="idle" data-i18n="waiting">waiting for data...</span></div>
  <div class="meta">
    <span data-i18n="since">Started</span> <strong id="started">--:--:--</strong>
    (<span data-i18n="running">running</span> <span id="uptime">00:00:00</span>)
    &middot; <span data-i18n="avgMin">Average / minute</span>:
    R <span id="avgRead">0.0</span> MB/min &middot; W <span id="avgWrite">0.0</span> MB/min
    &middot; <span data-i18n="avgBusy">avg busy</span> <span id="avgBusyVal">0.0</span> %
  </div>
  <div class="bar"><div class="fill" id="busybar"></div></div>

  <div class="grid">
    <div class="tile"><div class="label" data-i18n="read">Read</div><div class="value read"><span id="read">0.0</span> <span class="unit">MB/s</span></div><div class="desc" data-i18n="readDesc">Bytes read from the disk each second. High during a check.</div></div>
    <div class="tile"><div class="label" data-i18n="write">Write</div><div class="value write"><span id="write">0.0</span> <span class="unit">MB/s</span></div><div class="desc" data-i18n="writeDesc">Bytes written to the disk each second. Repairs write log/repair data.</div></div>
    <div class="tile"><div class="label" data-i18n="busy">Disk busy</div><div class="value busy"><span id="busy">0.0</span><span class="unit"> %</span></div><div class="desc" data-i18n="busyDesc">How much of the last second the disk was working. 100% = fully busy.</div></div>
    <div class="tile"><div class="label" data-i18n="queue">Queue</div><div class="value"><span id="queue">0.0</span></div><div class="desc" data-i18n="queueDesc">Requests waiting for the disk. Above 0 means a backlog.</div></div>
    <div class="tile"><div class="label" data-i18n="xfer">Transfers</div><div class="value"><span id="xfer">0.0</span> <span class="unit">/s</span></div><div class="desc" data-i18n="xferDesc">Number of read/write operations per second.</div></div>
    <div class="tile"><div class="label" data-i18n="cpu">CPU</div><div class="value"><span id="cpu">0.0</span><span class="unit"> %</span></div><div class="desc" data-i18n="cpuDesc">Total processor usage. CHKDSK also uses CPU, not only disk.</div></div>
  </div>

  <div class="legend">
    <span><i class="dot" style="background:#22d3ee"></i><span data-i18n="legendRead">Read MB/s (last 60s)</span></span>
    <span><i class="dot" style="background:#f59e0b"></i><span data-i18n="legendWrite">Write MB/s (last 60s)</span></span>
    <span style="margin-left:auto;color:#94a3b8" id="clock">--:--:--</span>
  </div>
  <canvas id="chart" width="1000" height="220"></canvas>

  <footer><span data-i18n="footer">Read-only monitor. Run your repair in another terminal and watch this page. Source:</span> <code id="scopeText">{{SCOPE}}</code></footer>
</div>
<script>
const I18N = {
  en: {
    title:'Disk Activity', driveWord:'Drive',
    subtitle:'Live performance counters, updated every second', waiting:'waiting for data...',
    read:'Read', readDesc:'Bytes read from the disk each second. High during a check.',
    write:'Write', writeDesc:'Bytes written to the disk each second. Repairs write repair/log data.',
    busy:'Disk busy', busyDesc:'How much of the last second the disk was working. 100% = fully busy.',
    queue:'Queue', queueDesc:'Requests waiting for the disk. Above 0 means a backlog.',
    xfer:'Transfers', xferDesc:'Number of read/write operations per second.',
    cpu:'CPU', cpuDesc:'Total processor usage. CHKDSK uses CPU as well as disk.',
    legendRead:'Read MB/s (last 60s)', legendWrite:'Write MB/s (last 60s)',
    footer:'Read-only monitor. Run your repair in another terminal and watch this page. Source:',
    active:'ACTIVE - disk I/O in progress', idle:'idle', lost:'connection lost',
    switching:'switching drive...', switchFailed:'Could not switch drive', langBtn:'TH',
    since:'Started', running:'running', avgMin:'Average / minute', avgBusy:'avg busy'
  },
  th: {
    title:'กิจกรรมดิสก์', driveWord:'ไดรฟ์',
    subtitle:'ตัวนับประสิทธิภาพแบบสด อัปเดตทุกวินาที', waiting:'กำลังรอข้อมูล...',
    read:'อ่าน', readDesc:'ไบต์ที่อ่านจากดิสก์ต่อวินาที จะสูงมากขณะตรวจเช็ก',
    write:'เขียน', writeDesc:'ไบต์ที่เขียนลงดิสก์ต่อวินาที ขณะซ่อมจะมีการเขียนข้อมูล/ล็อก',
    busy:'ดิสก์ทำงาน', busyDesc:'เปอร์เซ็นต์เวลาที่ดิสก์ทำงานใน 1 วินาทีล่าสุด 100% = ทำงานเต็มที่',
    queue:'คิว', queueDesc:'จำนวนคำขอที่รอดิสก์ มากกว่า 0 แสดงว่ามีคิวค้าง',
    xfer:'ความถี่', xferDesc:'จำนวนการอ่าน/เขียนต่อวินาที',
    cpu:'ซีพียู', cpuDesc:'การใช้งานโปรเซสเซอร์รวม CHKDSK ใช้ทั้งดิสก์และซีพียู',
    legendRead:'อ่าน MB/s (60 วินาทีล่าสุด)', legendWrite:'เขียน MB/s (60 วินาทีล่าสุด)',
    footer:'มอนิเตอร์แบบอ่านอย่างเดียว รันคำสั่งซ่อมในเทอร์มินัลอีกอันแล้วดูหน้านี้ แหล่งข้อมูล:',
    active:'ทำงานอยู่ - กำลังมี I/O ที่ดิสก์', idle:'ว่าง', lost:'ขาดการเชื่อมต่อ',
    switching:'กำลังเปลี่ยนไดรฟ์...', switchFailed:'เปลี่ยนไดรฟ์ไม่ได้', langBtn:'EN',
    since:'เริ่มเมื่อ', running:'ทำงานมาแล้ว', avgMin:'เฉลี่ยต่อนาที', avgBusy:'เฉลี่ยการทำงาน'
  }
};
let lang = localStorage.getItem('diskMonLang') || 'en';
function t(k){ return (I18N[lang] && I18N[lang][k]) || I18N.en[k] || k; }
function applyLang(){
  document.querySelectorAll('[data-i18n]').forEach(function(el){ el.textContent = t(el.dataset.i18n); });
  document.getElementById('langBtn').textContent = t('langBtn');
  document.documentElement.lang = lang;
}
function toggleLang(){ lang = (lang === 'en' ? 'th' : 'en'); localStorage.setItem('diskMonLang', lang); applyLang(); }
applyLang();

async function loadDrives(){
  const sel = document.getElementById('driveSel');
  try {
    const list = await (await fetch('/api/drives', {cache:'no-store'})).json();
    const drives = Array.isArray(list) ? list : [list];
    sel.innerHTML = '';
    drives.forEach(function(d){
      const opt = document.createElement('option');
      opt.value = d.letter; opt.textContent = d.drive;
      if (d.letter === '{{DRIVE}}') opt.selected = true;
      sel.appendChild(opt);
    });
  } catch (e) {}
}
async function switchDrive(){
  const sel = document.getElementById('driveSel');
  const status = document.getElementById('status');
  status.textContent = t('switching');
  try {
    const res = await fetch('/api/target?drive=' + encodeURIComponent(sel.value), {cache:'no-store'});
    const d = await res.json();
    if (!res.ok) { status.textContent = d.error || t('switchFailed'); return; }
    document.getElementById('curDrive').textContent = d.drive;
    document.getElementById('scopeText').textContent = d.scope;
  } catch (e) { status.textContent = t('switchFailed'); }
}
loadDrives();

const cv = document.getElementById('chart');
const ctx = cv.getContext('2d');
function draw(hist) {
  const W = cv.width, H = cv.height;
  ctx.clearRect(0,0,W,H);
  if (!hist || !hist.length) return;
  const max = Math.max(1, ...hist.map(x => Math.max(x.r, x.w))) * 1.15;
  ctx.strokeStyle = '#334155'; ctx.lineWidth = 1;
  for (let i=1;i<4;i++) { const y=H*i/4; ctx.beginPath(); ctx.moveTo(0,y); ctx.lineTo(W,y); ctx.stroke(); }
  const step = W / Math.max(1, hist.length - 1);
  function line(key, color) {
    ctx.beginPath(); ctx.strokeStyle = color; ctx.lineWidth = 2;
    hist.forEach((p,i) => { const x=i*step, y=H-(p[key]/max)*H; i?ctx.lineTo(x,y):ctx.moveTo(x,y); });
    ctx.stroke();
  }
  line('r', '#22d3ee'); line('w', '#f59e0b');
}
async function tick() {
  try {
    const res = await fetch('/api/stats', {cache:'no-store'});
    const d = await res.json();
    if (d.error) { document.getElementById('status').textContent = d.error; }
    else {
      document.getElementById('read').textContent  = d.readMB.toFixed(1);
      document.getElementById('write').textContent = d.writeMB.toFixed(1);
      document.getElementById('busy').textContent  = d.busy.toFixed(1);
      document.getElementById('queue').textContent = d.queue.toFixed(2);
      document.getElementById('xfer').textContent  = d.transfers.toFixed(1);
      document.getElementById('cpu').textContent   = d.cpu.toFixed(1);
      document.getElementById('clock').textContent = d.time;
      document.getElementById('started').textContent = d.started || '--:--:--';
      document.getElementById('uptime').textContent  = d.uptime || '00:00:00';
      document.getElementById('avgRead').textContent  = (d.avgReadMin || 0).toFixed(1);
      document.getElementById('avgWrite').textContent = (d.avgWriteMin || 0).toFixed(1);
      document.getElementById('avgBusyVal').textContent = (d.avgBusy || 0).toFixed(1);
      if (d.scope) document.getElementById('scopeText').textContent = d.scope;
      document.getElementById('busybar').style.width = Math.min(100, d.busy) + '%';
      const s = document.getElementById('status');
      s.textContent = d.active ? t('active') : t('idle');
      s.className = d.active ? 'active' : 'idle';
      draw(d.history);
    }
  } catch (e) {
    document.getElementById('status').textContent = t('lost');
  }
  setTimeout(tick, 1000);
}
tick();
</script>
</body>
</html>
'@

$page = $html.Replace('{{DRIVE}}', $DriveLetter).Replace('{{SCOPE}}', [System.Net.WebUtility]::HtmlEncode($target.Scope))

function Read-Snapshot {
    param([string]$Path)
    try {
        $share = [System.IO.FileShare]([System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete)
        $stream = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, $share)
        try {
            $reader = [System.IO.StreamReader]::new($stream)
            try { return $reader.ReadToEnd() } finally { $reader.Dispose() }
        } finally { $stream.Dispose() }
    } catch { return $null }
}
$script:lastGoodJson = $null

try {
    Write-Host "Disk activity monitor: http://localhost:${Port}/" -ForegroundColor Cyan
    Write-Host "Monitoring: $($target.Scope)" -ForegroundColor DarkGray
    Write-Host 'Press Ctrl+C to stop.' -ForegroundColor DarkGray

    while ($listener.IsListening) {
        $context = $listener.GetContext()
        $path = $context.Request.Url.AbsolutePath
        try {
            if ($path -eq '/api/stats') {
                $json = Read-Snapshot -Path $dataPath
                if (-not $json) { $json = $script:lastGoodJson }
                if ($json) {
                    $script:lastGoodJson = $json
                    $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
                } else {
                    $bytes = [System.Text.Encoding]::UTF8.GetBytes('{"time":"--:--:--","history":[],"readMB":0,"writeMB":0,"busy":0,"queue":0,"transfers":0,"cpu":0,"active":false}')
                }
                $context.Response.ContentType = 'application/json; charset=utf-8'
            } elseif ($path -eq '/api/drives') {
                $list = @(Get-DriveList)
                # -InputObject forces a JSON array even when only one drive exists.
                $bytes = [System.Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject @($list) -Compress -Depth 4))
                $context.Response.ContentType = 'application/json; charset=utf-8'
            } elseif ($path -eq '/api/target') {
                $raw = [string]$context.Request.QueryString['drive']
                $letter = ($raw -replace '[^A-Za-z]', '').ToUpperInvariant()
                $known = @(Get-DriveList | ForEach-Object { $_.letter })
                if ($letter.Length -ne 1 -or $letter -notin $known) {
                    $context.Response.StatusCode = 400
                    $bytes = [System.Text.Encoding]::UTF8.GetBytes('{"error":"Unknown drive"}')
                } else {
                    $newTarget = Resolve-DiskInstance -Letter $letter
                    Start-Sampler -Letter $letter -Instance $newTarget.Instance -Scope $newTarget.Scope
                    # Rebuild the page so a reload shows the NEW drive, not the startup letter.
                    $page = $html.Replace('{{DRIVE}}', $letter).Replace('{{SCOPE}}', [System.Net.WebUtility]::HtmlEncode($newTarget.Scope))
                    $script:lastGoodJson = $null
                    $bytes = [System.Text.Encoding]::UTF8.GetBytes(([ordered]@{
                        drive = "${letter}:"; scope = $newTarget.Scope; found = $newTarget.Found
                    } | ConvertTo-Json -Compress))
                    Write-Host "Switched monitoring to ${letter}: ($($newTarget.Scope))" -ForegroundColor Cyan
                }
                $context.Response.ContentType = 'application/json; charset=utf-8'
            } elseif ($path -eq '/stop') {
                $bytes = [System.Text.Encoding]::UTF8.GetBytes('{"stopped":true}')
                $context.Response.ContentType = 'application/json; charset=utf-8'
            } elseif ($path -in @('/', '/index.html')) {
                $bytes = [System.Text.Encoding]::UTF8.GetBytes($page)
                $context.Response.ContentType = 'text/html; charset=utf-8'
            } else {
                $context.Response.StatusCode = 404
                $bytes = [System.Text.Encoding]::UTF8.GetBytes('Not found')
                $context.Response.ContentType = 'text/plain; charset=utf-8'
            }
            $context.Response.ContentLength64 = $bytes.Length
            $context.Response.OutputStream.Write($bytes, 0, $bytes.Length)
        } catch {
            try {
                $context.Response.StatusCode = 500
                $errBytes = [System.Text.Encoding]::UTF8.GetBytes('{"error":"server error"}')
                $context.Response.ContentType = 'application/json; charset=utf-8'
                $context.Response.ContentLength64 = $errBytes.Length
                $context.Response.OutputStream.Write($errBytes, 0, $errBytes.Length)
            } catch {}
        } finally {
            $context.Response.Close()
        }
        if ($path -eq '/stop') { break }
    }
} finally {
    $listener.Stop()
    $listener.Close()
    Stop-Sampler
    Remove-Item -LiteralPath $dataPath -Force -ErrorAction SilentlyContinue
    Write-Host 'Monitor stopped.' -ForegroundColor Yellow
}
